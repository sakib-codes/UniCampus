// @vitest-environment jsdom
import React, { act } from "react";
import { createRoot, type Root } from "react-dom/client";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

const {
  mockIsLive,
  mockGetSubjects,
  mockGetDepartments,
  mockGetPrograms,
  mockGetProgramByIdOrSlug,
  mockGetSemesters,
  mockGetRoutines,
  mockGetProfiles,
  mockGetDepartmentSemesterCount,
  mockFetchStudentGrades,
  mockGetExamTerms,
  mockUseAdminAuth,
  mockGetStudentSubmission,
} = vi.hoisted(() => ({
  mockIsLive: vi.fn(() => false),
  mockGetSubjects: vi.fn<() => unknown[]>(() => []),
  mockGetDepartments: vi.fn<() => unknown[]>(() => []),
  mockGetPrograms: vi.fn<() => unknown[]>(() => []),
  mockGetProgramByIdOrSlug: vi.fn<() => unknown>(() => undefined),
  mockGetSemesters: vi.fn<() => unknown[]>(() => []),
  mockGetRoutines: vi.fn<() => unknown[]>(() => []),
  mockGetProfiles: vi.fn<() => unknown[]>(() => []),
  mockGetDepartmentSemesterCount: vi.fn<() => number>(() => 8),
  mockFetchStudentGrades: vi.fn<() => Promise<unknown[]>>(async () => []),
  mockGetExamTerms: vi.fn<() => unknown[]>(() => []),
  mockUseAdminAuth: vi.fn<() => { currentUser: unknown; isDemoMode: boolean }>(() => ({
    currentUser: null,
    isDemoMode: false,
  })),
  mockGetStudentSubmission: vi.fn<() => unknown>(() => null),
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

vi.mock("@/context/AdminAuthContext", () => ({
  useAdminAuth: mockUseAdminAuth,
}));

vi.mock("@/hooks/useInstitutionBranding", () => ({
  useInstitutionBranding: () => ({
    name: "UniCampus",
    shortName: "UC",
    tagline: "Campus Portal",
    logoUrl: null,
  }),
}));

vi.mock("@/lib/services/adminService", () => ({
  PROGRAMS_UPDATED_EVENT: "unicampus:programs-updated",
  adminService: {
    hydrateFromSupabase: vi.fn(async () => false),
    getSubjects: mockGetSubjects,
    getDepartments: mockGetDepartments,
    getPrograms: mockGetPrograms,
    getProgramByIdOrSlug: mockGetProgramByIdOrSlug,
    getSemesters: mockGetSemesters,
    getRoutines: mockGetRoutines,
    getProfiles: mockGetProfiles,
    getNotices: vi.fn<() => unknown[]>(() => []),
    getDepartmentSemesterCount: mockGetDepartmentSemesterCount,
    getTransactions: vi.fn<() => unknown[]>(() => []),
    createTransaction: vi.fn(),
    toggleStudentHold: vi.fn(),
    logAction: vi.fn(),
  },
}));

vi.mock("@/lib/services/bdEducationService", () => ({
  BD_ERP_UPDATED_EVENT: "unicampus:bd-erp-updated",
  bdEducationService: {
    hydrateFromSupabase: vi.fn(async () => {}),
    getExamTerms: mockGetExamTerms,
  },
}));

vi.mock("@/lib/supabase/syncBridge", async (importOriginal) => {
  const actual = await importOriginal<typeof import("@/lib/supabase/syncBridge")>();
  return {
    ...actual,
    supabaseSyncBridge: {
      ...actual.supabaseSyncBridge,
      isLive: mockIsLive,
      fetchStudentGrades: mockFetchStudentGrades,
      upsertAdvisingSubmission: vi.fn(async () => true),
      upsertAssignmentSubmission: vi.fn(async () => true),
      fetchCourseMaterials: vi.fn(async () => []),
    },
  };
});

vi.mock("@/lib/attendanceService", () => ({
  fetchStudentAttendanceSummary: vi.fn(async () => null),
}));

import AcademicProgressPage from "@/app/dashboard/progress/page";
import StudentAssignmentsPage from "@/app/assignments/page";
import TeacherAdvisingPage from "@/app/teacher/advising/page";
import {
  buildLiveAdvisingOfferings,
  evaluatePrerequisites,
  hasPassedSubject,
} from "@/components/advising/advisingData";
import { ExamAdmitCardModal } from "@/components/common/ExamAdmitCardModal";
import { SemesterFeesTab } from "@/components/payments/SemesterFeesTab";
import { evaluateStudentGradesByScale } from "@/components/progress/progressHelpers";
import { TeachingTab } from "@/components/settings/TeachingTab";
import type { SettingsFormState } from "@/components/settings/settingsTypes";
import { BUILT_IN_ACADEMIC_PROGRAMS } from "@/lib/academicPrograms";
import { assignmentService } from "@/lib/services/assignmentService";
import { materialsService } from "@/lib/services/materialsService";
import { studentPaymentService } from "@/lib/services/studentPaymentService";
import type { SyncStudentGradeRow } from "@/lib/supabase/syncBridge";
import type { Department, ExamTerm, Profile, SemesterInvoice, Subject } from "@/types/admin";

(globalThis as { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT =
  true;

describe("M5 Cross-Platform Parity & Unassigned Portal Fixes", () => {
  beforeEach(() => {
    window.localStorage.clear();
    vi.clearAllMocks();
    mockIsLive.mockReturnValue(false);
    mockUseAdminAuth.mockReturnValue({ currentUser: null, isDemoMode: false });
    mockGetExamTerms.mockReturnValue([]);
    mockGetSemesters.mockReturnValue([]);
    mockGetRoutines.mockReturnValue([]);
    mockGetProfiles.mockReturnValue([]);
    mockGetSubjects.mockReturnValue([]);
    mockGetDepartments.mockReturnValue([]);
    mockGetPrograms.mockReturnValue(BUILT_IN_ACADEMIC_PROGRAMS);
    mockGetProgramByIdOrSlug.mockReturnValue(undefined);
    mockFetchStudentGrades.mockResolvedValue([]);
    mockGetStudentSubmission.mockReturnValue(null);
  });

  afterEach(() => {
    vi.restoreAllMocks();
  });

  it("progressHelpers groups by exam_term_id first when two terms share identical examTermName", () => {
    const terms: Pick<ExamTerm, "id" | "name">[] = [
      { id: "term-mt-1", name: "Model Test" },
      { id: "term-mt-2", name: "Model Test" },
    ];
    const g1: SyncStudentGradeRow = {
      studentId: "S1",
      studentName: "Amina",
      semesterName: "Class 9",
      section: "A",
      instructorName: "T1",
      courseCode: "BAN-101",
      courseTitle: "Bangla",
      credits: 0,
      attendance: 0,
      quiz: 0,
      midterm: 0,
      lab: 0,
      finalExam: 85,
      total: 85,
      gpa: 5.0,
      letterGrade: "A+",
      isSubmitted: true,
      examTermId: "term-mt-1",
      examTermName: "Model Test",
    };
    const g2: SyncStudentGradeRow = {
      ...g1,
      total: 65,
      gpa: 3.5,
      letterGrade: "A-",
      examTermId: "term-mt-2",
      examTermName: "Model Test",
    };

    const res = evaluateStudentGradesByScale([g1, g2], [], "gpa_5", {
      examTerms: terms,
    });
    expect(res.termCount).toBe(2);
    expect(res.finalGpa).toBe(4.25);
  });

  it("AcademicProgressPage isolates distinct examTermIds sharing the same examTermName", async () => {
    const sscProg = BUILT_IN_ACADEMIC_PROGRAMS.find((p) => p.slug === "secondary_ssc")!;
    const deptSsc: Department = {
      id: "dept-ssc",
      name: "SSC Science",
      code: "SSC",
      head_teacher_id: null,
      program_id: sscProg.id,
      credit_mode: "closed",
    };
    const stu: Profile = {
      id: "stu-1",
      full_name: "Nadia",
      email: "nadia@school.edu.bd",
      role: "student",
      student_id: "26-SSC-001",
      department_id: "dept-ssc",
      department_name: "SSC Science",
      program_id: sscProg.id,
      semester_id: "sem-9",
      semester_name: "Class 9",
      teacher_code: null,
      avatar_url: "",
      created_at: "2026-01-01T00:00:00Z",
      is_approved: true,
      account_status: "active",
    };

    mockUseAdminAuth.mockReturnValue({ currentUser: stu, isDemoMode: false });
    mockGetDepartments.mockReturnValue([deptSsc]);
    mockGetProgramByIdOrSlug.mockReturnValue(sscProg);
    mockGetExamTerms.mockReturnValue([
      {
        id: "term-mt-1",
        program_id: sscProg.id,
        program_slug: sscProg.slug,
        academic_year: "2026",
        name: "Model Test",
        exam_type: "model_test",
        weight_percent: 50,
        is_published: true,
        is_locked: true,
      },
      {
        id: "term-mt-2",
        program_id: sscProg.id,
        program_slug: sscProg.slug,
        academic_year: "2026",
        name: "Model Test",
        exam_type: "model_test",
        weight_percent: 50,
        is_published: true,
        is_locked: true,
      },
    ]);

    window.localStorage.setItem(
      "unicampus:all-student-grades",
      JSON.stringify([
        {
          studentProfileId: "stu-1",
          studentId: "26-SSC-001",
          studentName: "Nadia",
          semesterName: "Class 9",
          section: "A",
          instructorName: "T1",
          courseCode: "SSC-101",
          courseTitle: "Bangla",
          credits: 0,
          total: 85,
          gpa: 5.0,
          letterGrade: "A+",
          isSubmitted: true,
          examTermId: "term-mt-1",
          examTermName: "Model Test",
        },
        {
          studentProfileId: "stu-1",
          studentId: "26-SSC-001",
          studentName: "Nadia",
          semesterName: "Class 9",
          section: "A",
          instructorName: "T1",
          courseCode: "SSC-101",
          courseTitle: "Bangla",
          credits: 0,
          total: 65,
          gpa: 3.5,
          letterGrade: "A-",
          isSubmitted: true,
          examTermId: "term-mt-2",
          examTermName: "Model Test",
        },
      ])
    );

    const container = document.createElement("div");
    document.body.appendChild(container);
    const root: Root = createRoot(container);

    await act(async () => {
      root.render(React.createElement(AcademicProgressPage));
    });
    await act(async () => {
      await Promise.resolve();
      await Promise.resolve();
    });

    expect(container.textContent).toContain("2 of 2 subjects evaluated");
    expect(container.textContent).toContain("4.25");

    await act(async () => {
      root.unmount();
    });
    container.remove();
  });

  it("evaluatePrerequisites & hasPassedSubject fail closed when isSubmitted is omitted", () => {
    const grades = [{ courseCode: "CSE-1101", gpa: 4.0, letterGrade: "A+" }];
    expect(hasPassedSubject("CSE-1101", grades)).toBe(false);
    const res = evaluatePrerequisites(["CSE-1101"], grades);
    expect(res.prereqMet).toBe(false);
    expect(res.missingPrerequisites).toEqual(["CSE-1101"]);

    const offerings = buildLiveAdvisingOfferings({
      subjects: [
        {
          id: "sub-1",
          department_id: "dept-cse",
          semester_id: "sem-1",
          code: "CSE 2101",
          title: "Data Structures",
          credit: 3,
          type: "Theory",
          credit_mode: "open",
        },
      ],
      routines: [],
      departments: [
        { id: "dept-cse", name: "CSE", code: "CSE", head_teacher_id: null },
      ],
      lockedCourseCodes: ["CSE-2101"],
    });
    expect(offerings[0].isLocked).toBe(true);
  });

  it("TeacherAdvisingPage isolates per-student grades via offline fallback and blocks unmet prerequisites", async () => {
    const ugProg = BUILT_IN_ACADEMIC_PROGRAMS.find((p) => p.slug === "undergraduate")!;
    const deptCse: Department = {
      id: "dept-cse",
      name: "Computer Science",
      code: "CSE",
      head_teacher_id: null,
      program_id: ugProg.id,
      credit_mode: "open",
    };
    const teacher: Profile = {
      id: "fac-1",
      full_name: "Dr. Karim",
      email: "karim@uni.edu",
      role: "teacher",
      student_id: null,
      teacher_code: "FAC-1",
      department_id: "dept-cse",
      department_name: "Computer Science",
      program_id: ugProg.id,
      semester_id: null,
      avatar_url: "",
      created_at: "2026-01-01T00:00:00Z",
      is_approved: true,
      account_status: "active",
    };
    const subjects: Subject[] = [
      {
        id: "sub-algo",
        department_id: "dept-cse",
        semester_id: "sem-3",
        code: "CSE-3101",
        title: "Algorithms",
        credit: 3,
        type: "Theory",
        credit_mode: "open",
        prerequisites: ["CSE-2101"],
      },
    ];

    mockUseAdminAuth.mockReturnValue({ currentUser: teacher, isDemoMode: false });
    mockGetDepartments.mockReturnValue([deptCse]);
    mockGetSubjects.mockReturnValue(subjects);
    mockGetSemesters.mockReturnValue([
      { id: "sem-3", department_id: "dept-cse", name: "3rd Semester", order_index: 3 },
    ]);

    // Student A passed CSE-2101, Student B did not!
    window.localStorage.setItem(
      "unicampus:all-student-grades",
      JSON.stringify([
        {
          studentId: "26-CSE-001",
          studentName: "Student A",
          semesterName: "2nd Semester",
          courseCode: "CSE-2101",
          courseTitle: "DS",
          credits: 3,
          total: 85,
          gpa: 4.0,
          letterGrade: "A+",
          isSubmitted: true,
        },
      ])
    );

    window.localStorage.setItem(
      "unicampus:advising-submissions-v1",
      JSON.stringify([
        {
          id: "sub-b",
          studentId: "26-CSE-002",
          studentName: "Student B",
          departmentCode: "CSE",
          semesterName: "3rd Semester",
          cgpa: 3.2,
          maxCredits: 18,
          items: [{ courseCode: "CSE-3101", sectionId: "cse-3101-sec-a", addedAt: "" }],
          status: "submitted",
          submittedAt: "2026-12-01T00:00:00Z",
        },
      ])
    );

    const container = document.createElement("div");
    document.body.appendChild(container);
    const root: Root = createRoot(container);

    await act(async () => {
      root.render(React.createElement(TeacherAdvisingPage));
    });
    await act(async () => {
      await Promise.resolve();
      await Promise.resolve();
    });

    expect(container.textContent).toContain("Missing: CSE-2101");
    expect(container.textContent).toContain("Unmet Prereq");
    const approveBtn = Array.from(container.querySelectorAll("button")).find((b) =>
      b.textContent?.includes("Approve & Enroll")
    );
    expect(approveBtn).toBeDefined();
    expect(approveBtn!.disabled).toBe(true);

    await act(async () => {
      root.unmount();
    });
    container.remove();
  });

  it("materialsService fails closed on cross-dept and null-dept materials when departmentId is set", () => {
    mockGetSubjects.mockReturnValue([
      {
        id: "sub-eee",
        department_id: "dept-eee",
        semester_id: "sem-1",
        code: "EEE-101",
        title: "Circuits",
        credit: 3,
        type: "Theory",
      },
    ]);
    window.localStorage.setItem(
      "unicampus:course-materials-v1",
      JSON.stringify([
        {
          id: "m-null-eee",
          departmentId: null,
          courseCode: "EEE-101",
          courseTitle: "Circuits",
          title: "EEE Slide",
          type: "Slides",
          format: "PDF",
          moduleTag: "Slides",
          fileSize: "1 MB",
          instructorName: "T1",
          downloads: 0,
          createdAt: "2026-12-01T00:00:00Z",
        },
        {
          id: "m-null-unknown",
          departmentId: null,
          courseCode: "GEN-999",
          courseTitle: "Other",
          title: "Other Slide",
          type: "Slides",
          format: "PDF",
          moduleTag: "Slides",
          fileSize: "1 MB",
          instructorName: "T2",
          downloads: 0,
          createdAt: "2026-12-01T00:00:00Z",
        },
        {
          id: "m-cse",
          departmentId: "dept-cse",
          courseCode: "CSE-101",
          courseTitle: "Intro CS",
          title: "CSE Slide",
          type: "Slides",
          format: "PDF",
          moduleTag: "Slides",
          fileSize: "1 MB",
          instructorName: "T3",
          downloads: 0,
          createdAt: "2026-12-01T00:00:00Z",
        },
      ])
    );

    const groups = materialsService.getStudentCourseGroups({
      isDemoMode: false,
      departmentId: "dept-cse",
      departmentCode: "CSE",
    });
    expect(groups.map((g) => g.courseCode)).toEqual(["CSE-101"]);
  });

  it("materialsService fails closed in non-demo mode when student department is unassigned or GEN", () => {
    window.localStorage.setItem(
      "unicampus:course-materials-v1",
      JSON.stringify([
        {
          id: "m-gen",
          departmentId: null,
          courseCode: "GEN-101",
          courseTitle: "General Study",
          title: "Unscoped Slide",
          type: "Slides",
          format: "PDF",
          moduleTag: "Slides",
          fileSize: "1 MB",
          instructorName: "T1",
          downloads: 0,
          createdAt: "2026-12-01T00:00:00Z",
        },
        {
          id: "m-cse",
          departmentId: "dept-cse",
          courseCode: "CSE-101",
          courseTitle: "Intro CS",
          title: "CSE Slide",
          type: "Slides",
          format: "PDF",
          moduleTag: "Slides",
          fileSize: "1 MB",
          instructorName: "T2",
          downloads: 0,
          createdAt: "2026-12-01T00:00:00Z",
        },
      ])
    );

    expect(
      materialsService.getStudentCourseGroups({ isDemoMode: false })
    ).toEqual([]);
    expect(
      materialsService.getStudentCourseGroups({
        isDemoMode: false,
        departmentId: "",
        departmentCode: "GEN",
      })
    ).toEqual([]);
    expect(
      materialsService.getStudentCourseGroups({
        isDemoMode: false,
        departmentId: "",
        departmentCode: "",
      })
    ).toEqual([]);
    // Demo Mode keeps local demo preview accessible
    expect(
      materialsService
        .getStudentCourseGroups({
          isDemoMode: true,
          departmentId: "",
          departmentCode: "GEN",
        })
        .map((g) => g.courseCode)
    ).toEqual(["GEN-101", "CSE-101"]);
  });

  it("StudentAssignmentsPage fails closed when unassigned, scopes by department, and locks Graded submissions read-only", async () => {
    const deptCse: Department = {
      id: "dept-cse",
      name: "Computer Science",
      code: "CSE",
      head_teacher_id: null,
    };
    mockGetDepartments.mockReturnValue([deptCse]);

    window.localStorage.setItem(
      "unicampus:assignments-v1",
      JSON.stringify([
        {
          id: "asg-cse",
          departmentId: "dept-cse",
          courseCode: "CSE-101",
          courseTitle: "Intro CS",
          title: "CSE Lab 1",
          description: "Scoped CSE task",
          type: "Lab Report",
          dueDate: "2026-12-20",
          maxMarks: 20,
          instructorName: "Dr. Karim",
          createdAt: "2026-12-01T00:00:00Z",
        },
        {
          id: "asg-eee",
          departmentId: "dept-eee",
          courseCode: "EEE-101",
          courseTitle: "Circuits",
          title: "EEE Lab 1",
          description: "Other dept task",
          type: "Lab Report",
          dueDate: "2026-12-20",
          maxMarks: 20,
          instructorName: "Dr. Rahman",
          createdAt: "2026-12-01T00:00:00Z",
        },
        {
          id: "asg-gen",
          departmentId: null,
          courseCode: "GEN-101",
          courseTitle: "General",
          title: "Unscoped Task",
          description: "Null dept task",
          type: "Assignment",
          dueDate: "2026-12-20",
          maxMarks: 10,
          instructorName: "Dr. Ali",
          createdAt: "2026-12-01T00:00:00Z",
        },
      ])
    );

    // 1. Unassigned student in non-demo mode fails closed (0 tasks visible)
    const unassignedStu: Profile = {
      id: "stu-unassigned",
      full_name: "Unassigned Student",
      email: "unassigned@uni.edu",
      role: "student",
      student_id: "Pending ID",
      teacher_code: null,
      department_id: "",
      department_name: "",
      semester_id: null,
      avatar_url: "",
      created_at: "2026-01-01T00:00:00Z",
      is_approved: true,
      account_status: "active",
    };
    mockUseAdminAuth.mockReturnValue({ currentUser: unassignedStu, isDemoMode: false });

    const container = document.createElement("div");
    document.body.appendChild(container);
    let root: Root = createRoot(container);

    await act(async () => {
      root.render(React.createElement(StudentAssignmentsPage));
    });
    await act(async () => {
      await Promise.resolve();
      await Promise.resolve();
    });

    expect(container.textContent).toContain("All Tasks (0)");
    expect(container.textContent).toContain("No assignments in this view");
    expect(container.textContent).not.toContain("CSE Lab 1");
    expect(container.textContent).not.toContain("Unscoped Task");

    await act(async () => {
      root.unmount();
    });

    // 2. Assigned CSE student sees only CSE task, and Graded submission opens read-only modal
    const cseStu: Profile = {
      ...unassignedStu,
      id: "stu-cse-1",
      full_name: "Nadia",
      student_id: "26-CSE-001",
      department_id: "dept-cse",
      department_name: "Computer Science",
    };
    mockUseAdminAuth.mockReturnValue({ currentUser: cseStu, isDemoMode: false });
    window.localStorage.setItem(
      "unicampus:assignment-submissions-v1",
      JSON.stringify([
        {
          id: "sub-1",
          assignmentId: "asg-cse",
          studentId: "26-CSE-001",
          studentName: "Nadia",
          fileName: "lab1.pdf",
          submittedAt: "2026-12-05T00:00:00Z",
          status: "Graded",
          marks: 19,
          feedback: "Well structured",
        },
      ])
    );

    root = createRoot(container);
    await act(async () => {
      root.render(React.createElement(StudentAssignmentsPage));
    });
    await act(async () => {
      await Promise.resolve();
      await Promise.resolve();
    });

    expect(container.textContent).toContain("All Tasks (1)");
    expect(container.textContent).toContain("CSE Lab 1");
    expect(container.textContent).not.toContain("EEE Lab 1");
    expect(container.textContent).not.toContain("Unscoped Task");
    expect(container.textContent).toContain("Graded: 19 / 20");

    const viewBtn = Array.from(container.querySelectorAll("button")).find((b) =>
      b.textContent?.includes("View Submission")
    );
    expect(viewBtn).toBeDefined();

    await act(async () => {
      viewBtn!.click();
    });

    expect(document.body.textContent).toContain("Graded (19 / 20) — Submission Locked");
    const submitBtn = Array.from(document.body.querySelectorAll("button")).find((b) =>
      b.textContent?.includes("Submit Assignment")
    );
    expect(submitBtn).toBeUndefined();
    const linkInput = document.body.querySelector("#sub-link") as HTMLInputElement | null;
    expect(linkInput).not.toBeNull();
    expect(linkInput!.disabled).toBe(true);

    await act(async () => {
      root.unmount();
    });
    container.remove();
  });

  it("assignmentService preserves departmentId/instructorId and refuses overwriting Graded submissions", () => {
    const created = assignmentService.createAssignment(
      {
        courseCode: "CSE-101",
        courseTitle: "Intro CS",
        title: "Lab 1",
        description: "Desc",
        type: "Lab Report",
        dueDate: "2026-12-20",
        maxMarks: 20,
        instructorName: "Dr. Karim",
      },
      { departmentId: "dept-cse", instructorId: "fac-1" }
    );
    expect(created.departmentId).toBe("dept-cse");
    expect(created.instructorId).toBe("fac-1");

    const sub = assignmentService.submitWork({
      assignmentId: created.id,
      studentId: "26-CSE-001",
      studentName: "Nadia",
      fileName: "lab1.pdf",
    });
    assignmentService.gradeSubmission(sub.id, 19, "Excellent");

    const afterAttempt = assignmentService.submitWork({
      assignmentId: created.id,
      studentId: "26-CSE-001",
      studentName: "Nadia",
      fileName: "overwrite.pdf",
    });
    expect(afterAttempt.status).toBe("Graded");
    expect(afterAttempt.fileName).toBe("lab1.pdf");
    expect(afterAttempt.marks).toBe(19);
  });

  it("SemesterFeesTab enables <1000 BDT full payment & studentPaymentService persists Demo monthly paid status and 0 fees", () => {
    const smallInv: SemesterInvoice = {
      id: "inv-small",
      invoice_no: "MNT-2026-0001",
      student_id: "26-PRI-001",
      student_name: "Ayan",
      department_name: "Class 4",
      semester_name: "Class 4",
      term_label: "December 2026",
      due_date: "2026-12-20",
      line_items: [
        { id: "li-1", label: "Monthly Tuition", category: "Tuition", amount: 500 },
      ],
      total_amount: 500,
      paid_amount: 0,
      due_amount: 500,
      status: "Pending",
      last_paid_at: null,
    };

    const container = document.createElement("div");
    document.body.appendChild(container);
    const root: Root = createRoot(container);

    act(() => {
      root.render(
        React.createElement(SemesterFeesTab, {
          invoices: [smallInv],
          onOpenGateway: () => {},
          onViewReceipt: () => {},
        })
      );
    });

    const moneybagBtn = Array.from(container.querySelectorAll("button")).find((b) =>
      b.textContent?.includes("via Moneybag")
    );
    expect(moneybagBtn).toBeDefined();
    expect(moneybagBtn!.disabled).toBe(false);

    act(() => {
      root.unmount();
    });
    container.remove();

    // Verify 0 monthlyTuitionFee is preserved and Demo monthly invoice persists Paid state
    const monthlyCtx = {
      id: "stu-pri-1",
      studentId: "26-PRI-001",
      name: "Ayan",
      departmentName: "Primary",
      semesterName: "Class 4",
      billingModel: "monthly" as const,
      monthlyTuitionFee: 0,
    };
    const initialMonthly = studentPaymentService.getInvoices(monthlyCtx);
    expect(initialMonthly[0].line_items[0].amount).toBe(0);

    studentPaymentService.recordGatewayPayment({
      invoiceId: initialMonthly[0].id,
      amount: initialMonthly[0].due_amount,
      gateway: "moneybag",
      payer: monthlyCtx,
    });

    const reloadedMonthly = studentPaymentService.getInvoices(monthlyCtx);
    expect(reloadedMonthly[0].status).toBe("Paid");
    expect(reloadedMonthly[0].due_amount).toBe(0);
  });

  it("ExamAdmitCardModal denies clearance when zero attendance sessions exist and uses student program terminology", async () => {
    const sscProg = BUILT_IN_ACADEMIC_PROGRAMS.find((p) => p.slug === "secondary_ssc")!;
    const deptSsc: Department = {
      id: "dept-ssc",
      name: "SSC Science",
      code: "SSC",
      head_teacher_id: null,
      program_id: sscProg.id,
      credit_mode: "closed",
    };
    const ugProg = BUILT_IN_ACADEMIC_PROGRAMS.find((p) => p.slug === "undergraduate")!;
    const deptCse: Department = {
      id: "dept-cse",
      name: "Computer Science",
      code: "CSE",
      head_teacher_id: null,
      program_id: ugProg.id,
      credit_mode: "open",
    };
    mockGetDepartments.mockReturnValue([deptSsc, deptCse]);
    mockGetSubjects.mockReturnValue([
      {
        id: "sub-ssc",
        department_id: "dept-ssc",
        semester_id: "sem-9",
        code: "SSC-101",
        title: "Bangla",
        credit: 0,
        type: "Theory",
        credit_mode: "closed",
      },
    ]);

    const container = document.createElement("div");
    document.body.appendChild(container);
    const root: Root = createRoot(container);

    await act(async () => {
      root.render(
        React.createElement(ExamAdmitCardModal, {
          open: true,
          onClose: () => {},
          studentProfileId: "stu-ssc-1",
          studentName: "Nadia",
          studentId: "26-SSC-001",
          departmentId: "dept-ssc",
          departmentName: "SSC Science",
          semesterName: "Class 9",
        })
      );
    });

    expect(container.textContent).toContain("Pending sessions");
    expect(container.textContent).toContain("PROVISIONAL PREVIEW");
    expect(container.textContent).not.toContain("CLEARED FOR HALL ENTRY");
    // Student's own program (SSC) uses "Class" termLabel rather than UG "Semester"
    expect(container.textContent).toContain("Class Final Exam Admit Card");

    await act(async () => {
      root.unmount();
    });
    container.remove();
  });

  it("TeachingTab renders BD Board 5.00 Scale vs UGC 4.00 Scale based on gradingScale", () => {
    const form: SettingsFormState = {
      displayName: "Dr. Karim",
      phone: "017",
      officeRoom: "101",
      campus: "permanent",
      emergencyContact: "",
      defaultAvailability: "In Office",
      autoInClassStatus: true,
      qrInterval: "15s",
      lateGracePeriod: "10 min",
      enableBackupPin: true,
      allowAdvisingRequests: true,
      autoSaveGradebook: true,
      studentDirectMessages: true,
      examControllerCirculars: true,
      upcomingClassReminders: true,
      gradeSubmissionDeadlines: true,
      emailDigest: "Instant",
      emailAlerts: true,
      smsAlerts: true,
      routineUpdates: true,
      twoFactor: false,
    };

    const container = document.createElement("div");
    document.body.appendChild(container);
    const root: Root = createRoot(container);

    act(() => {
      root.render(
        React.createElement(TeachingTab, {
          form,
          gradingScale: "gpa_5",
          onUpdateField: () => {},
        })
      );
    });
    expect(container.textContent).toContain("BD Board 5.00 Scale");

    act(() => {
      root.render(
        React.createElement(TeachingTab, {
          form,
          gradingScale: "cgpa_4",
          onUpdateField: () => {},
        })
      );
    });
    expect(container.textContent).toContain("UGC 4.00 Scale");

    act(() => {
      root.unmount();
    });
    container.remove();
  });
});
