import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

const {
  mockIsLive,
  mockResolveOrEnsureSemesterUuid,
  mockInvalidate,
  mockGetSupabaseClient,
  mockGetDepartments,
  mockGetSemesters,
  mockGetDepartmentTermLabels,
  mockUpdateProfile,
  mockLogAction,
  mockHydrateAdmin,
  mockNotifySystem,
} = vi.hoisted(() => ({
  mockIsLive: vi.fn(() => false),
  mockResolveOrEnsureSemesterUuid: vi.fn(async () => "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa"),
  mockInvalidate: vi.fn(),
  mockGetSupabaseClient: vi.fn(),
  mockGetDepartments: vi.fn(() => [] as Array<{ id: string; code: string; name: string }>),
  mockGetSemesters: vi.fn(() => [] as Array<{ id: string; name: string }>),
  mockGetDepartmentTermLabels: vi.fn(() => ["1st Semester", "2nd Semester"]),
  mockUpdateProfile: vi.fn(),
  mockLogAction: vi.fn(),
  mockHydrateAdmin: vi.fn(async () => {}),
  mockNotifySystem: vi.fn(),
}));

vi.mock("@/lib/supabase/client", () => ({
  getSupabaseClient: mockGetSupabaseClient,
  isSupabaseConfigured: () => true,
}));

vi.mock("@/lib/supabase/syncBridge", async (importOriginal) => {
  const actual = await importOriginal<typeof import("@/lib/supabase/syncBridge")>();
  return {
    ...actual,
    supabaseSyncBridge: {
      ...actual.supabaseSyncBridge,
      isLive: mockIsLive,
      resolveOrEnsureSemesterUuid: mockResolveOrEnsureSemesterUuid,
      invalidate: mockInvalidate,
    },
  };
});

vi.mock("@/lib/services/adminService", () => ({
  adminService: {
    getDepartments: mockGetDepartments,
    getSemesters: mockGetSemesters,
    getDepartmentTermLabels: mockGetDepartmentTermLabels,
    updateProfile: mockUpdateProfile,
    logAction: mockLogAction,
    hydrateFromSupabase: mockHydrateAdmin,
  },
}));

vi.mock("@/lib/systemNotifications", () => ({
  notifySystem: mockNotifySystem,
}));

import { resolveEffectiveGradingScale } from "@/lib/academicPrograms";
import { renderAcademicIdFromPattern } from "@/lib/academicIdFormats";
import {
  buildPromotionPlan,
  buildStudentTabulationSubjects,
  calculateUgcCreditWeightedGpa,
  evaluateTabulationStudent,
  filterGradesForPromotionTerm,
  filterPromotionCohortProfiles,
} from "@/lib/tabulationUtils";
import { bdEducationService } from "@/lib/services/bdEducationService";
import type { Profile } from "@/types/admin";

function installBrowserStubs() {
  const store = new Map<string, string>();
  const localStorageStub = {
    getItem: (k: string) => store.get(k) ?? null,
    setItem: (k: string, v: string) => {
      store.set(k, v);
    },
    removeItem: (k: string) => {
      store.delete(k);
    },
    clear: () => {
      store.clear();
    },
  };
  const windowStub = {
    localStorage: localStorageStub,
    dispatchEvent: vi.fn(),
  };
  vi.stubGlobal("localStorage", localStorageStub);
  vi.stubGlobal("window", windowStub);
  vi.stubGlobal("Event", class {
    type: string;
    constructor(type: string) {
      this.type = type;
    }
  });
  return store;
}

