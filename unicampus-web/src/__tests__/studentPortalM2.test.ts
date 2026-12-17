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
  mockUpsertAdvisingSubmission,
  mockFetchStudentGrades,
  mockGetExamTerms,
  mockUseAdminAuth,
} = vi.hoisted(() => ({
  mockIsLive: vi.fn(() => false),
  mockGetSubjects: vi.fn<() => unknown[]>(() => []),
  mockGetDepartments: vi.fn<() => unknown[]>(() => []),
  mockGetPrograms: vi.fn<() => unknown[]>(() => []),
  mockGetProgramByIdOrSlug: vi.fn<() => unknown>(() => undefined),
  mockGetSemesters: vi.fn<() => unknown[]>(() => []),
  mockGetRoutines: vi.fn<() => unknown[]>(() => []),
  mockGetProfiles: vi.fn<() => unknown[]>(() => []),
  mockGetDepartmentSemesterCount: vi.fn<() => number>(() => 2),
  mockUpsertAdvisingSubmission: vi.fn(async () => {}),
  mockFetchStudentGrades: vi.fn<() => Promise<unknown[]>>(async () => []),
  mockGetExamTerms: vi.fn<() => unknown[]>(() => []),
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

vi.mock("@/context/AdminAuthContext", () => ({
  useAdminAuth: mockUseAdminAuth,
}));

vi.mock("@/lib/services/adminService", () => ({
  PROGRAMS_UPDATED_EVENT: "unicampus:programs-updated",
  adminService: {
    hydrateFromSupabase: vi.fn(async () => {}),
    getSubjects: mockGetSubjects,
    getDepartments: mockGetDepartments,
    getPrograms: mockGetPrograms,
    getProgramByIdOrSlug: mockGetProgramByIdOrSlug,
    getSemesters: mockGetSemesters,
    getRoutines: mockGetRoutines,
    getProfiles: mockGetProfiles,
    getNotices: vi.fn<() => unknown[]>(() => []),
    getDepartmentSemesterCount: mockGetDepartmentSemesterCount,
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
      upsertAdvisingSubmission: mockUpsertAdvisingSubmission,
      fetchStudentGrades: mockFetchStudentGrades,
    },
  };
});

import AdvisingPage from "@/app/advising/page";
import DashboardPage from "@/app/dashboard/page";
import AcademicProgressPage from "@/app/dashboard/progress/page";
import RoutinePage from "@/app/routine/page";
import {
  ADMIN_SETTINGS_STORAGE_KEY,
  ADMIN_SETTINGS_UPDATED_EVENT,
} from "@/lib/adminSettings";
import { GpaSimulatorModal } from "@/components/progress/GpaSimulatorModal";
import { TranscriptPreviewModal } from "@/components/progress/TranscriptPreviewModal";
import type { CourseRecord } from "@/components/progress/progressData";
import {
  evaluateGpa5Simulation,
  evaluateStudentGradesByScale,
  filterStudentPublishedGrades,
  resolveSafeCredits,
} from "@/components/progress/progressHelpers";
import {
  advisingService,
  calculateSubmissionCredits,
} from "@/lib/services/advisingService";
import { BUILT_IN_ACADEMIC_PROGRAMS } from "@/lib/academicPrograms";
import type { SyncStudentGradeRow } from "@/lib/supabase/syncBridge";
import type { Department, ExamTerm, Profile, Subject } from "@/types/admin";

(globalThis as { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT =
  true;

describe("M2 Student Portal & Progress Helpers", () => {
  beforeEach(() => {
    window.localStorage.clear();
    vi.clearAllMocks();
    mockIsLive.mockReturnValue(false);
    mockUseAdminAuth.mockReturnValue({ currentUser: null, isDemoMode: true });
    mockGetExamTerms.mockReturnValue([]);
    mockGetSemesters.mockReturnValue([]);
    mockGetRoutines.mockReturnValue([]);
    mockGetProfiles.mockReturnValue([]);
    mockFetchStudentGrades.mockResolvedValue([]);
    mockGetProgramByIdOrSlug.mockReturnValue(undefined);
    mockGetDepartmentSemesterCount.mockReturnValue(2);
  });

  afterEach(() => {
    vi.restoreAllMocks();
  });

  it("resolveSafeCredits preserves 0 credits and never coerces 0 to 3", () => {
    expect(resolveSafeCredits(0, 3, 3)).toBe(0);
    expect(resolveSafeCredits(undefined, 0, 3)).toBe(0);
    expect(resolveSafeCredits(null, null, 3)).toBe(3);
    expect(resolveSafeCredits(Number.NaN, 1.5, 3)).toBe(1.5);
  });

  it("filterStudentPublishedGrades excludes unsubmitted drafts even with total > 0 and excludes unpublished exam terms", () => {
    const terms: ExamTerm[] = [
      {
        id: "term-pub",
        program_id: "prog-secondary-ssc",
        program_slug: "secondary_ssc",
        academic_year: "2026",
        name: "Annual Exam 2026",
        exam_type: "annual",
        weight_percent: 100,
        is_published: true,
        is_locked: true,
      },
      {
        id: "term-unpub",
        program_id: "prog-secondary-ssc",
        program_slug: "secondary_ssc",
        academic_year: "2026",
        name: "Half-Yearly 2026",
        exam_type: "half_yearly",
        weight_percent: 50,
        is_published: false,
        is_locked: false,
      },
    ];

    const rows: Array<Partial<SyncStudentGradeRow>> = [
      {
        courseCode: "BAN-101",
        isSubmitted: true,
        examTermId: "term-pub",
        examTermName: "Annual Exam 2026",
        total: 84,
      },
      {
        courseCode: "ENG-101",
        isSubmitted: false,
        examTermId: "term-pub",
        examTermName: "Annual Exam 2026",
        total: 75,
      },
      {
        courseCode: "MAT-101",
        isSubmitted: true,
        examTermId: "term-unpub",
        examTermName: "Half-Yearly 2026",
        total: 88,
      },
      {
        courseCode: "PHY-101",
        isSubmitted: true,
        examTermId: null,
        examTermName: "Half-Yearly 2026",
        total: 90,
      },
    ];

    const filtered = filterStudentPublishedGrades(rows, terms);
    expect(filtered.map((r) => r.courseCode)).toEqual(["BAN-101"]);
  });

  it("evaluateStudentGradesByScale applies BD Board gpa_5 rules (compulsory fail => 0.00, 4th-subject bonus, 0-credit preservation)", () => {
    const subjects: Array<Pick<Subject, "code" | "credit" | "is_optional_subject">> = [
      { code: "SSC-101", credit: 0, is_optional_subject: false },
      { code: "SSC-107", credit: 0, is_optional_subject: false },
      { code: "SSC-126", credit: 0, is_optional_subject: true },
    ];

    const passingGrades: SyncStudentGradeRow[] = [
      {
        studentId: "S1",
        studentName: "Amina",
        semesterName: "Class 9",
        section: "A",
        instructorName: "Teacher 1",
        courseCode: "SSC-101",
        courseTitle: "Bangla",
        credits: 0,
        attendance: 0,
        quiz: 0,
        midterm: 0,
        lab: 0,
        finalExam: 0,
        total: 82,
        gpa: 5.0,
        letterGrade: "A+",
        isSubmitted: true,
        examTermId: "term-1",
      },
      {
        studentId: "S1",
        studentName: "Amina",
        semesterName: "Class 9",
        section: "A",
        instructorName: "Teacher 1",
        courseCode: "SSC-107",
        courseTitle: "English",
        credits: 0,
        attendance: 0,
        quiz: 0,
        midterm: 0,
        lab: 0,
        finalExam: 0,
        total: 72,
        gpa: 4.0,
        letterGrade: "A",
        isSubmitted: true,
        examTermId: "term-1",
      },
      {
        studentId: "S1",
        studentName: "Amina",
        semesterName: "Class 9",
        section: "A",
        instructorName: "Teacher 1",
        courseCode: "SSC-126",
        courseTitle: "Higher Math",
        credits: 0,
        attendance: 0,
        quiz: 0,
        midterm: 0,
        lab: 0,
        finalExam: 0,
        total: 85,
        gpa: 5.0,
        letterGrade: "A+",
        isSubmitted: true,
        isOptionalSubject: true,
        examTermId: "term-1",
      },
    ];

    const passEval = evaluateStudentGradesByScale(passingGrades, subjects, "gpa_5");
    expect(passEval.finalGpa).toBe(5.0); // (5 + 4 + (5-2)) / 2 = 6.0 -> capped 5.00
    expect(passEval.isPass).toBe(true);
    expect(passEval.completedCredits).toBe(0);
    expect(passEval.gradedCredits).toBe(0);

    const failCompulsory: SyncStudentGradeRow[] = [
      passingGrades[0],
      {
        ...passingGrades[1],
        total: 42,
        gpa: 0.0,
        letterGrade: "F",
        mcqPassed: false,
      },
      passingGrades[2],
    ];
    const failEval = evaluateStudentGradesByScale(failCompulsory, subjects, "gpa_5");
    expect(failEval.finalGpa).toBe(0);
    expect(failEval.isPass).toBe(false);
    expect(failEval.letterGrade).toBe("F");

    // NaN resilience + cgpa_4 0-credit audit preservation
    const ugcEval = evaluateStudentGradesByScale(
      [
        {
          ...passingGrades[0],
          courseCode: "AUD-101",
          credits: 0,
          gpa: 4.0,
          letterGrade: "A+",
        },
        {
          ...passingGrades[1],
          courseCode: "CSE-101",
          credits: 3,
          gpa: 3.0,
          letterGrade: "B",
        },
      ],
      [],
      "cgpa_4"
    );
    expect(ugcEval.finalGpa).toBe(3.0);
    expect(ugcEval.completedCredits).toBe(3);
  });

  it("evaluateGpa5Simulation enforces compulsory-fail 0.00 and 4th-subject optional bonus", () => {
    const passSim = evaluateGpa5Simulation(
      [
        { code: "BAN", name: "Bangla", credits: 0, grade: "A+", isOptionalSubject: false },
        { code: "ENG", name: "English", credits: 0, grade: "A", isOptionalSubject: false },
        { code: "HM", name: "Higher Math", credits: 0, grade: "A+", isOptionalSubject: true },
      ],
      1,
      4.5
    );
    expect(passSim.projectedSGPA).toBe(5.0);
    expect(passSim.optionalBonusPoints).toBe(3.0);
    expect(passSim.simulatedCGPA).toBe(4.75);

    const failSim = evaluateGpa5Simulation(
      [
        { code: "BAN", name: "Bangla", credits: 0, grade: "A+", isOptionalSubject: false },
        { code: "ENG", name: "English", credits: 0, grade: "F", isOptionalSubject: false },
        { code: "HM", name: "Higher Math", credits: 0, grade: "A+", isOptionalSubject: true },
      ],
      1,
      4.5
    );
    expect(failSim.projectedSGPA).toBe(0);
    expect(failSim.isPass).toBe(false);
  });

  it("advisingService preserves 0 credits and resolves maxCredits from program/department config", () => {
    const deptHsc: Department = {
      id: "dept-hsc",
      name: "HSC Science",
      code: "HSC",
      head_teacher_id: null,
      program_id: "prog-hsc",
      credit_mode: "closed",
      min_credits: 0,
      max_credits: 0,
    };
    const deptCse: Department = {
      id: "dept-cse",
      name: "Computer Science & Engineering",
      code: "CSE",
      head_teacher_id: null,
      program_id: "prog-undergraduate",
    };

    mockGetDepartments.mockReturnValue([deptHsc, deptCse]);
    mockGetPrograms.mockReturnValue(BUILT_IN_ACADEMIC_PROGRAMS);
    mockGetSubjects.mockReturnValue([
      {
        id: "sub-0",
        department_id: "dept-hsc",
        semester_id: "sem-1",
        code: "HSC-101",
        title: "Bangla 1st Paper",
        credit: 0,
        type: "Theory",
        credit_mode: "closed",
      },
      {
        id: "sub-3",
        department_id: "dept-cse",
        semester_id: "sem-1",
        code: "CSE-9999",
        title: "Capstone",
        credit: 3,
        type: "Theory",
        credit_mode: "open",
      },
    ]);

    expect(
      calculateSubmissionCredits(
        [{ courseCode: "HSC-101", sectionId: "sec-a", addedAt: "" }],
        []
      )
    ).toBe(0);

    const csePlan = advisingService.upsertStudentPlan(
      [{ courseCode: "CSE-9999", sectionId: "sec-a", addedAt: "" }],
      "submitted",
      {
        studentId: "26-CSE-1001",
        studentName: "Tariq",
        departmentId: "dept-cse",
        departmentCode: "CSE",
        semesterName: "1st Semester",
        cgpa: 3.2,
      }
    );
    // Undergraduate default max_credits = 18 (not hardcoded 21)
    expect(csePlan.maxCredits).toBe(18);

    const hscPlan = advisingService.upsertStudentPlan(
      [{ courseCode: "HSC-101", sectionId: "sec-a", addedAt: "" }],
      "submitted",
      {
        studentId: "26-HSC-0001",
        studentName: "Rafiq",
        departmentId: "dept-hsc",
        departmentCode: "HSC",
        semesterName: "HSC 1st Year",
        cgpa: 4.9,
      }
    );
    // Closed HSC program max_credits = 0 (not hardcoded 24)
    expect(hscPlan.maxCredits).toBe(0);
  });

  it("filterStudentPublishedGrades blocks examTermId=null grades when any term sharing the same name is unpublished", () => {
    const duplicateNameTerms: ExamTerm[] = [
      {
        id: "term-ssc-hy",
        program_id: "prog-secondary-ssc",
        program_slug: "secondary_ssc",
        academic_year: "2026",
        name: "Half-Yearly Exam",
        exam_type: "half_yearly",
        weight_percent: 50,
        is_published: false,
        is_locked: false,
      },
      {
        id: "term-hsc-hy",
        program_id: "prog-hsc",
        program_slug: "hsc",
        academic_year: "2026",
        name: "Half-Yearly Exam",
        exam_type: "half_yearly",
        weight_percent: 50,
        is_published: true,
        is_locked: true,
      },
    ];

    const leakedNullTermGrade: Partial<SyncStudentGradeRow> = {
      courseCode: "SSC-101",
      isSubmitted: true,
      examTermId: null,
      examTermName: "Half-Yearly Exam",
      total: 82,
    };

    expect(
      filterStudentPublishedGrades([leakedNullTermGrade], duplicateNameTerms)
    ).toEqual([]);
  });

  it("evaluateStudentGradesByScale separates Class 9 and Class 10 grades sharing examTermId=null and examTermName", () => {
    const class9Pass: SyncStudentGradeRow = {
      studentId: "26-SSC-001",
      studentName: "Nadia",
      semesterName: "Class 9",
      section: "A",
      instructorName: "Teacher 1",
      courseCode: "SSC-101",
      courseTitle: "Bangla",
      credits: 0,
      attendance: 0,
      quiz: 0,
      midterm: 0,
      lab: 0,
      finalExam: 0,
      total: 88,
      gpa: 5.0,
      letterGrade: "A+",
      isSubmitted: true,
      examTermId: null,
      examTermName: "Annual Exam 2026",
    };
    const class10Fail: SyncStudentGradeRow = {
      ...class9Pass,
      semesterName: "Class 10",
      total: 25,
      gpa: 0.0,
      letterGrade: "F",
    };

    const evalResult = evaluateStudentGradesByScale(
      [class9Pass, class10Fail],
      [],
      "gpa_5"
    );
    expect(evalResult.termCount).toBe(2);
    expect(evalResult.finalGpa).toBe(2.5);
  });

  it("AcademicProgressPage renders multiple examTermId=null terms for a Class 9 SSC student and displays Class 9 (never Class 12)", async () => {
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
    const sscSubject: Subject = {
      id: "sub-ssc-101",
      department_id: "dept-ssc",
      semester_id: "sem-c9",
      code: "SSC-101",
      title: "Bangla",
      credit: 0,
      type: "Theory",
      credit_mode: "closed",
      is_optional_subject: false,
    };
    const sscStudent: Profile = {
      id: "stu-ssc-1",
      full_name: "Nadia Rahman",
      email: "nadia@unicampus.edu",
      role: "student",
      student_id: "26-SSC-001",
      department_id: "dept-ssc",
      department_name: "SSC Science",
      program_id: sscProgram.id,
      semester_id: "sem-c9",
      semester_name: "Class 9",
      section_name: "A",
      teacher_code: null,
      avatar_url: "",
      created_at: "2026-01-01T00:00:00Z",
      is_approved: true,
      account_status: "active",
    };

    mockUseAdminAuth.mockReturnValue({
      currentUser: sscStudent,
      isDemoMode: false,
    });
    mockGetDepartments.mockReturnValue([deptSsc]);
    mockGetPrograms.mockReturnValue(BUILT_IN_ACADEMIC_PROGRAMS);
    mockGetProgramByIdOrSlug.mockReturnValue(sscProgram);
    mockGetSubjects.mockReturnValue([sscSubject]);
    mockGetSemesters.mockReturnValue([
      { id: "sem-c9", department_id: "dept-ssc", name: "Class 9", order_index: 1 },
      { id: "sem-c10", department_id: "dept-ssc", name: "Class 10", order_index: 2 },
    ]);
    mockGetExamTerms.mockReturnValue([
      {
        id: "term-hy",
        program_id: sscProgram.id,
        program_slug: sscProgram.slug,
        academic_year: "2026",
        name: "Half-Yearly Exam",
        exam_type: "half_yearly",
        weight_percent: 50,
        is_published: true,
        is_locked: true,
      },
      {
        id: "term-ann",
        program_id: sscProgram.id,
        program_slug: sscProgram.slug,
        academic_year: "2026",
        name: "Annual Exam",
        exam_type: "annual",
        weight_percent: 50,
        is_published: true,
        is_locked: true,
      },
    ]);

    const storedGrades: SyncStudentGradeRow[] = [
      {
        studentProfileId: "stu-ssc-1",
        studentId: "26-SSC-001",
        studentName: "Nadia Rahman",
        semesterName: "Class 9",
        section: "A",
        instructorName: "Farhana Karim",
        courseCode: "SSC-101",
        courseTitle: "Bangla",
        credits: 0,
        attendance: 0,
        quiz: 0,
        midterm: 0,
        lab: 0,
        finalExam: 75,
        total: 75,
        gpa: 4.0,
        letterGrade: "A",
        isSubmitted: true,
        examTermId: null,
        examTermName: "Half-Yearly Exam",
      },
      {
        studentProfileId: "stu-ssc-1",
        studentId: "26-SSC-001",
        studentName: "Nadia Rahman",
        semesterName: "Class 9",
        section: "A",
        instructorName: "Farhana Karim",
        courseCode: "SSC-101",
        courseTitle: "Bangla",
        credits: 0,
        attendance: 0,
        quiz: 0,
        midterm: 0,
        lab: 0,
        finalExam: 88,
        total: 88,
        gpa: 5.0,
        letterGrade: "A+",
        isSubmitted: true,
        examTermId: null,
        examTermName: "Annual Exam",
      },
    ];
    window.localStorage.setItem(
      "unicampus:all-student-grades",
      JSON.stringify(storedGrades)
    );

    const container = document.createElement("div");
    document.body.appendChild(container);
    const root: Root = createRoot(container);

    await act(async () => {
      root.render(React.createElement(AcademicProgressPage));
    });
    // Flush async hydrateFromSupabase microtasks inside useEffect
    await act(async () => {
      await Promise.resolve();
      await Promise.resolve();
    });

    const text = container.textContent || "";
    expect(text).toContain("Half-Yearly Exam");
    expect(text).toContain("Annual Exam");
    expect(text).toContain("2 of 2 subjects evaluated");
    expect(text).toContain("2 Subj");
    expect(text).toContain("Class 9 · Half-Yearly Exam");
    expect(text).toContain("Class 9 · Annual Exam");
    expect(text).not.toContain("Class 12");

    // Open TranscriptPreviewModal from AcademicProgressPage and verify "Class 9" (never "Class 4")
    const transcriptBtn = Array.from(container.querySelectorAll("button")).find((btn) =>
      btn.textContent?.includes("Download Progress Report (PDF)")
    );
    expect(transcriptBtn).toBeDefined();
    await act(async () => {
      transcriptBtn!.click();
    });
    const modalText = container.textContent || "";
    expect(modalText).toContain("Official Academic Grade Sheet");
    expect(modalText).toContain("Class 9");
    expect(modalText).not.toContain("Class 4");

    await act(async () => {
      root.unmount();
    });
    container.remove();
  });

  it("TranscriptPreviewModal prefers rawSemesterName and program termLabels over synthesizing Class 4, keeping legacy sem-1 fallback", async () => {
    const sscProgram = BUILT_IN_ACADEMIC_PROGRAMS.find(
      (p) => p.slug === "secondary_ssc"
    )!;
    const container = document.createElement("div");
    document.body.appendChild(container);
    const root: Root = createRoot(container);

    const coursesWithRawName: CourseRecord[] = [
      {
        code: "SSC-101",
        name: "Bangla",
        instructor: "Farhana Karim",
        section: "A",
        credits: 0,
        grade: "A+",
        gradePoint: 5.0,
        status: "Completed",
        semester: "sem-4",
        rawSemesterName: "Class 9",
        examTermName: "Annual Exam",
      },
    ];

    await act(async () => {
      root.render(
        React.createElement(TranscriptPreviewModal, {
          isOpen: true,
          transcriptSemester: "all",
          transcriptCourses: coursesWithRawName,
          studentName: "Nadia Rahman",
          studentId: "26-SSC-001",
          programName: sscProgram.name,
          departmentName: "SSC Science",
          cgpa: 5.0,
          gradingScale: "gpa_5",
          termLabel: "Class",
          courseLabel: "Subject",
          onClose: () => {},
          onSelectSemester: () => {},
          onPrint: () => {},
        })
      );
    });

    expect(container.textContent).toContain("Class 9");
    expect(container.textContent).not.toContain("Class 4");

    // Fallback via program termLabels when rawSemesterName is omitted
    const coursesWithoutRawName: CourseRecord[] = [
      {
        code: "SSC-107",
        name: "English",
        instructor: "Farhana Karim",
        section: "A",
        credits: 0,
        grade: "A",
        gradePoint: 4.0,
        status: "Completed",
        semester: "sem-4",
      },
    ];

    await act(async () => {
      root.render(
        React.createElement(TranscriptPreviewModal, {
          isOpen: true,
          transcriptSemester: "all",
          transcriptCourses: coursesWithoutRawName,
          studentName: "Nadia Rahman",
          studentId: "26-SSC-001",
          programName: sscProgram.name,
          departmentName: "SSC Science",
          cgpa: 4.0,
          gradingScale: "gpa_5",
          termLabel: "Class",
          termLabels: sscProgram.term_labels,
          courseLabel: "Subject",
          onClose: () => {},
          onSelectSemester: () => {},
          onPrint: () => {},
        })
      );
    });

    expect(container.textContent).toContain("Class 9");
    expect(container.textContent).not.toContain("Class 4");

    // Backward-compatible fallback when both rawSemesterName and termLabels are omitted
    const legacyCourses: CourseRecord[] = [
      {
        code: "CSE-101",
        name: "Structured Programming",
        instructor: "Dr. Karim",
        section: "A",
        credits: 3,
        grade: "A+",
        gradePoint: 4.0,
        status: "Completed",
        semester: "sem-1",
      },
    ];

    await act(async () => {
      root.render(
        React.createElement(TranscriptPreviewModal, {
          isOpen: true,
          transcriptSemester: "all",
          transcriptCourses: legacyCourses,
          studentName: "Tariq",
          studentId: "26-CSE-1001",
          gradingScale: "cgpa_4",
          termLabel: "Semester",
          onClose: () => {},
          onSelectSemester: () => {},
          onPrint: () => {},
        })
      );
    });

    expect(container.textContent).toContain("Semester 1");

    await act(async () => {
      root.unmount();
    });
    container.remove();
  });

  it("AdvisingPage excludes unpublished exam-term grades from prerequisite evaluation and CGPA in live mode", async () => {
    const ugProgram = BUILT_IN_ACADEMIC_PROGRAMS.find(
      (p) => p.slug === "undergraduate"
    )!;
    const deptCse: Department = {
      id: "dept-cse",
      name: "Computer Science & Engineering",
      code: "CSE",
      head_teacher_id: null,
      program_id: ugProgram.id,
      credit_mode: "open",
      min_credits: 12,
      max_credits: 18,
    };
    const ugSubjects: Subject[] = [
      {
        id: "sub-cse-101",
        department_id: "dept-cse",
        semester_id: "sem-1",
        code: "CSE-101",
        title: "Structured Programming",
        credit: 3,
        type: "Theory",
        credit_mode: "open",
      },
      {
        id: "sub-cse-201",
        department_id: "dept-cse",
        semester_id: "sem-1",
        code: "CSE-201",
        title: "Data Structures",
        credit: 3,
        type: "Theory",
        credit_mode: "open",
        prerequisites: ["CSE-101"],
      },
    ];
    const ugStudent: Profile = {
      id: "stu-ug-1",
      full_name: "Tariq Mahmud",
      email: "tariq@unicampus.edu",
      role: "student",
      student_id: "26-CSE-1001",
      department_id: "dept-cse",
      department_name: "Computer Science & Engineering",
      program_id: ugProgram.id,
      semester_id: "sem-1",
      semester_name: "1st Semester",
      section_name: "A",
      teacher_code: null,
      avatar_url: "",
      created_at: "2026-01-01T00:00:00Z",
      is_approved: true,
      account_status: "active",
    };

    mockIsLive.mockReturnValue(true);
    mockUseAdminAuth.mockReturnValue({
      currentUser: ugStudent,
      isDemoMode: false,
    });
    mockGetPrograms.mockReturnValue(BUILT_IN_ACADEMIC_PROGRAMS);
    mockGetDepartments.mockReturnValue([deptCse]);
    mockGetSemesters.mockReturnValue([
      { id: "sem-1", department_id: "dept-cse", name: "1st Semester", order_index: 1 },
    ]);
    mockGetSubjects.mockReturnValue(ugSubjects);
    mockGetExamTerms.mockReturnValue([
      {
        id: "term-unpub",
        program_id: ugProgram.id,
        program_slug: ugProgram.slug,
        academic_year: "2026",
        name: "Spring 2026",
        exam_type: "final",
        weight_percent: 100,
        is_published: false,
        is_locked: false,
      },
    ]);
    mockFetchStudentGrades.mockResolvedValue([
      {
        studentProfileId: "stu-ug-1",
        studentId: "26-CSE-1001",
        studentName: "Tariq Mahmud",
        semesterName: "1st Semester",
        section: "A",
        instructorName: "Dr. Karim",
        courseCode: "CSE-101",
        courseTitle: "Structured Programming",
        credits: 3,
        attendance: 10,
        quiz: 10,
        midterm: 25,
        lab: 15,
        finalExam: 35,
        total: 95,
        gpa: 4.0,
        letterGrade: "A+",
        isSubmitted: true,
        examTermId: "term-unpub",
        examTermName: "Spring 2026",
      },
    ]);

    const container = document.createElement("div");
    document.body.appendChild(container);
    const root: Root = createRoot(container);

    await act(async () => {
      root.render(React.createElement(AdvisingPage));
    });
    await act(async () => {
      await Promise.resolve();
      await Promise.resolve();
      await Promise.resolve();
    });

    const text = container.textContent || "";
    expect(text).toContain("Prerequisite missing: CSE-101");
    expect(text).not.toContain("Prerequisite cleared");
    expect(text).not.toContain("Grade: A+");

    const addButtons = Array.from(container.querySelectorAll("button")).filter((btn) =>
      btn.textContent?.includes("Add to Plan")
    );
    expect(addButtons.length).toBe(2);
    // CSE-201 (2nd card) must be disabled while CSE-101 grade is in an unpublished exam term
    expect((addButtons[1] as HTMLButtonElement).disabled).toBe(true);

    await act(async () => {
      root.unmount();
    });
    container.remove();
  });

  it("AcademicProgressPage deduplicates fallback simulator rows, preserves >8 gpa_5 subjects including 4th optional, and labels 0-credit gpa_5 rows Compulsory", async () => {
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
    const sscStudent: Profile = {
      id: "stu-ssc-1",
      full_name: "Nadia Rahman",
      email: "nadia@unicampus.edu",
      role: "student",
      student_id: "26-SSC-001",
      department_id: "dept-ssc",
      department_name: "SSC Science",
      program_id: sscProgram.id,
      semester_id: "sem-c9",
      semester_name: "Class 9",
      section_name: "A",
      teacher_code: null,
      avatar_url: "",
      created_at: "2026-01-01T00:00:00Z",
      is_approved: true,
      account_status: "active",
    };

    mockUseAdminAuth.mockReturnValue({
      currentUser: sscStudent,
      isDemoMode: false,
    });
    mockGetDepartments.mockReturnValue([deptSsc]);
    mockGetPrograms.mockReturnValue(BUILT_IN_ACADEMIC_PROGRAMS);
    mockGetProgramByIdOrSlug.mockReturnValue(sscProgram);
    // Empty deptSubjects forces simulator to fall back to activeCourseDatabase
    mockGetSubjects.mockReturnValue([]);
    mockGetSemesters.mockReturnValue([
      { id: "sem-c9", department_id: "dept-ssc", name: "Class 9", order_index: 1 },
    ]);
    mockGetExamTerms.mockReturnValue([
      {
        id: "term-hy",
        program_id: sscProgram.id,
        program_slug: sscProgram.slug,
        academic_year: "2026",
        name: "Half-Yearly Exam",
        exam_type: "half_yearly",
        weight_percent: 50,
        is_published: true,
        is_locked: true,
      },
      {
        id: "term-ann",
        program_id: sscProgram.id,
        program_slug: sscProgram.slug,
        academic_year: "2026",
        name: "Annual Exam",
        exam_type: "annual",
        weight_percent: 50,
        is_published: true,
        is_locked: true,
      },
    ]);

    window.localStorage.setItem(
      "unicampus:all-student-grades",
      JSON.stringify([
        {
          studentProfileId: "stu-ssc-1",
          studentId: "26-SSC-001",
          studentName: "Nadia Rahman",
          semesterName: "Class 9",
          section: "A",
          instructorName: "Farhana Karim",
          courseCode: "SSC-101",
          courseTitle: "Bangla",
          credits: 0,
          attendance: 0,
          quiz: 0,
          midterm: 0,
          lab: 0,
          finalExam: 75,
          total: 75,
          gpa: 4.0,
          letterGrade: "A",
          isSubmitted: true,
          examTermId: "term-hy",
          examTermName: "Half-Yearly Exam",
        },
        {
          studentProfileId: "stu-ssc-1",
          studentId: "26-SSC-001",
          studentName: "Nadia Rahman",
          semesterName: "Class 9",
          section: "A",
          instructorName: "Farhana Karim",
          courseCode: "ssc-101",
          courseTitle: "Bangla",
          credits: 0,
          attendance: 0,
          quiz: 0,
          midterm: 0,
          lab: 0,
          finalExam: 88,
          total: 88,
          gpa: 5.0,
          letterGrade: "A+",
          isSubmitted: true,
          examTermId: "term-ann",
          examTermName: "Annual Exam",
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

    const simBtn = Array.from(container.querySelectorAll("button")).find((btn) =>
      btn.textContent?.includes("Subject GPA Simulator")
    );
    expect(simBtn).toBeDefined();
    await act(async () => {
      simBtn!.click();
    });

    const dialog = container.querySelector('[role="dialog"]');
    expect(dialog).not.toBeNull();
    const modalText = dialog?.textContent || "";
    expect(modalText).toContain("Interactive GPA Scenario Simulator");
    expect(modalText).toContain("1 Subjects");
    expect(modalText).toContain("Compulsory");
    expect(modalText).not.toContain("Non-Credit");
    expect(modalText.match(/ssc-101/gi)?.length).toBe(1);

    // Now verify >8 gpa_5 subjects in deptSubjects keeps the 4th optional subject
    const tenSubjects: Subject[] = Array.from({ length: 9 }, (_, i) => ({
      id: `sub-c-${i + 1}`,
      department_id: "dept-ssc",
      semester_id: "sem-c9",
      code: `SSC-10${i + 1}`,
      title: `Compulsory ${i + 1}`,
      credit: 0,
      type: "Theory",
      credit_mode: "closed",
      is_optional_subject: false,
    }));
    tenSubjects.push({
      id: "sub-opt-10",
      department_id: "dept-ssc",
      semester_id: "sem-c9",
      code: "SSC-126",
      title: "Higher Math",
      credit: 0,
      type: "Theory",
      credit_mode: "closed",
      is_optional_subject: true,
    });
    mockGetSubjects.mockReturnValue(tenSubjects);
    await act(async () => {
      window.dispatchEvent(new Event("unicampus:departments-updated"));
      await Promise.resolve();
      await Promise.resolve();
    });

    const updatedModalText =
      container.querySelector('[role="dialog"]')?.textContent || "";
    expect(updatedModalText).toContain("10 Subjects");
    expect(updatedModalText).toContain("SSC-126");
    expect(updatedModalText).toContain("Optional (4th Subject)");
    expect(updatedModalText).toContain("Compulsory");

    // Non-gpa_5 0-credit audit course still renders "Non-Credit"
    const auditContainer = document.createElement("div");
    document.body.appendChild(auditContainer);
    const auditRoot: Root = createRoot(auditContainer);
    await act(async () => {
      auditRoot.render(
        React.createElement(GpaSimulatorModal, {
          isOpen: true,
          simCourses: [
            {
              code: "AUD-101",
              name: "University Orientation",
              credits: 0,
              grade: "A",
              isOptionalSubject: false,
            },
          ],
          simulationResults: {
            termCredits: 0,
            projectedSGPA: "0.00",
            simulatedCGPA: "3.50",
            cgpaDelta: "+0.00",
            isPositive: true,
          },
          gradingScale: "cgpa_4",
          onClose: () => {},
          onUpdateGrade: () => {},
          onReset: () => {},
        })
      );
    });
    expect(auditContainer.textContent).toContain("Non-Credit");

    await act(async () => {
      root.unmount();
      auditRoot.unmount();
    });
    container.remove();
    auditContainer.remove();
  });

  it("AcademicProgressPage trims whitespace semesterName, merges mixed examTermId/null rows for the same term, and pluralizes All Classes (Cumulative)", async () => {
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
    const sscStudent: Profile = {
      id: "stu-ssc-1",
      full_name: "Nadia Rahman",
      email: "nadia@unicampus.edu",
      role: "student",
      student_id: "26-SSC-001",
      department_id: "dept-ssc",
      department_name: "SSC Science",
      program_id: sscProgram.id,
      semester_id: "sem-c9",
      semester_name: "Class 9",
      section_name: "A",
      teacher_code: null,
      avatar_url: "",
      created_at: "2026-01-01T00:00:00Z",
      is_approved: true,
      account_status: "active",
    };

    mockUseAdminAuth.mockReturnValue({
      currentUser: sscStudent,
      isDemoMode: false,
    });
    mockGetDepartments.mockReturnValue([deptSsc]);
    mockGetPrograms.mockReturnValue(BUILT_IN_ACADEMIC_PROGRAMS);
    mockGetProgramByIdOrSlug.mockReturnValue(sscProgram);
    mockGetSubjects.mockReturnValue([
      {
        id: "sub-ssc-101",
        department_id: "dept-ssc",
        semester_id: "sem-c9",
        code: "SSC-101",
        title: "Bangla",
        credit: 0,
        type: "Theory",
        credit_mode: "closed",
      },
      {
        id: "sub-ssc-107",
        department_id: "dept-ssc",
        semester_id: "sem-c9",
        code: "SSC-107",
        title: "English",
        credit: 0,
        type: "Theory",
        credit_mode: "closed",
      },
    ]);
    mockGetSemesters.mockReturnValue([
      { id: "sem-c9", department_id: "dept-ssc", name: "Class 9", order_index: 1 },
    ]);
    const examTerms: ExamTerm[] = [
      {
        id: "term-ann",
        program_id: sscProgram.id,
        program_slug: sscProgram.slug,
        academic_year: "2026",
        name: "Annual Exam",
        exam_type: "annual",
        weight_percent: 100,
        is_published: true,
        is_locked: true,
      },
    ];
    mockGetExamTerms.mockReturnValue(examTerms);

    const mixedRows: SyncStudentGradeRow[] = [
      {
        studentProfileId: "stu-ssc-1",
        studentId: "26-SSC-001",
        studentName: "Nadia Rahman",
        semesterName: "   ",
        section: "A",
        instructorName: "Farhana Karim",
        courseCode: "SSC-101",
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
        examTermId: null,
        examTermName: "Annual Exam",
      },
      {
        studentProfileId: "stu-ssc-1",
        studentId: "26-SSC-001",
        studentName: "Nadia Rahman",
        semesterName: "Class 9",
        section: "A",
        instructorName: "Farhana Karim",
        courseCode: "SSC-107",
        courseTitle: "English",
        credits: 0,
        attendance: 0,
        quiz: 0,
        midterm: 0,
        lab: 0,
        finalExam: 75,
        total: 75,
        gpa: 4.0,
        letterGrade: "A",
        isSubmitted: true,
        examTermId: "term-ann",
        examTermName: "Annual Exam",
      },
    ];
    window.localStorage.setItem(
      "unicampus:all-student-grades",
      JSON.stringify(mixedRows)
    );

    // Progress helper parity check with fallbackSemesterName & examTerms
    const helperEval = evaluateStudentGradesByScale(
      mixedRows,
      [],
      "gpa_5",
      { fallbackSemesterName: "Class 9", examTerms }
    );
    expect(helperEval.termCount).toBe(1);
    expect(helperEval.finalGpa).toBe(4.5);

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

    const text = container.textContent || "";
    expect(text).toContain("Class 9 · Annual Exam");
    expect(text).not.toContain("    · Annual Exam");
    expect(text).not.toContain("Class 6 · Annual Exam");

    // Mixed examTermId=null + examTermId="term-ann" rows must merge into 1 tab
    const annualTabs = Array.from(container.querySelectorAll("button")).filter(
      (btn) => btn.textContent?.includes("Class 9 · Annual Exam")
    );
    expect(annualTabs.length).toBe(1);

    // Open TranscriptPreviewModal and verify "All Classes (Cumulative)" (never "All Classs")
    const transcriptBtn = Array.from(container.querySelectorAll("button")).find(
      (btn) => btn.textContent?.includes("Download Progress Report (PDF)")
    );
    expect(transcriptBtn).toBeDefined();
    await act(async () => {
      transcriptBtn!.click();
    });
    const modalText = container.textContent || "";
    expect(modalText).toContain("All Classes (Cumulative)");
    expect(modalText).not.toContain("All Classs (Cumulative)");

    // Also verify TranscriptPreviewModal fallback pluralization when termLabelPlural is omitted
    const standaloneContainer = document.createElement("div");
    document.body.appendChild(standaloneContainer);
    const standaloneRoot: Root = createRoot(standaloneContainer);
    await act(async () => {
      standaloneRoot.render(
        React.createElement(TranscriptPreviewModal, {
          isOpen: true,
          transcriptSemester: "all",
          transcriptCourses: [],
          studentName: "Nadia Rahman",
          studentId: "26-SSC-001",
          gradingScale: "gpa_5",
          termLabel: "Class",
          onClose: () => {},
          onSelectSemester: () => {},
          onPrint: () => {},
        })
      );
    });
    expect(standaloneContainer.textContent).toContain("All Classes (Cumulative)");
    expect(standaloneContainer.textContent).not.toContain("All Classs (Cumulative)");

    await act(async () => {
      root.unmount();
      standaloneRoot.unmount();
    });
    container.remove();
    standaloneContainer.remove();
  });

  it("DashboardPage passes fallbackSemesterName & examTerms so mixed Class 9 gpa_5 terms match AcademicProgressPage (0.00 on compulsory fail)", async () => {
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
    const sscStudent: Profile = {
      id: "stu-ssc-dash",
      full_name: "Nadia Rahman",
      email: "nadia@unicampus.edu",
      role: "student",
      student_id: "26-SSC-002",
      department_id: "dept-ssc",
      department_name: "SSC Science",
      program_id: sscProgram.id,
      semester_id: "sem-c9",
      semester_name: "Class 9",
      section_name: "A",
      teacher_code: null,
      avatar_url: "",
      created_at: "2026-01-01T00:00:00Z",
      is_approved: true,
      account_status: "active",
    };

    mockIsLive.mockReturnValue(true);
    mockUseAdminAuth.mockReturnValue({
      currentUser: sscStudent,
      isDemoMode: false,
    });
    mockGetDepartments.mockReturnValue([deptSsc]);
    mockGetPrograms.mockReturnValue(BUILT_IN_ACADEMIC_PROGRAMS);
    mockGetProgramByIdOrSlug.mockReturnValue(sscProgram);
    mockGetSemesters.mockReturnValue([
      { id: "sem-c9", department_id: "dept-ssc", name: "Class 9", order_index: 1 },
    ]);
    mockGetSubjects.mockReturnValue([
      {
        id: "sub-ssc-101",
        department_id: "dept-ssc",
        semester_id: "sem-c9",
        code: "SSC-101",
        title: "Bangla",
        credit: 0,
        type: "Theory",
        credit_mode: "closed",
        is_optional_subject: false,
      },
      {
        id: "sub-ssc-102",
        department_id: "dept-ssc",
        semester_id: "sem-c9",
        code: "SSC-102",
        title: "English",
        credit: 0,
        type: "Theory",
        credit_mode: "closed",
        is_optional_subject: false,
      },
    ]);
    mockGetExamTerms.mockReturnValue([
      {
        id: "term-ann",
        program_id: sscProgram.id,
        program_slug: sscProgram.slug,
        academic_year: "2026",
        name: "Annual Exam",
        exam_type: "annual",
        weight_percent: 100,
        is_published: true,
        is_locked: true,
      },
    ]);
    mockFetchStudentGrades.mockResolvedValue([
      {
        studentProfileId: "stu-ssc-dash",
        studentId: "26-SSC-002",
        studentName: "Nadia Rahman",
        semesterName: "",
        section: "A",
        instructorName: "Farhana Karim",
        courseCode: "SSC-101",
        courseTitle: "Bangla",
        credits: 0,
        attendance: 0,
        quiz: 0,
        midterm: 0,
        lab: 0,
        finalExam: 88,
        total: 88,
        gpa: 5.0,
        letterGrade: "A+",
        isSubmitted: true,
        examTermId: null,
        examTermName: "Annual Exam",
      },
      {
        studentProfileId: "stu-ssc-dash",
        studentId: "26-SSC-002",
        studentName: "Nadia Rahman",
        semesterName: "Class 9",
        section: "A",
        instructorName: "Farhana Karim",
        courseCode: "SSC-102",
        courseTitle: "English",
        credits: 0,
        attendance: 0,
        quiz: 0,
        midterm: 0,
        lab: 0,
        finalExam: 25,
        total: 25,
        gpa: 0.0,
        letterGrade: "F",
        isSubmitted: true,
        cqPassed: false,
        examTermId: "term-ann",
        examTermName: null,
      },
    ]);

    const container = document.createElement("div");
    document.body.appendChild(container);
    const root: Root = createRoot(container);

    await act(async () => {
      root.render(React.createElement(DashboardPage));
    });
    await act(async () => {
      await Promise.resolve();
      await Promise.resolve();
      await Promise.resolve();
    });

    const text = container.textContent || "";
    expect(text).toContain("0.00");
    expect(text).not.toContain("2.50");

    await act(async () => {
      root.unmount();
    });
    container.remove();
  });

  it("DashboardPage & AdvisingPage fall back to localStorage unicampus:all-student-grades when !isDemoMode && !isLive()", async () => {
    const ugProgram = BUILT_IN_ACADEMIC_PROGRAMS.find(
      (p) => p.slug === "undergraduate"
    )!;
    const deptCse: Department = {
      id: "dept-cse",
      name: "Computer Science & Engineering",
      code: "CSE",
      head_teacher_id: null,
      program_id: ugProgram.id,
      credit_mode: "open",
      min_credits: 9,
      max_credits: 18,
    };
    const cseStudent: Profile = {
      id: "stu-cse-offline",
      full_name: "Tariq Hasan",
      email: "tariq@unicampus.edu",
      role: "student",
      student_id: "26-CSE-099",
      department_id: "dept-cse",
      department_name: "Computer Science & Engineering",
      program_id: ugProgram.id,
      semester_id: "sem-2",
      semester_name: "2nd Semester",
      section_name: "A",
      teacher_code: null,
      avatar_url: "",
      created_at: "2026-01-01T00:00:00Z",
      is_approved: true,
      account_status: "active",
    };

    mockIsLive.mockReturnValue(false);
    mockUseAdminAuth.mockReturnValue({
      currentUser: cseStudent,
      isDemoMode: false,
    });
    mockGetDepartments.mockReturnValue([deptCse]);
    mockGetPrograms.mockReturnValue(BUILT_IN_ACADEMIC_PROGRAMS);
    mockGetProgramByIdOrSlug.mockReturnValue(ugProgram);
    mockGetSemesters.mockReturnValue([
      { id: "sem-2", department_id: "dept-cse", name: "2nd Semester", order_index: 2 },
    ]);
    mockGetSubjects.mockReturnValue([
      {
        id: "sub-cse-101",
        department_id: "dept-cse",
        semester_id: "sem-2",
        code: "CSE-101",
        title: "Structured Programming",
        credit: 3,
        type: "Theory",
        credit_mode: "open",
      },
      {
        id: "sub-cse-201",
        department_id: "dept-cse",
        semester_id: "sem-2",
        code: "CSE-201",
        title: "Data Structures",
        credit: 3,
        type: "Theory",
        credit_mode: "open",
        prereq: "CSE-101",
      },
    ]);
    mockGetRoutines.mockReturnValue([
      {
        id: "rtn-cse-201",
        department_id: "dept-cse",
        department_name: "Computer Science & Engineering",
        semester_name: "2nd Semester",
        subject_code: "CSE-201",
        subject_title: "Data Structures",
        section: "Section A",
        room: "AB-301",
        day_of_week: 0,
        start_time: "10:00 AM",
        end_time: "11:30 AM",
        teacher_name: "Dr. Karim",
      },
    ]);
    mockGetExamTerms.mockReturnValue([
      {
        id: "term-spring",
        program_id: ugProgram.id,
        program_slug: ugProgram.slug,
        academic_year: "2026",
        name: "Spring 2026",
        exam_type: "semester_final",
        weight_percent: 100,
        is_published: true,
        is_locked: true,
      },
    ]);

    window.localStorage.setItem(
      "unicampus:all-student-grades",
      JSON.stringify([
        {
          studentProfileId: "stu-cse-offline",
          studentId: "26-CSE-099",
          studentName: "Tariq Hasan",
          semesterName: "1st Semester",
          section: "A",
          instructorName: "Dr. Karim",
          courseCode: "CSE-101",
          courseTitle: "Structured Programming",
          credits: 3,
          attendance: 10,
          quiz: 14,
          midterm: 23,
          lab: 14,
          finalExam: 32,
          total: 93,
          gpa: 4.0,
          letterGrade: "A+",
          isSubmitted: true,
          examTermId: "term-spring",
          examTermName: "Spring 2026",
        },
      ])
    );

    const dashContainer = document.createElement("div");
    document.body.appendChild(dashContainer);
    const dashRoot: Root = createRoot(dashContainer);
    await act(async () => {
      dashRoot.render(React.createElement(DashboardPage));
    });
    await act(async () => {
      await Promise.resolve();
      await Promise.resolve();
    });
    expect(dashContainer.textContent || "").toContain("4.00");

    const advContainer = document.createElement("div");
    document.body.appendChild(advContainer);
    const advRoot: Root = createRoot(advContainer);
    await act(async () => {
      advRoot.render(React.createElement(AdvisingPage));
    });
    await act(async () => {
      await Promise.resolve();
      await Promise.resolve();
    });
    const advText = advContainer.textContent || "";
    expect(advText).toContain("4.00");
    expect(advText).not.toContain("Prerequisite missing: CSE-101");
    const addBtns = Array.from(advContainer.querySelectorAll("button")).filter((b) =>
      b.textContent?.includes("Add to Plan")
    );
    expect(addBtns.length).toBeGreaterThan(0);
    expect((addBtns[0] as HTMLButtonElement).disabled).toBe(false);

    await act(async () => {
      dashRoot.unmount();
      advRoot.unmount();
    });
    dashContainer.remove();
    advContainer.remove();
  });

  it("RoutinePage daily view tabs respect system weeklyHolidays and update dynamically", async () => {
    window.localStorage.setItem(
      ADMIN_SETTINGS_STORAGE_KEY,
      JSON.stringify({
        weeklyHolidays: ["Fri", "Sat"],
        maintenanceMode: false,
      })
    );

    const container = document.createElement("div");
    document.body.appendChild(container);
    const root: Root = createRoot(container);

    await act(async () => {
      root.render(React.createElement(RoutinePage));
    });
    await act(async () => {
      await Promise.resolve();
      await Promise.resolve();
    });

    const getDayLabels = () =>
      Array.from(container.querySelectorAll("button"))
        .map((b) => b.textContent || "")
        .filter((txt) =>
          ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"].some(
            (d) => txt.includes(d)
          )
        );

    const initialTabs = getDayLabels().join(" ");
    expect(initialTabs).toContain("Sunday");
    expect(initialTabs).toContain("Thursday");
    expect(initialTabs).not.toContain("Friday");
    expect(initialTabs).not.toContain("Saturday");

    window.localStorage.setItem(
      ADMIN_SETTINGS_STORAGE_KEY,
      JSON.stringify({
        weeklyHolidays: ["Fri"],
        maintenanceMode: false,
      })
    );
    await act(async () => {
      window.dispatchEvent(new Event(ADMIN_SETTINGS_UPDATED_EVENT));
      await Promise.resolve();
    });

    const updatedTabs = getDayLabels().join(" ");
    expect(updatedTabs).toContain("Saturday");
    expect(updatedTabs).not.toContain("Friday");

    await act(async () => {
      root.unmount();
    });
    container.remove();
  });

  it("AcademicProgressPage deduplicates after publication filtering and prefers canonical ExamTerm casing", async () => {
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
    const sscStudent: Profile = {
      id: "stu-ssc-prog",
      full_name: "Nadia Rahman",
      email: "nadia@unicampus.edu",
      role: "student",
      student_id: "26-SSC-005",
      department_id: "dept-ssc",
      department_name: "SSC Science",
      program_id: sscProgram.id,
      semester_id: "sem-c9",
      semester_name: "Class 9",
      section_name: "A",
      teacher_code: null,
      avatar_url: "",
      created_at: "2026-01-01T00:00:00Z",
      is_approved: true,
      account_status: "active",
    };

    mockUseAdminAuth.mockReturnValue({
      currentUser: sscStudent,
      isDemoMode: false,
    });
    mockGetDepartments.mockReturnValue([deptSsc]);
    mockGetPrograms.mockReturnValue(BUILT_IN_ACADEMIC_PROGRAMS);
    mockGetProgramByIdOrSlug.mockReturnValue(sscProgram);
    mockGetSemesters.mockReturnValue([
      { id: "sem-c9", department_id: "dept-ssc", name: "Class 9", order_index: 1 },
    ]);
    mockGetSubjects.mockReturnValue([
      {
        id: "sub-ssc-101",
        department_id: "dept-ssc",
        semester_id: "sem-c9",
        code: "SSC-101",
        title: "Bangla",
        credit: 0,
        type: "Theory",
        credit_mode: "closed",
      },
    ]);
    mockGetExamTerms.mockReturnValue([
      {
        id: "t-pub",
        program_id: sscProgram.id,
        program_slug: sscProgram.slug,
        academic_year: "2026",
        name: "Annual Exam",
        exam_type: "annual",
        weight_percent: 100,
        is_published: true,
        is_locked: true,
      },
      {
        id: "t-unpub",
        program_id: sscProgram.id,
        program_slug: sscProgram.slug,
        academic_year: "2026",
        name: "Annual Exam",
        exam_type: "annual",
        weight_percent: 100,
        is_published: false,
        is_locked: false,
      },
    ]);

    window.localStorage.setItem(
      "unicampus:all-student-grades",
      JSON.stringify([
        {
          studentProfileId: "stu-ssc-prog",
          studentId: "26-SSC-005",
          studentName: "Nadia Rahman",
          semesterName: "Class 9",
          section: "A",
          instructorName: "Farhana Karim",
          courseCode: "SSC-101",
          courseTitle: "Bangla",
          credits: 0,
          attendance: 0,
          quiz: 0,
          midterm: 0,
          lab: 0,
          finalExam: 86,
          total: 86,
          gpa: 5.0,
          letterGrade: "A+",
          isSubmitted: true,
          examTermId: "t-pub",
          examTermName: "  annual exam ",
        },
        {
          studentProfileId: "stu-ssc-prog",
          studentId: "26-SSC-005",
          studentName: "Nadia Rahman",
          semesterName: "Class 9",
          section: "A",
          instructorName: "Farhana Karim",
          courseCode: "SSC-101",
          courseTitle: "Bangla",
          credits: 0,
          attendance: 0,
          quiz: 0,
          midterm: 0,
          lab: 0,
          finalExam: 40,
          total: 40,
          gpa: 2.0,
          letterGrade: "C",
          isSubmitted: true,
          examTermId: "t-unpub",
          examTermName: "Annual Exam",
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

    const text = container.textContent || "";
    expect(text).toContain("5.00");
    expect(text).toContain("Class 9 · Annual Exam");
    expect(text).not.toContain("Class 9 · annual exam");

    await act(async () => {
      root.unmount();
    });
    container.remove();
  });
});
