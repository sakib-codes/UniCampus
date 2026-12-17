// @vitest-environment jsdom
import React, { act } from "react";
import { createRoot, type Root } from "react-dom/client";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

const {
  mockIsLive,
  mockGetSupabaseClient,
  mockGetSupabaseServerClient,
  mockNotifySystem,
  mockLogAction,
  mockUpdateProfile,
  mockGetDepartments,
  mockGetPrograms,
  mockGetSubjects,
  mockGetSemesters,
  mockGetRoutines,
  mockGetProfiles,
  mockGetNotices,
  mockGetDepartmentTermLabels,
  mockGetGradebookPolicy,
  mockSetGradebookLock,
  mockAdminHydrateFromSupabase,
  mockUseAdminAuth,
} = vi.hoisted(() => ({
  mockIsLive: vi.fn(() => false),
  mockGetSupabaseClient: vi.fn(),
  mockGetSupabaseServerClient: vi.fn(),
  mockNotifySystem: vi.fn(),
  mockLogAction: vi.fn(),
  mockUpdateProfile: vi.fn(),
  mockGetDepartments: vi.fn<() => unknown[]>(() => []),
  mockGetPrograms: vi.fn<() => unknown[]>(() => []),
  mockGetSubjects: vi.fn<() => unknown[]>(() => []),
  mockGetSemesters: vi.fn<() => unknown[]>(() => []),
  mockGetRoutines: vi.fn<() => unknown[]>(() => []),
  mockGetProfiles: vi.fn<() => unknown[]>(() => []),
  mockGetNotices: vi.fn<() => unknown[]>(() => []),
  mockGetDepartmentTermLabels: vi.fn<() => string[]>(() => []),
  mockGetGradebookPolicy: vi.fn(() => ({
    course_code: "",
    is_locked: false,
    locked_by: null,
    locked_at: null,
    department_id: null,
  })),
  mockSetGradebookLock: vi.fn(),
  mockAdminHydrateFromSupabase: vi.fn(async () => false),
  mockUseAdminAuth: vi.fn<() => { currentUser: unknown; isDemoMode: boolean }>(() => ({
    currentUser: null,
    isDemoMode: true,
  })),
}));

vi.mock("next/link", () => ({
  default: ({
    href,
    children,
    ...rest
  }: {
    href: string;
    children: React.ReactNode;
    [key: string]: unknown;
  }) => React.createElement("a", { href, ...rest }, children),
}));

vi.mock("qrcode", () => ({
  default: {
    toDataURL: vi.fn(async () => "data:image/png;base64,stub"),
  },
}));

vi.mock("@/context/AdminAuthContext", () => ({
  useAdminAuth: mockUseAdminAuth,
}));

vi.mock("@/lib/supabase/client", () => ({
  getSupabaseClient: mockGetSupabaseClient,
  getSupabaseServerClient: mockGetSupabaseServerClient,
  isSupabaseConfigured: () => true,
}));

vi.mock("@/lib/supabase/syncBridge", async (importOriginal) => {
  const actual = await importOriginal<typeof import("@/lib/supabase/syncBridge")>();
  return {
    ...actual,
    supabaseSyncBridge: {
      ...actual.supabaseSyncBridge,
      isLive: mockIsLive,
    },
  };
});

vi.mock("@/lib/services/adminService", () => ({
  PROGRAMS_UPDATED_EVENT: "unicampus:programs-updated",
  adminService: {
    hydrateFromSupabase: mockAdminHydrateFromSupabase,
    getDepartments: mockGetDepartments,
    getPrograms: mockGetPrograms,
    getSubjects: mockGetSubjects,
    getSemesters: mockGetSemesters,
    getRoutines: mockGetRoutines,
    getProfiles: mockGetProfiles,
    getNotices: mockGetNotices,
    getTransactions: vi.fn<() => unknown[]>(() => []),
    getDepartmentTermLabels: mockGetDepartmentTermLabels,
    getGradebookPolicy: mockGetGradebookPolicy,
    setGradebookLock: mockSetGradebookLock,
    logAction: mockLogAction,
    updateProfile: mockUpdateProfile,
  },
}));

vi.mock("@/lib/systemNotifications", () => ({
  notifySystem: mockNotifySystem,
}));