describe("F12 Results Tabulation (cgpa_4 vs gpa_5)", () => {
  it("defaults resolveEffectiveGradingScale(null/undefined) to cgpa_4", () => {
    expect(resolveEffectiveGradingScale(null)).toBe("cgpa_4");
    expect(resolveEffectiveGradingScale(undefined)).toBe("cgpa_4");
  });

  it("computes credit-weighted CGPA and ignores 4th-subject bonus when gradingScale is cgpa_4", () => {
    const summary = evaluateTabulationStudent(
      [
        {
          courseCode: "CSE-1101",
          courseTitle: "Structured Programming",
          totalMarks: 84,
          gpa: 4.0,
          credits: 3,
          letterGrade: "A+",
          isOptionalSubject: false,
          passedComponents: true,
        },
        {
          courseCode: "CSE-1102",
          courseTitle: "Programming Lab",
          totalMarks: 42,
          gpa: 2.0,
          credits: 1,
          letterGrade: "D",
          isOptionalSubject: true,
          passedComponents: true,
        },
      ],
      "cgpa_4"
    );

    // (4.0 * 3 + 2.0 * 1) / (3 + 1) = 14 / 4 = 3.50 => A- in UGC 4.00
    expect(summary.finalGpa).toBe(3.5);
    expect(summary.letterGrade).toBe("A-");
    expect(summary.isPass).toBe(true);
    expect(summary.optionalBonusPoints).toBe(0);
    expect(summary.totalCredits).toBe(4);
  });

  it("marks cgpa_4 student as failed when any course has 0.00 / F", () => {
    const summary = evaluateTabulationStudent(
      [
        {
          courseCode: "CSE-1101",
          courseTitle: "Structured Programming",
          totalMarks: 85,
          gpa: 4.0,
          credits: 3,
          letterGrade: "A+",
          passedComponents: true,
        },
        {
          courseCode: "MAT-1101",
          courseTitle: "Calculus",
          totalMarks: 32,
          gpa: 0.0,
          credits: 3,
          letterGrade: "F",
          passedComponents: false,
        },
      ],
      "cgpa_4"
    );

    expect(summary.isPass).toBe(false);
    expect(summary.letterGrade).toBe("F");
    expect(summary.failedCompulsoryCount).toBe(1);
  });

  it("uses BD Board combined GPA 5.00 with 4th-subject bonus when gradingScale is gpa_5", () => {
    const summary = evaluateTabulationStudent(
      [
        {
          courseCode: "BAN-101",
          courseTitle: "Bangla",
          totalMarks: 82,
          gpa: 5.0,
          letterGrade: "A+",
          isOptionalSubject: false,
          passedComponents: true,
        },
        {
          courseCode: "ENG-101",
          courseTitle: "English",
          totalMarks: 72,
          gpa: 4.0,
          letterGrade: "A",
          isOptionalSubject: false,
          passedComponents: true,
        },
        {
          courseCode: "BIO-101",
          courseTitle: "Biology",
          totalMarks: 80,
          gpa: 5.0,
          letterGrade: "A+",
          isOptionalSubject: true,
          passedComponents: true,
        },
      ],
      "gpa_5"
    );

    // Compulsory: (5.0 + 4.0) / 2 = 4.50; 4th sub bonus: 5.0 - 2.0 = 3.00 => (9.0 + 3.0)/2 = 6.0 -> capped at 5.00 A+
    expect(summary.gpaWithoutOptional).toBe(4.5);
    expect(summary.optionalBonusPoints).toBe(3.0);
    expect(summary.finalGpa).toBe(5.0);
    expect(summary.letterGrade).toBe("A+");
    expect(summary.isPass).toBe(true);
  });
});

describe("F15 Promotion cohort filtering & merit roll parity", () => {
  const makeProfile = (overrides: Partial<Profile>): Profile => ({
    id: "p-1",
    full_name: "Student",
    email: "s@unicampus.edu",
    role: "student",
    department_id: "dept-1",
    semester_id: null,
    semester_name: "Class 9",
    teacher_code: null,
    student_id: "STU-1",
    avatar_url: "",
    is_approved: true,
    account_status: "active",
    created_at: "2027-01-01T00:00:00Z",
    ...overrides,
  });

  it("isolates unassigned students (null/empty semester_name) away from cohorts", () => {
    const { cohort, unassigned } = filterPromotionCohortProfiles(
      [
        makeProfile({ id: "p-match", semester_name: "class 9" }),
        makeProfile({ id: "p-other", semester_name: "Class 10" }),
        makeProfile({ id: "p-null", semester_name: null }),
        makeProfile({ id: "p-empty", semester_name: "  " }),
        makeProfile({ id: "p-grad", semester_name: "Graduated" }),
        makeProfile({ id: "p-susp", semester_name: "Class 9", account_status: "suspended" }),
        makeProfile({ id: "p-hist-grad", semester_name: "Class 9" }),
      ],
      {
        activeDeptId: "dept-1",
        activeFromTerm: "Class 9",
        graduatedProfileIds: new Set(["p-hist-grad"]),
      }
    );

    expect(cohort.map((p) => p.id)).toEqual(["p-match"]);
    expect(unassigned.map((p) => p.id)).toEqual(["p-null", "p-empty"]);
  });

  it("assigns identical merit rolls (1, null, 2) in previewRows and entries when middle student is retained", () => {
    const candidates = [
      {
        profileId: "p-1",
        studentId: "S-1",
        studentName: "Alice",
        currentRoll: 5,
        meritPosition: 1,
        finalGpa: 5.0,
        totalMarks: 900,
      },
      {
        profileId: "p-2",
        studentId: "S-2",
        studentName: "Bob",
        currentRoll: 2,
        meritPosition: 2,
        finalGpa: 4.5,
        totalMarks: 820,
      },
      {
        profileId: "p-3",
        studentId: "S-3",
        studentName: "Charlie",
        currentRoll: 8,
        meritPosition: 3,
        finalGpa: 4.2,
        totalMarks: 790,
      },
    ];

    const plan = buildPromotionPlan(candidates, {
      isSelected: (c) => c.profileId !== "p-2",
      departmentId: "dept-1",
      fromTerm: "Class 9",
      toTerm: "Class 10",
      autoMeritRoll: true,
    });

    expect(plan.previewRows.map((r) => r.newRoll)).toEqual([1, null, 2]);
    expect(plan.entries.map((e) => e.toRoll)).toEqual([1, null, 2]);
    expect(plan.entries.map((e) => e.status)).toEqual(["promoted", "retained", "promoted"]);
  });

  it("assigns newRoll/toRoll = null and status = graduated when toTerm is Graduated", () => {
    const plan = buildPromotionPlan(
      [
        {
          profileId: "p-1",
          studentId: "S-1",
          studentName: "Alice",
          currentRoll: 1,
          meritPosition: 1,
          finalGpa: 3.9,
          totalMarks: 780,
        },
      ],
      {
        isSelected: () => true,
        departmentId: "dept-1",
        fromTerm: "8th Semester",
        toTerm: "Graduated",
        autoMeritRoll: true,
      }
    );

    expect(plan.previewRows[0].newRoll).toBeNull();
    expect(plan.entries[0].toRoll).toBeNull();
    expect(plan.entries[0].status).toBe("graduated");
  });
});