import {
  BD_SPLIT_PRESETS,
  resolveBdAssessmentLimits,
} from "@/components/teacher/grades/gradesData";
import GuardianPortalPage from "@/app/guardian/page";
import TeacherAttendancePage from "@/app/teacher/attendance/page";
import TeacherGradesPage from "@/app/teacher/grades/page";
import TeacherMaterialsPage from "@/app/teacher/materials/page";
import { BUILT_IN_ACADEMIC_PROGRAMS } from "@/lib/academicPrograms";
import {
  buildAttendanceSessionKey,
  getTodayAttendanceDateKey,
} from "@/lib/attendanceService";
import { evaluateBdSubjectPass } from "@/lib/gradingEngine";
import { bdEducationService } from "@/lib/services/bdEducationService";
import { materialsService } from "@/lib/services/materialsService";
import { POST as guardianLookupPost } from "@/app/api/guardian/lookup/route";
import {
  LanguageProvider,
  resetLocaleStoreForTests,
  useLanguage,
} from "@/context/LanguageContext";
import {
  LOCALE_STORAGE_KEY,
  translatePortalTitle,
  translateSection,
} from "@/lib/i18n";
import type { Department, Profile } from "@/types/admin";
import { NextRequest } from "next/server";

(globalThis as { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT =
  true;

describe("M2 Teacher Grades, bdEducationService, Guardian Lookup & i18n", () => {
  beforeEach(() => {
    window.localStorage.clear();
    resetLocaleStoreForTests();
    vi.clearAllMocks();
    mockIsLive.mockReturnValue(false);
    mockUseAdminAuth.mockReturnValue({ currentUser: null, isDemoMode: true });
    mockGetDepartments.mockReturnValue([]);
    mockGetPrograms.mockReturnValue([]);
    mockGetSubjects.mockReturnValue([]);
    mockGetSemesters.mockReturnValue([]);
    mockGetRoutines.mockReturnValue([]);
    mockGetProfiles.mockReturnValue([]);
    mockGetNotices.mockReturnValue([]);
    mockGetDepartmentTermLabels.mockReturnValue([]);
    mockGetGradebookPolicy.mockReturnValue({
      course_code: "",
      is_locked: false,
      locked_by: null,
      locked_at: null,
      department_id: null,
    });
    mockAdminHydrateFromSupabase.mockResolvedValue(false);
  });

  afterEach(() => {
    vi.restoreAllMocks();
  });

  it("resolves dynamic BD assessment splits (Primary, Theory, Lab) and evaluates Math.ceil 33% pass thresholds", () => {
    const primaryLimits = resolveBdAssessmentLimits({ programTier: "primary" });
    expect(primaryLimits.mcq).toBe(0);
    expect(primaryLimits.practical).toBe(0);
    expect(primaryLimits.classTest).toBe(20);
    expect(primaryLimits.cq).toBe(80);

    const theoryLimits = resolveBdAssessmentLimits({
      programTier: "secondary",
      subjectType: "Theory",
      subjectTitle: "Bangla 1st Paper",
    });
    expect(theoryLimits.practical).toBe(0);
    expect(theoryLimits.mcq).toBe(30);
    expect(theoryLimits.cq).toBe(70);

    const labLimits = resolveBdAssessmentLimits({
      programTier: "higher_secondary",
      subjectType: "Lab",
      subjectTitle: "Physics Practical",
    });
    expect(labLimits).toEqual(BD_SPLIT_PRESETS.standard_lab);

    // Math.ceil(30 * 0.33) = 10, Math.ceil(50 * 0.33) = 17, Math.ceil(10 * 0.33) = 4
    const borderFail = evaluateBdSubjectPass({
      classTest: 10,
      mcq: 9,
      cq: 50,
      practical: 10,
      cqMax: 50,
      mcqMax: 30,
      practicalMax: 10,
      enforceSeparatePass: true,
    });
    expect(borderFail.mcqPassed).toBe(false);
    expect(borderFail.letterGrade).toBe("F");

    const borderPass = evaluateBdSubjectPass({
      classTest: 10,
      mcq: 10,
      cq: 17,
      practical: 4,
      cqMax: 50,
      mcqMax: 30,
      practicalMax: 10,
      enforceSeparatePass: true,
    });
    expect(borderPass.passedAllComponents).toBe(true);
    expect(borderPass.gpa).toBeGreaterThan(0);
  });

  it("bdEducationService.getExamTerms isolates by programSlug and issueCertificate generates collision-safe serials + surfaces insert errors", async () => {
    window.localStorage.setItem(
      "unicampus_bd_exam_terms_v1",
      JSON.stringify([
        {
          id: "t-hsc",
          program_slug: "hsc",
          academic_year: "2026",
          name: "HSC Test",
          exam_type: "annual",
          weight_percent: 100,
          is_published: true,
          is_locked: false,
        },
      ])
    );
    expect(bdEducationService.getExamTerms("undergraduate")).toEqual([]);
    expect(bdEducationService.getExamTerms("hsc")).toHaveLength(1);

    const year = new Date().getFullYear();
    window.localStorage.setItem(
      "unicampus_bd_certificates_v1",
      JSON.stringify([
        {
          id: "c-old",
          certificate_no: `TC-${year}-0003`,
          student_profile_id: null,
          student_id: "S-0",
          student_name: "Deleted Earlier",
          type: "tc",
          issue_date: `${year}-01-01`,
          remarks: null,
          issued_by: "Admin",
          metadata: {},
          created_at: `${year}-01-01T00:00:00Z`,
        },
      ])
    );

    mockIsLive.mockReturnValue(true);
    mockGetSupabaseClient.mockReturnValue({
      from: () => ({
        insert: vi.fn(async () => ({
          error: { code: "42501", message: "permission denied for issued_certificates" },
        })),
      }),
    });

    const cert = bdEducationService.issueCertificate({
      studentProfileId: null,
      studentId: "S-1",
      studentName: "Nadia",
      type: "tc",
      issuedBy: "Principal",
    });

    // Must advance past max existing seq (0003 -> 0004), NOT existing.length + 1 (0002)
    expect(cert.certificate_no).toBe(`TC-${year}-0004`);

    await new Promise((r) => setTimeout(r, 0));
    expect(mockNotifySystem).toHaveBeenCalledWith(
      expect.objectContaining({
        tone: "danger",
        title: "Certificate Sync Failed",
      })
    );
  });

  it("POST /api/guardian/lookup scopes notices by child department_id (without querying status SQL column) and blocks unpublished exam_term_name grades", async () => {
    process.env.SUPABASE_SERVICE_ROLE_KEY = "test-service-role-key";
    const noticeSelectCalls: string[] = [];

    mockGetSupabaseServerClient.mockReturnValue({
      from(table: string) {
        if (table === "profiles") {
          return {
            select: () => ({
              eq: () => ({
                or: () => ({
                  limit: async () => ({
                    data: [
                      {
                        id: "stu-1",
                        full_name: "Arif",
                        role: "student",
                        student_id: "26-SCI-001",
                        department_id: "dept-sci",
                        semester_id: "sem-1",
                        father_phone: "01711223344",
                        is_approved: true,
                        account_status: "active",
                        departments: { name: "Science", code: "SCI" },
                        semesters: { name: "Class 9" },
                      },
                    ],
                    error: null,
                  }),
                }),
              }),
            }),
          };
        }
        if (table === "absent_alerts") {
          return {
            select: () => ({
              in: () => ({
                order: () => ({
                  limit: async () => ({ data: [], error: null }),
                }),
              }),
            }),
          };
        }
        if (table === "exam_terms") {
          return {
            select: async () => ({
              data: [
                {
                  id: "term-pub",
                  name: "Annual Exam 2026",
                  is_published: true,
                },
                {
                  id: "term-draft",
                  name: "Secret Model Test",
                  is_published: false,
                },
              ],
              error: null,
            }),
          };
        }
        if (table === "student_grades") {
          return {
            select: () => ({
              in: () => ({
                eq: () => ({
                  order: async () => ({
                    data: [
                      {
                        id: "g-1",
                        student_profile_id: "stu-1",
                        course_code: "PHY-101",
                        course_title: "Physics",
                        credits: 0,
                        total: 88,
                        gpa: 5.0,
                        letter_grade: "A+",
                        semester_name: "Class 9",
                        exam_term_id: "term-pub",
                        exam_term_name: "Annual Exam 2026",
                        grading_scale: "gpa_5",
                      },
                      {
                        id: "g-leak-null-term",
                        student_profile_id: "stu-1",
                        course_code: "CHM-101",
                        course_title: "Chemistry",
                        credits: 0,
                        total: 40,
                        gpa: 2.0,
                        letter_grade: "C",
                        semester_name: "Class 9",
                        exam_term_id: null,
                        exam_term_name: "Secret Model Test",
                        grading_scale: "gpa_5",
                      },
                    ],
                    error: null,
                  }),
                }),
              }),
            }),
          };
        }
        if (table === "attendance_records") {
          return {
            select: () => ({
              in: () => ({
                order: () => ({
                  order: () => ({
                    limit: async () => ({ data: [], error: null }),
                  }),
                }),
              }),
            }),
          };
        }
        if (table === "student_invoices" || table === "payments") {
          return {
            select: () => ({
              in: () => ({
                eq: () => ({
                  order: () => ({
                    limit: async () => ({ data: [], error: null }),
                  }),
                }),
                order: () => ({
                  limit: async () => ({ data: [], error: null }),
                }),
              }),
            }),
          };
        }
        if (table === "notices") {
          return {
            select(cols: string) {
              noticeSelectCalls.push(cols);
              return {
                in: () => ({
                  order: () => ({
                    order: () => ({
                      limit: async () => ({
                        data: [
                          {
                            id: "n-sci",
                            title: "Science Lab Schedule",
                            body: "Lab opens at 9am",
                            category: "Academics",
                            target_role: "student",
                            department_id: "dept-sci",
                            department_name: "Science",
                            pinned: false,
                            created_at: "2026-12-01T00:00:00Z",
                            author_name: "Admin",
                          },
                          {
                            id: "n-other-dept",
                            title: "BBA Case Study",
                            body: "BBA only",
                            category: "Academics",
                            target_role: "student",
                            department_id: "dept-bba",
                            department_name: "BBA",
                            pinned: false,
                            created_at: "2026-12-01T00:00:00Z",
                            author_name: "Admin",
                          },
                          {
                            id: "n-campus",
                            title: "Winter Break",
                            body: "All units closed",
                            category: "Administrative",
                            target_role: "all",
                            department_id: null,
                            department_name: "Campus Wide",
                            pinned: true,
                            created_at: "2026-12-01T00:00:00Z",
                            author_name: "Principal",
                          },
                        ],
                        error: null,
                      }),
                    }),
                  }),
                }),
              };
            },
          };
        }
        return {};
      },
    });

    const req = new NextRequest("http://localhost/api/guardian/lookup", {
      method: "POST",
      headers: { "content-type": "application/json", "x-forwarded-for": "10.0.0.55" },
      body: JSON.stringify({ phone: "+880 1711-223344" }),
    });
    const res = await guardianLookupPost(req);
    expect(res.status).toBe(200);
    const json = await res.json();

    // Verify SQL query did NOT select non-existent `status` column on public.notices
    expect(noticeSelectCalls[0]).not.toContain("status");
    expect(noticeSelectCalls[0]).toContain("department_id");

    // Only Science & Campus Wide notices returned (BBA notice excluded)
    expect(json.notices.map((n: { id: string }) => n.id)).toEqual([
      "n-sci",
      "n-campus",
    ]);

    // Only published grade returned (Secret Model Test with exam_term_id=null blocked)
    expect(json.gradesByChild["stu-1"]).toHaveLength(1);
    expect(json.gradesByChild["stu-1"][0].course_code).toBe("PHY-101");
    expect(json.gradesByChild["stu-1"][0].credits).toBe(0);
  });

  it("useLanguage works standalone with safe 'en' fallback and persists/synchronizes EN/BN switching", async () => {
    const container = document.createElement("div");
    document.body.appendChild(container);
    const root: Root = createRoot(container);

    function Probe() {
      const { locale, setLocale, t } = useLanguage();
      return React.createElement(
        "div",
        null,
        React.createElement("span", { "data-testid": "locale" }, locale),
        React.createElement("span", { "data-testid": "title" }, t.settings.pageTitle),
        React.createElement(
          "button",
          { type: "button", onClick: () => setLocale("bn") },
          "Switch BN"
        )
      );
    }

    await act(async () => {
      root.render(React.createElement(Probe));
    });
    expect(container.querySelector("[data-testid='locale']")?.textContent).toBe("en");
    expect(container.querySelector("[data-testid='title']")?.textContent).toBe(
      "Portal Settings"
    );

    const btn = container.querySelector("button")!;
    await act(async () => {
      btn.click();
    });

    expect(container.querySelector("[data-testid='locale']")?.textContent).toBe("bn");
    expect(container.querySelector("[data-testid='title']")?.textContent).toBe(
      "পোর্টাল সেটিংস"
    );
    expect(window.localStorage.getItem(LOCALE_STORAGE_KEY)).toBe("bn");
    expect(translatePortalTitle("Gradebook", "bn")).toBe("নম্বরপত্র ও গ্রেডবুক");
    expect(translateSection("Student", "bn")).toBe("শিক্ষার্থী");

    // Mount inside LanguageProvider should also reflect persisted 'bn'
    await act(async () => {
      root.render(
        React.createElement(LanguageProvider, null, React.createElement(Probe))
      );
    });
    expect(container.querySelector("[data-testid='locale']")?.textContent).toBe("bn");

    await act(async () => {
      root.unmount();
    });
    container.remove();
  });

  it("TeacherMaterialsPage hydrates on mount only once without triggering an infinite setMetaTick/courses loop", async () => {
    const sscProgram = BUILT_IN_ACADEMIC_PROGRAMS.find(
      (p) => p.slug === "secondary_ssc"
    )!;
    const deptSsc: Department = {
      id: "dept-ssc",
      name: "SSC Science",
      code: "SSC",
      head_teacher_id: null,
      program_id: sscProgram.id,
    };
    const teacherUser: Profile = {
      id: "tch-mat-1",
      full_name: "Farhana Karim",
      email: "farhana@unicampus.edu",
      role: "teacher",
      student_id: null,
      department_id: "dept-ssc",
      department_name: "SSC Science",
      program_id: sscProgram.id,
      semester_id: null,
      teacher_code: "T-101",
      assigned_courses: ["SSC-101", "SSC-107"],
      avatar_url: "",
      created_at: "2026-01-01T00:00:00Z",
      is_approved: true,
      account_status: "active",
    };

    mockUseAdminAuth.mockReturnValue({
      currentUser: teacherUser,
      isDemoMode: false,
    });
    mockGetDepartments.mockReturnValue([deptSsc]);
    mockGetPrograms.mockReturnValue(BUILT_IN_ACADEMIC_PROGRAMS);
    mockGetSubjects.mockReturnValue([
      {
        id: "sub-101",
        department_id: "dept-ssc",
        semester_id: "sem-c9",
        code: "SSC-101",
        title: "Bangla",
        credit: 0,
        type: "Theory",
        assigned_teacher_id: "tch-mat-1",
      },
    ]);
    mockAdminHydrateFromSupabase.mockResolvedValue(true);
    const matHydrateSpy = vi
      .spyOn(materialsService, "hydrateFromSupabase")
      .mockResolvedValue(true);

    const container = document.createElement("div");
    document.body.appendChild(container);
    const root: Root = createRoot(container);

    await act(async () => {
      root.render(React.createElement(TeacherMaterialsPage));
    });
    await act(async () => {
      await new Promise((r) => setTimeout(r, 150));
    });

    expect(mockAdminHydrateFromSupabase).toHaveBeenCalledTimes(1);
    expect(matHydrateSpy).toHaveBeenCalledTimes(1);

    await act(async () => {
      root.unmount();
    });
    container.remove();
  });

  it("GuardianPortalPage does not fabricate sample grades on unpublished drafts or missing published terms, and counts excused attendance", async () => {
    const sscProgram = BUILT_IN_ACADEMIC_PROGRAMS.find(
      (p) => p.slug === "secondary_ssc"
    )!;
    const deptSsc: Department = {
      id: "dept-ssc",
      name: "SSC Science",
      code: "SSC",
      head_teacher_id: null,
      program_id: sscProgram.id,
    };
    const childProfile: Profile = {
      id: "stu-guard-1",
      full_name: "Arif Hasan",
      email: "arif@unicampus.edu",
      role: "student",
      student_id: "26-SSC-010",
      department_id: "dept-ssc",
      department_name: "SSC Science",
      program_id: sscProgram.id,
      semester_id: "sem-c9",
      semester_name: "Class 9",
      father_phone: "01711223344",
      teacher_code: null,
      avatar_url: "",
      created_at: "2026-01-01T00:00:00Z",
      is_approved: true,
      account_status: "active",
    };

    mockGetDepartments.mockReturnValue([deptSsc]);
    mockGetPrograms.mockReturnValue(BUILT_IN_ACADEMIC_PROGRAMS);
    mockGetSubjects.mockReturnValue([
      {
        id: "sub-ssc-101",
        department_id: "dept-ssc",
        semester_id: "sem-c9",
        code: "SSC-101",
        title: "Bangla",
        credit: 0,
        type: "Theory",
      },
    ]);
    mockGetProfiles.mockReturnValue([childProfile]);

    // Case 1: Child has only an unsubmitted/unpublished draft grade
    window.localStorage.setItem(
      "unicampus_bd_exam_terms_v1",
      JSON.stringify([
        {
          id: "term-unpub",
          program_id: sscProgram.id,
          program_slug: sscProgram.slug,
          academic_year: "2026",
          name: "Half-Yearly Exam",
          exam_type: "half_yearly",
          weight_percent: 50,
          is_published: false,
          is_locked: false,
        },
      ])
    );
    window.localStorage.setItem(
      "unicampus:all-student-grades",
      JSON.stringify([
        {
          studentProfileId: "stu-guard-1",
          studentId: "26-SSC-010",
          studentName: "Arif Hasan",
          semesterName: "Class 9",
          section: "A",
          instructorName: "Farhana",
          courseCode: "SSC-101",
          courseTitle: "Bangla",
          credits: 0,
          total: 40,
          gpa: 2.0,
          letterGrade: "C",
          isSubmitted: false,
          examTermId: "term-unpub",
          examTermName: "Half-Yearly Exam",
        },
      ])
    );

    // Seed 1 present, 1 absent, 1 excused attendance session
    window.localStorage.setItem(
      "unicampus_attendance_sessions_map_v3",
      JSON.stringify({
        s1: {
          session: { courseCode: "SSC-101", courseName: "Bangla", dateStr: "2026-04-01" },
          roster: [{ id: "stu-guard-1", studentId: "26-SSC-010", status: "present" }],
        },
        s2: {
          session: { courseCode: "SSC-102", courseName: "English", dateStr: "2026-04-02" },
          roster: [{ id: "stu-guard-1", studentId: "26-SSC-010", status: "absent" }],
        },
        s3: {
          session: { courseCode: "SSC-103", courseName: "Math", dateStr: "2026-04-03" },
          roster: [{ id: "stu-guard-1", studentId: "26-SSC-010", status: "excused" }],
        },
      })
    );

    const container = document.createElement("div");
    document.body.appendChild(container);
    const root: Root = createRoot(container);

    await act(async () => {
      root.render(React.createElement(GuardianPortalPage));
    });

    const input = container.querySelector('input[type="tel"]') as HTMLInputElement;
    const form = container.querySelector("form")!;
    const setVal = Object.getOwnPropertyDescriptor(
      window.HTMLInputElement.prototype,
      "value"
    )!.set!;
    await act(async () => {
      setVal.call(input, "01711223344");
      input.dispatchEvent(new Event("input", { bubbles: true }));
    });
    await act(async () => {
      form.dispatchEvent(new Event("submit", { bubbles: true, cancelable: true }));
      await Promise.resolve();
      await Promise.resolve();
    });

    const text = container.textContent || "";
    expect(text).toContain("No published exam results available");
    expect(text).not.toContain("Published Term");
    expect(text).not.toContain("5.00");
    expect(text).toContain("67%");
    expect(text).toContain("1 present • 0 late • 1 absent • 1 excused");

    // Case 2: Empty all-student-grades still must NOT fabricate when no published ExamTerm exists
    window.localStorage.removeItem("unicampus:all-student-grades");
    await act(async () => {
      window.dispatchEvent(new Event("storage"));
      await Promise.resolve();
    });
    expect(container.textContent || "").toContain("No published exam results available");

    await act(async () => {
      root.unmount();
    });
    container.remove();
  });

  it("TeacherAttendancePage preserves excused students across Mark All Remaining Absent and Save & Finalize", async () => {
    const ugProgram = BUILT_IN_ACADEMIC_PROGRAMS.find(
      (p) => p.slug === "undergraduate"
    )!;
    const deptCse: Department = {
      id: "dept-cse",
      name: "Computer Science & Engineering",
      code: "CSE",
      head_teacher_id: null,
      program_id: ugProgram.id,
    };
    const teacherUser: Profile = {
      id: "tch-att-1",
      full_name: "Dr. Asif Rahman",
      email: "asif@unicampus.edu",
      role: "teacher",
      student_id: null,
      department_id: "dept-cse",
      department_name: "Computer Science & Engineering",
      program_id: ugProgram.id,
      semester_id: null,
      teacher_code: "T-CSE-1",
      assigned_courses: ["CSE-4101"],
      avatar_url: "",
      created_at: "2026-01-01T00:00:00Z",
      is_approved: true,
      account_status: "active",
    };

    mockUseAdminAuth.mockReturnValue({
      currentUser: teacherUser,
      isDemoMode: true,
    });
    mockGetDepartments.mockReturnValue([deptCse]);
    mockGetPrograms.mockReturnValue(BUILT_IN_ACADEMIC_PROGRAMS);
    mockGetSubjects.mockReturnValue([
      {
        id: "sub-cse-4101",
        department_id: "dept-cse",
        semester_id: "sem-1",
        code: "CSE-4101",
        title: "Software Engineering",
        credit: 3,
        type: "Theory",
        assigned_teacher_id: "tch-att-1",
      },
    ]);

    const todayKey = getTodayAttendanceDateKey();
    const sessionKey = buildAttendanceSessionKey("CSE-4101", "Section A", todayKey);
    window.localStorage.setItem(
      "unicampus_attendance_sessions_map_v3",
      JSON.stringify({
        [sessionKey]: {
          session: {
            sessionId: "sess-1",
            courseCode: "CSE-4101",
            courseName: "Software Engineering",
            section: "Section A",
            room: "AB-402",
            instructor: "Dr. Asif Rahman",
            topic: "Testing",
            dateStr: todayKey,
            totalEnrolled: 3,
            currentToken: "tok-1",
            currentPin: "123456",
            rotationCount: 1,
          },
          roster: [
            {
              id: "s-pres",
              name: "Present Student",
              studentId: "26-CSE-001",
              avatarText: "PS",
              avatarBg: "bg-brand-soft",
              avatarTextCol: "text-brand",
              rankBadge: "Section A",
              checkInTime: "09:01:00",
              checkInMethod: "QR",
              status: "present",
            },
            {
              id: "s-exc",
              name: "Excused Student",
              studentId: "26-CSE-002",
              avatarText: "ES",
              avatarBg: "bg-brand-soft",
              avatarTextCol: "text-brand",
              rankBadge: "Section A",
              checkInTime: "--:--:--",
              checkInMethod: "--",
              status: "excused",
            },
            {
              id: "s-unsc",
              name: "Unscanned Student",
              studentId: "26-CSE-003",
              avatarText: "US",
              avatarBg: "bg-brand-soft",
              avatarTextCol: "text-brand",
              rankBadge: "Section A",
              checkInTime: "--:--:--",
              checkInMethod: "--",
              status: "unscanned",
            },
          ],
          updatedAt: Date.now(),
        },
      })
    );

    const container = document.createElement("div");
    document.body.appendChild(container);
    const root: Root = createRoot(container);

    await act(async () => {
      root.render(React.createElement(TeacherAttendancePage));
    });
    await act(async () => {
      await Promise.resolve();
      await Promise.resolve();
    });

    expect(container.textContent || "").toContain("Excused");
    expect(container.textContent || "").toContain("1 Remaining");
    expect(container.querySelectorAll('tr[data-unscanned="true"]').length).toBe(1);

    const markAllBtn = Array.from(container.querySelectorAll("button")).find((b) =>
      b.textContent?.includes("Mark All Remaining Absent")
    );
    expect(markAllBtn).toBeDefined();
    await act(async () => {
      markAllBtn!.click();
    });

    // Excused stays Excused, Unscanned becomes Absent, Remaining drops to 0
    expect(container.textContent || "").toContain("Excused");
    expect(container.textContent || "").toContain("0 Remaining");
    expect(container.querySelectorAll('tr[data-unscanned="true"]').length).toBe(0);

    const saveBtn = Array.from(container.querySelectorAll("button")).find((b) =>
      b.textContent?.includes("Save & Finalize Attendance")
    );
    expect(saveBtn).toBeDefined();
    await act(async () => {
      saveBtn!.click();
      await Promise.resolve();
    });

    expect(container.textContent || "").toContain("1 Absent");
    expect(container.textContent || "").not.toContain("2 Absent");

    const alerts = bdEducationService.getAbsentAlerts();
    expect(alerts.map((a) => a.student_id)).toEqual(["26-CSE-003"]);

    await act(async () => {
      root.unmount();
    });
    container.remove();
  });

  it("TeacherGradesPage preserves non-UUID exam terms (term-hy vs term-ann) in unicampus:all-student-grades", async () => {
    const sscProgram = BUILT_IN_ACADEMIC_PROGRAMS.find(
      (p) => p.slug === "secondary_ssc"
    )!;
    const deptSsc: Department = {
      id: "dept-ssc",
      name: "SSC Science",
      code: "SSC",
      head_teacher_id: null,
      program_id: sscProgram.id,
      credit_mode: "closed",
      min_credits: 0,
      max_credits: 0,
    };
    const teacherUser: Profile = {
      id: "tch-grd-1",
      full_name: "Farhana Karim",
      email: "farhana@unicampus.edu",
      role: "teacher",
      student_id: null,
      department_id: "dept-ssc",
      department_name: "SSC Science",
      program_id: sscProgram.id,
      semester_id: null,
      teacher_code: "T-SSC-1",
      assigned_courses: ["SSC-101"],
      avatar_url: "",
      created_at: "2026-01-01T00:00:00Z",
      is_approved: true,
      account_status: "active",
    };
    const sscStudent: Profile = {
      id: "stu-ssc-g1",
      full_name: "Nadia Rahman",
      email: "nadia@unicampus.edu",
      role: "student",
      student_id: "26-SSC-001",
      department_id: "dept-ssc",
      department_name: "SSC Science",
      program_id: sscProgram.id,
      semester_id: "sem-c9",
      semester_name: "Class 9",
      section_name: "Section A",
      teacher_code: null,
      avatar_url: "",
      created_at: "2026-01-01T00:00:00Z",
      is_approved: true,
      account_status: "active",
    };

    mockIsLive.mockReturnValue(false);
    mockUseAdminAuth.mockReturnValue({
      currentUser: teacherUser,
      isDemoMode: false,
    });
    mockGetDepartments.mockReturnValue([deptSsc]);
    mockGetPrograms.mockReturnValue(BUILT_IN_ACADEMIC_PROGRAMS);
    mockGetDepartmentTermLabels.mockReturnValue(["Class 9", "Class 10"]);
    mockGetSubjects.mockReturnValue([
      {
        id: "sub-ssc-101",
        department_id: "dept-ssc",
        semester_id: "sem-c9",
        code: "SSC-101",
        title: "Bangla",
        credit: 0,
        type: "Theory",
        assigned_teacher_id: "tch-grd-1",
      },
    ]);
    mockGetProfiles.mockReturnValue([teacherUser, sscStudent]);

    window.localStorage.setItem(
      "unicampus_bd_exam_terms_v1",
      JSON.stringify([
        {
          id: "term-hy",
          program_id: sscProgram.id,
          program_slug: sscProgram.slug,
          academic_year: "2026",
          name: "Half-Yearly Exam",
          exam_type: "half_yearly",
          weight_percent: 50,
          is_published: false,
          is_locked: false,
        },
        {
          id: "term-ann",
          program_id: sscProgram.id,
          program_slug: sscProgram.slug,
          academic_year: "2026",
          name: "Annual Exam",
          exam_type: "annual",
          weight_percent: 100,
          is_published: true,
          is_locked: false,
        },
      ])
    );

    const createObjectUrlSpy = vi.fn(() => "blob:mock-url");
    const revokeObjectUrlSpy = vi.fn();
    Object.defineProperty(URL, "createObjectURL", {
      value: createObjectUrlSpy,
      configurable: true,
    });
    Object.defineProperty(URL, "revokeObjectURL", {
      value: revokeObjectUrlSpy,
      configurable: true,
    });
    vi.spyOn(HTMLAnchorElement.prototype, "click").mockImplementation(() => {});

    const container = document.createElement("div");
    document.body.appendChild(container);
    const root: Root = createRoot(container);

    await act(async () => {
      root.render(React.createElement(TeacherGradesPage));
    });
    await act(async () => {
      await Promise.resolve();
      await Promise.resolve();
    });

    const downloadBtn = () =>
      Array.from(container.querySelectorAll("button")).find((b) =>
        b.textContent?.includes("Download Draft")
      );
    expect(downloadBtn()).toBeDefined();
    await act(async () => {
      downloadBtn()!.click();
    });

    // Switch exam term from Half-Yearly Exam -> Annual Exam
    const termTrigger = Array.from(container.querySelectorAll("button")).find((b) =>
      b.textContent?.includes("Half-Yearly Exam")
    );
    expect(termTrigger).toBeDefined();
    await act(async () => {
      termTrigger!.click();
    });
    const annOption = Array.from(container.querySelectorAll("button")).find(
      (b) => b.textContent?.trim() === "Annual Exam"
    );
    expect(annOption).toBeDefined();
    await act(async () => {
      annOption!.click();
      await Promise.resolve();
      await Promise.resolve();
    });

    await act(async () => {
      downloadBtn()!.click();
    });

    const savedAll = JSON.parse(
      window.localStorage.getItem("unicampus:all-student-grades") || "[]"
    ) as Array<{ examTermName: string | null; credits: number; courseCode: string }>;
    expect(savedAll).toHaveLength(2);
    expect(savedAll.every((r) => r.credits === 0 && r.courseCode === "SSC-101")).toBe(
      true
    );
    expect(savedAll.map((r) => r.examTermName).sort()).toEqual([
      "Annual Exam",
      "Half-Yearly Exam",
    ]);

    await act(async () => {
      root.unmount();
    });
    container.remove();
  });
});