describe("F22 bdEducationService Live Mode integrity", () => {
  let store: Map<string, string>;

  beforeEach(() => {
    store = installBrowserStubs();
    vi.clearAllMocks();
    mockIsLive.mockReturnValue(true);
  });

  afterEach(() => {
    vi.unstubAllGlobals();
  });

  it("executes exactly one atomic profiles.update per promoted student and zero adminService.updateProfile calls in Live Mode", async () => {
    const profileUpdatePayloads: Array<{ id: string; payload: Record<string, unknown> }> = [];
    const historyInserts: unknown[] = [];

    mockGetSupabaseClient.mockReturnValue({
      from(table: string) {
        if (table === "profiles") {
          return {
            update(payload: Record<string, unknown>) {
              return {
                eq: vi.fn(async (_col: string, id: string) => {
                  profileUpdatePayloads.push({ id, payload });
                  return { error: null };
                }),
              };
            },
          };
        }
        if (table === "promotion_history") {
          return {
            insert: vi.fn(async (rows: unknown[]) => {
              historyInserts.push(...rows);
              return { error: null };
            }),
          };
        }
        return {};
      },
    });

    const deptUuid = "dddddddd-dddd-4ddd-8ddd-dddddddddddd";
    const stud1 = "11111111-1111-4111-8111-111111111111";
    const stud2 = "22222222-2222-4222-8222-222222222222";

    await bdEducationService.executeBatchPromotion({
      academicYear: "2027",
      actorName: "Principal",
      entries: [
        {
          studentProfileId: stud1,
          studentId: "26-CSE-0001",
          studentName: "Alice",
          departmentId: deptUuid,
          fromTerm: "1st Semester",
          toTerm: "2nd Semester",
          fromRoll: 4,
          toRoll: 1,
          meritPosition: 1,
          gpa: 3.9,
          totalMarks: 780,
          status: "promoted",
        },
        {
          studentProfileId: stud2,
          studentId: "26-CSE-0002",
          studentName: "Bob",
          departmentId: deptUuid,
          fromTerm: "8th Semester",
          toTerm: "Graduated",
          fromRoll: 2,
          toRoll: null,
          meritPosition: 2,
          gpa: 3.7,
          totalMarks: 720,
          status: "graduated",
        },
      ],
    });

    expect(mockUpdateProfile).not.toHaveBeenCalled();
    expect(profileUpdatePayloads).toHaveLength(2);
    expect(profileUpdatePayloads[0]).toEqual({
      id: stud1,
      payload: {
        class_roll: 1,
        academic_year: "2027",
        semester_id: "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa",
      },
    });
    expect(profileUpdatePayloads[1]).toEqual({
      id: stud2,
      payload: {
        semester_id: null,
        class_roll: null,
        academic_year: "Graduated · 2027",
      },
    });
    expect(historyInserts).toHaveLength(2);
  });

  it("omits failed student from promotion_history and throws explicit error when profiles.update fails", async () => {
    const historyInserts: unknown[] = [];
    const stud1 = "11111111-1111-4111-8111-111111111111";
    const deptUuid = "dddddddd-dddd-4ddd-8ddd-dddddddddddd";

    mockGetSupabaseClient.mockReturnValue({
      from(table: string) {
        if (table === "profiles") {
          return {
            update() {
              return {
                eq: vi.fn(async () => ({ error: { message: "RLS denied" } })),
              };
            },
          };
        }
        if (table === "promotion_history") {
          return {
            insert: vi.fn(async (rows: unknown[]) => {
              historyInserts.push(...rows);
              return { error: null };
            }),
          };
        }
        return {};
      },
    });

    await expect(
      bdEducationService.executeBatchPromotion({
        academicYear: "2027",
        actorName: "Principal",
        entries: [
          {
            studentProfileId: stud1,
            studentId: "26-CSE-0001",
            studentName: "Alice",
            departmentId: deptUuid,
            fromTerm: "1st Semester",
            toTerm: "2nd Semester",
            fromRoll: 4,
            toRoll: 1,
            meritPosition: 1,
            gpa: 3.9,
            totalMarks: 780,
            status: "promoted",
          },
        ],
      })
    ).rejects.toThrow(/RLS denied/);

    expect(historyInserts).toHaveLength(0);
  });

  it("upsertSection resolves non-UUID dept code to department UUID before upserting academic_sections", async () => {
    const resolvedUuid = "eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee";
    mockGetDepartments.mockReturnValue([
      { id: resolvedUuid, code: "CSE", name: "Computer Science & Engineering" },
    ]);

    const upsertedPayloads: Record<string, unknown>[] = [];
    mockGetSupabaseClient.mockReturnValue({
      from(table: string) {
        if (table === "academic_sections") {
          return {
            upsert: vi.fn(async (payload: Record<string, unknown>) => {
              upsertedPayloads.push(payload);
              return { error: null };
            }),
          };
        }
        return {};
      },
    });

    const sec = bdEducationService.upsertSection({
      department_id: "dept-cse",
      term_name: "1st Semester",
      shift_name: "Morning",
      section_name: "Section A",
      version_medium: "English Version",
      class_teacher_id: null,
      room_number: "",
      capacity: 40,
    });

    await Promise.resolve();
    await Promise.resolve();

    expect(sec.department_id).toBe(resolvedUuid);
    expect(sec.room_number).toBe("TBA");
    expect(upsertedPayloads).toHaveLength(1);
    expect(upsertedPayloads[0].department_id).toBe(resolvedUuid);
    expect(mockNotifySystem).not.toHaveBeenCalled();
  });

  it("upsertSection surfaces explicit error notification when department UUID cannot be resolved in Live Mode", async () => {
    mockGetDepartments.mockReturnValue([]);
    mockGetSupabaseClient.mockReturnValue({
      from(table: string) {
        if (table === "departments") {
          return {
            select: () => ({
              ilike: () => ({
                maybeSingle: vi.fn(async () => ({ data: null, error: null })),
              }),
            }),
          };
        }
        return {};
      },
    });

    bdEducationService.upsertSection({
      department_id: "unknown-dept",
      term_name: "1st Semester",
      shift_name: "Day",
      section_name: "Section B",
      version_medium: "Bangla Version",
      class_teacher_id: null,
      room_number: "",
      capacity: 40,
    });

    await Promise.resolve();
    await Promise.resolve();
    await Promise.resolve();

    expect(mockNotifySystem).toHaveBeenCalledWith(
      expect.objectContaining({
        tone: "danger",
        title: "Section Sync Failed",
      })
    );
  });

  it("hydrateFromSupabase clears stale cached exam_terms when Supabase returns []", async () => {
    store.set(
      "unicampus_bd_exam_terms_v1",
      JSON.stringify([{ id: "stale-1", name: "Stale 2025 Term" }])
    );

    mockGetSupabaseClient.mockReturnValue({
      from() {
        return {
          select: () => ({
            order: () => ({
              limit: vi.fn(async () => ({ data: [], error: null })),
              then: (resolve: (val: unknown) => void) =>
                resolve({ data: [], error: null }),
            }),
          }),
        };
      },
    });

    await bdEducationService.hydrateFromSupabase(true);

    expect(bdEducationService.getExamTerms()).toEqual([]);
  });

  it("preserves 0-credit subjects in cgpa_4 and gpa_5 tabulation instead of replacing with 3.0", () => {
    const ugcSummary = calculateUgcCreditWeightedGpa([
      {
        courseCode: "AUD-001",
        courseTitle: "Audit Seminar",
        totalMarks: 85,
        gpa: 4.0,
        letterGrade: "A+",
        credits: 0,
      },
      {
        courseCode: "CSE-101",
        courseTitle: "Programming",
        totalMarks: 60,
        gpa: 3.0,
        letterGrade: "B",
        credits: 3,
      },
    ]);
    expect(ugcSummary.totalCredits).toBe(3);
    expect(ugcSummary.finalGpa).toBe(3.0);

    const zeroOnly = evaluateTabulationStudent(
      [
        {
          courseCode: "PRI-101",
          courseTitle: "Bangla",
          totalMarks: 82,
          gpa: 5.0,
          letterGrade: "A+",
          credits: 0,
        },
        {
          courseCode: "PRI-102",
          courseTitle: "English",
          totalMarks: 75,
          gpa: 4.0,
          letterGrade: "A",
          credits: 0,
        },
      ],
      "gpa_5"
    );
    expect(zeroOnly.totalCredits).toBe(0);
    expect(zeroOnly.finalGpa).toBe(4.5);
    expect(zeroOnly.failedCompulsoryCount).toBe(0);
    expect(zeroOnly.isPass).toBe(true);
  });

  it("filterGradesForPromotionTerm isolates term, department, submitted, and published rows", () => {
    const exam = { id: "exam-final-26", name: "Annual Exam 2026", is_published: true };
    const unpublishedExam = { id: "exam-mid-26", name: "Mid Term 2026", is_published: false };

    const rows = [
      {
        studentId: "s1",
        semesterName: "Class 5",
        departmentId: "dept-pri",
        examTermId: "exam-final-26",
        examTermName: "Annual Exam 2026",
        isSubmitted: true,
        total: 80,
      },
      {
        studentId: "s1",
        semesterName: "Class 5",
        departmentId: "dept-pri",
        examTermId: "exam-final-26",
        examTermName: "Annual Exam 2026",
        isSubmitted: false, // Draft must be excluded
        total: 20,
      },
      {
        studentId: "s1",
        semesterName: "Class 5",
        departmentId: "dept-other",
        examTermId: "exam-final-26",
        examTermName: "Annual Exam 2026",
        isSubmitted: true,
        total: 90,
      },
      {
        studentId: "s1",
        semesterName: "Class 4",
        departmentId: "dept-pri",
        examTermId: "exam-final-26",
        examTermName: "Annual Exam 2026",
        isSubmitted: true,
        total: 70,
      },
      {
        studentId: "s1",
        semesterName: "Class 5",
        departmentId: "dept-pri",
        isSubmitted: true, // Untagged row must be excluded when activeExam is chosen
        total: 60,
      },
      {
        studentId: "s1",
        semesterName: null,
        departmentId: null,
        examTermId: "exam-final-26",
        examTermName: "Annual Exam 2026",
        isSubmitted: true, // Null departmentId / semesterName must be excluded when scoped
        total: 95,
      },
      {
        studentId: "s1",
        semesterName: "Class 5",
        departmentId: null,
        examTermId: "exam-final-26",
        examTermName: "Annual Exam 2026",
        isSubmitted: true, // Null departmentId must be excluded when activeDeptId is set
        total: 88,
      },
      {
        studentId: "s1",
        semesterName: null,
        departmentId: "dept-pri",
        examTermId: "exam-final-26",
        examTermName: "Annual Exam 2026",
        isSubmitted: true, // Null semesterName must be excluded when activeFromTerm is set
        total: 86,
      },
    ];

    const filtered = filterGradesForPromotionTerm(rows, {
      activeFromTerm: "Class 5",
      activeExam: exam,
      activeDeptId: "dept-pri",
      requireSubmitted: true,
      requirePublished: true,
    });
    expect(filtered).toHaveLength(1);
    expect(filtered[0].total).toBe(80);

    const blockedUnpublished = filterGradesForPromotionTerm(rows, {
      activeFromTerm: "Class 5",
      activeExam: unpublishedExam,
      activeDeptId: "dept-pri",
      requireSubmitted: true,
      requirePublished: true,
    });
    expect(blockedUnpublished).toEqual([]);
  });

  it("buildStudentTabulationSubjects includes cross-semester submitted grades when termSubjects is empty", () => {
    const entries = buildStudentTabulationSubjects(
      [],
      [
        {
          code: "ENGLISH",
          title: "English literature",
          credit: 3,
          is_optional_subject: false,
        },
      ],
      [
        {
          courseCode: "english",
          courseTitle: "English literature",
          credits: 3,
          total: 80,
          gpa: 4.0,
          letterGrade: "A+",
          isSubmitted: true,
          cqPassed: true,
          mcqPassed: true,
          practicalPassed: true,
        },
      ],
      {
        gradingScale: "cgpa_4",
        isDemoMode: false,
        studentIndex: 0,
      }
    );

    expect(entries).toHaveLength(1);
    expect(entries[0]).toMatchObject({
      courseCode: "ENGLISH",
      courseTitle: "English literature",
      totalMarks: 80,
      gpa: 4.0,
      letterGrade: "A+",
      isGraded: true,
    });

    const summary = evaluateTabulationStudent(entries, "cgpa_4");
    expect(summary.finalGpa).toBe(4.0);
    expect(summary.letterGrade).toBe("A+");
    expect(summary.isPass).toBe(true);
    expect(summary.totalMarks).toBe(80);
  });

  it("buildStudentTabulationSubjects merges termSubjects + extra courses without duplicates and flags drafts", () => {
    const entries = buildStudentTabulationSubjects(
      [
        {
          code: "ENG-101",
          title: "English I",
          credit: 3,
          is_optional_subject: false,
        },
      ],
      [
        {
          code: "ENG-101",
          title: "English I",
          credit: 3,
          is_optional_subject: false,
        },
        {
          code: "CSE-202",
          title: "Algorithms",
          credit: 3,
          is_optional_subject: false,
        },
      ],
      [
        {
          courseCode: "eng-101",
          total: 75,
          gpa: 3.75,
          letterGrade: "A",
          isSubmitted: true,
        },
        {
          courseCode: "ENG-101",
          total: 50,
          gpa: 2.5,
          letterGrade: "C+",
          isSubmitted: false,
        },
        {
          courseCode: "CSE-202",
          total: 68,
          gpa: 0,
          letterGrade: "Draft",
          isSubmitted: false,
        },
      ],
      {
        gradingScale: "cgpa_4",
        isDemoMode: false,
        studentIndex: 0,
      }
    );

    expect(entries).toHaveLength(2);
    expect(entries[0]).toMatchObject({
      courseCode: "ENG-101",
      totalMarks: 75,
      isGraded: true,
      letterGrade: "A",
    });
    expect(entries[1]).toMatchObject({
      courseCode: "CSE-202",
      totalMarks: 0,
      isGraded: false,
      letterGrade: "Draft (Not Submitted)",
    });
  });

  it("buildPromotionPlan skips occupiedTargetRolls across sequential batches and prevents duplicate rolls", () => {
    const batch = [
      {
        profileId: "s-b",
        studentId: "CSE-26-1002",
        studentName: "Student B",
        currentRoll: 1,
        meritPosition: 1,
        finalGpa: 3.9,
        totalMarks: 88,
      },
      {
        profileId: "s-c",
        studentId: "CSE-26-1003",
        studentName: "Student C",
        currentRoll: 2,
        meritPosition: 2,
        finalGpa: 3.6,
        totalMarks: 78,
      },
      {
        profileId: "s-d",
        studentId: "CSE-26-1004",
        studentName: "Student D",
        currentRoll: 223380,
        meritPosition: null,
        finalGpa: 0,
        totalMarks: 0,
      },
    ];

    const plan = buildPromotionPlan(batch, {
      isSelected: (c) => c.profileId !== "s-d",
      departmentId: "dept-cse",
      fromTerm: "1st Semester",
      toTerm: "2nd Semester",
      autoMeritRoll: true,
      occupiedTargetRolls: [1, 223380],
    });

    expect(plan.entries.map((e) => [e.studentId, e.status, e.toRoll])).toEqual([
      ["CSE-26-1002", "promoted", 2],
      ["CSE-26-1003", "promoted", 3],
      ["CSE-26-1004", "retained", null],
    ]);

    const keepRollPlan = buildPromotionPlan(batch.slice(0, 2), {
      isSelected: () => true,
      departmentId: "dept-cse",
      fromTerm: "1st Semester",
      toTerm: "2nd Semester",
      autoMeritRoll: false,
      occupiedTargetRolls: [1],
    });
    expect(keepRollPlan.entries.map((e) => e.toRoll)).toEqual([2, 3]);

    const gradPlan = buildPromotionPlan(batch.slice(0, 1), {
      isSelected: () => true,
      departmentId: "dept-cse",
      fromTerm: "8th Semester",
      toTerm: "Graduated",
      autoMeritRoll: true,
      occupiedTargetRolls: [1],
    });
    expect(gradPlan.entries[0].status).toBe("graduated");
    expect(gradPlan.entries[0].toRoll).toBeNull();
  });

  it("renderAcademicIdFromPattern formats {DEPT}-{YY}-{SEQ4} identically for Web and Mobile", () => {
    expect(renderAcademicIdFromPattern("{DEPT}-{YY}-{SEQ4}", "CSE", 1002, 2026)).toBe(
      "CSE-26-1002"
    );
  });
});
