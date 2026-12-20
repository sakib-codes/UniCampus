import { normalizeCourseCode } from "@/components/advising/advisingData";
import {
  calculateBdCombinedGpa,
  calculateGradeByScale,
  resolveReligionSubjectTitle,
  UGC_CGPA_4_LEGEND,
  type BdCombinedGpaSummary,
  type BdSubjectScoreEntry,
} from "@/lib/gradingEngine";
import type { GradingScale, Profile } from "@/types/admin";

export interface TabulationSubjectEntry extends BdSubjectScoreEntry {
  credits: number;
  isGraded: boolean;
}

export interface TabulationCurriculumSubject {
  code: string;
  title: string;
  credit?: number | null;
  is_optional_subject?: boolean | null;
}

export interface TabulationGradeRowLike {
  courseCode: string;
  courseTitle?: string | null;
  credits?: number | null;
  total: number;
  gpa: number;
  letterGrade: string;
  isSubmitted: boolean;
  isOptionalSubject?: boolean | null;
  cqPassed?: boolean | null;
  mcqPassed?: boolean | null;
  practicalPassed?: boolean | null;
}

function normCode(raw: string): string {
  const cleaned = raw.trim();
  if (!cleaned) return "";
  return normalizeCourseCode(cleaned) || cleaned.toUpperCase();
}

function resolveCredit(
  gradeCredits: number | null | undefined,
  subjectCredits: number | null | undefined
): number {
  if (
    typeof gradeCredits === "number" &&
    Number.isFinite(gradeCredits) &&
    gradeCredits >= 0
  ) {
    return gradeCredits;
  }
  if (
    typeof subjectCredits === "number" &&
    Number.isFinite(subjectCredits) &&
    subjectCredits >= 0
  ) {
    return subjectCredits;
  }
  return 3;
}

function findBestGradeForCode<T extends TabulationGradeRowLike>(
  grades: readonly T[],
  normalizedCode: string
): T | undefined {
  let fallback: T | undefined;
  for (const g of grades) {
    if (normCode(g.courseCode) !== normalizedCode) continue;
    if (g.isSubmitted) return g;
    if (!fallback) fallback = g;
  }
  return fallback;
}

/**
 * Builds the complete subject list for a student's tabulation & marksheet.
 * Preserves curriculum `termSubjects` first, then appends any additional
 * cross-semester, retake, or unmapped graded subjects for that student so
 * submitted marks never disappear when subject semester != student semester.
 */
export function buildStudentTabulationSubjects(
  termSubjects: readonly TabulationCurriculumSubject[],
  allDeptSubjects: readonly TabulationCurriculumSubject[],
  studentGrades: readonly TabulationGradeRowLike[],
  options: {
    studentReligion?: string | null;
    gradingScale: GradingScale;
    isDemoMode: boolean;
    studentIndex: number;
  }
): TabulationSubjectEntry[] {
  const { studentReligion, gradingScale, isDemoMode, studentIndex } = options;
  const seenCodes = new Set<string>();
  const deptByCode = new Map<string, TabulationCurriculumSubject>();
  for (const sub of allDeptSubjects) {
    const key = normCode(sub.code);
    if (key && !deptByCode.has(key)) {
      deptByCode.set(key, sub);
    }
  }

  const results: TabulationSubjectEntry[] = termSubjects.map((sub, sIdx) => {
    const key = normCode(sub.code);
    if (key) seenCodes.add(key);
    const matched = key ? findBestGradeForCode(studentGrades, key) : undefined;
    const resolvedCredits = resolveCredit(matched?.credits, sub.credit);
    const displayTitle = resolveReligionSubjectTitle(
      sub.title,
      studentReligion ?? undefined
    );

    if (isDemoMode) {
      const total = matched
        ? matched.total
        : 72 + ((studentIndex * 7 + sIdx * 5) % 24);
      const calc = calculateGradeByScale(total, gradingScale);
      const gpa = matched ? matched.gpa : calc.gpa;
      return {
        courseCode: sub.code,
        courseTitle: displayTitle,
        totalMarks: total,
        gpa,
        credits: resolvedCredits,
        letterGrade: matched ? matched.letterGrade : calc.letterGrade,
        isOptionalSubject: Boolean(sub.is_optional_subject),
        passedComponents:
          gpa > 0 &&
          matched?.cqPassed !== false &&
          matched?.mcqPassed !== false &&
          matched?.practicalPassed !== false,
        isGraded: true,
      };
    }

    if (!matched || !matched.isSubmitted) {
      return {
        courseCode: sub.code,
        courseTitle: displayTitle,
        totalMarks: 0,
        gpa: 0,
        credits: resolvedCredits,
        letterGrade:
          matched && !matched.isSubmitted && matched.total > 0
            ? "Draft (Not Submitted)"
            : "Not Graded",
        isOptionalSubject: Boolean(sub.is_optional_subject),
        passedComponents: false,
        isGraded: false,
      };
    }

    return {
      courseCode: sub.code,
      courseTitle: displayTitle,
      totalMarks: matched.total,
      gpa: matched.gpa,
      credits: resolvedCredits,
      letterGrade: matched.letterGrade,
      isOptionalSubject: Boolean(
        matched.isOptionalSubject ?? sub.is_optional_subject
      ),
      passedComponents:
        matched.gpa > 0 &&
        matched.cqPassed !== false &&
        matched.mcqPassed !== false &&
        matched.practicalPassed !== false,
      isGraded: true,
    };
  });

  // Append any extra graded subjects not present in `termSubjects`
  const orderedGrades = [
    ...studentGrades.filter((g) => g.isSubmitted),
    ...studentGrades.filter((g) => !g.isSubmitted),
  ];

  for (const g of orderedGrades) {
    const key = normCode(g.courseCode);
    if (!key || seenCodes.has(key)) continue;
    seenCodes.add(key);

    const meta = deptByCode.get(key);
    const displayCode = meta?.code || g.courseCode;
    const rawTitle = meta?.title || g.courseTitle?.trim() || displayCode;
    const displayTitle = resolveReligionSubjectTitle(
      rawTitle,
      studentReligion ?? undefined
    );
    const resolvedCredits = resolveCredit(g.credits, meta?.credit);
    const isOptional = Boolean(
      g.isOptionalSubject ?? meta?.is_optional_subject
    );

    if (g.isSubmitted) {
      results.push({
        courseCode: displayCode,
        courseTitle: displayTitle,
        totalMarks: g.total,
        gpa: g.gpa,
        credits: resolvedCredits,
        letterGrade: g.letterGrade,
        isOptionalSubject: isOptional,
        passedComponents:
          g.gpa > 0 &&
          g.cqPassed !== false &&
          g.mcqPassed !== false &&
          g.practicalPassed !== false,
        isGraded: true,
      });
    } else if (!isDemoMode && g.total > 0) {
      results.push({
        courseCode: displayCode,
        courseTitle: displayTitle,
        totalMarks: 0,
        gpa: 0,
        credits: resolvedCredits,
        letterGrade: "Draft (Not Submitted)",
        isOptionalSubject: isOptional,
        passedComponents: false,
        isGraded: false,
      });
    }
  }

  return results;
}

export interface TabulationScoreInput extends BdSubjectScoreEntry {
  credits?: number;
}

export interface EvaluatedTabulationSummary extends BdCombinedGpaSummary {
  totalCredits: number;
}

function getUgcLetterGradeForGpa(cgpa: number): string {
  for (const band of UGC_CGPA_4_LEGEND) {
    if (band.gpa > 0 && cgpa >= band.gpa) {
      return band.letterGrade;
    }
  }
  return "F";
}

/**
 * Computes UGC 4.00 credit-weighted CGPA across a student's graded courses.
 * Any F (0.00 / failed components) or overall CGPA < 2.00 marks the student as failed.
 */
export function calculateUgcCreditWeightedGpa(
  subjects: readonly TabulationScoreInput[]
): EvaluatedTabulationSummary {
  const totalMarks = Number(
    subjects
      .reduce(
        (sum, s) => sum + (Number.isFinite(s.totalMarks) ? s.totalMarks : 0),
        0
      )
      .toFixed(2)
  );

  if (subjects.length === 0) {
    return {
      finalGpa: 0,
      gpaWithoutOptional: 0,
      optionalBonusPoints: 0,
      letterGrade: "F",
      isPass: false,
      failedCompulsoryCount: 0,
      totalMarks,
      compulsoryCount: 0,
      optionalSubjectCode: null,
      totalCredits: 0,
    };
  }

  let totalCredits = 0;
  let weightedPoints = 0;
  let failedCount = 0;

  for (const s of subjects) {
    const cr =
      typeof s.credits === "number" && Number.isFinite(s.credits) && s.credits >= 0
        ? s.credits
        : 3;
    const gp = Number.isFinite(s.gpa) ? Math.max(0, Math.min(4.0, s.gpa)) : 0;
    totalCredits += cr;
    weightedPoints += gp * cr;

    if (gp <= 0 || s.letterGrade === "F" || s.passedComponents === false) {
      failedCount += 1;
    }
  }

  const finalGpa =
    totalCredits > 0
      ? Number(Math.min(4.0, weightedPoints / totalCredits).toFixed(2))
      : 0;
  const isPass = subjects.length > 0 && failedCount === 0 && finalGpa >= 2.0;
  const letterGrade = isPass ? getUgcLetterGradeForGpa(finalGpa) : "F";

  return {
    finalGpa,
    gpaWithoutOptional: finalGpa,
    optionalBonusPoints: 0,
    letterGrade,
    isPass,
    failedCompulsoryCount: failedCount,
    totalMarks,
    compulsoryCount: subjects.length,
    optionalSubjectCode: null,
    totalCredits: Number(totalCredits.toFixed(2)),
  };
}

/**
 * Branches tabulation calculation cleanly between BD Board GPA 5.00
 * (with 4th-subject bonus) and UGC University CGPA 4.00 (credit-weighted).
 */
export function evaluateTabulationStudent(
  subjects: TabulationScoreInput[],
  gradingScale: GradingScale
): EvaluatedTabulationSummary {
  if (gradingScale === "gpa_5") {
    const summary = calculateBdCombinedGpa(subjects);
    const totalCredits = Number(
      subjects
        .reduce((sum, s) => {
          const cr =
            typeof s.credits === "number" && Number.isFinite(s.credits) && s.credits >= 0
              ? s.credits
              : 3;
          return sum + cr;
        }, 0)
        .toFixed(2)
    );
    return {
      ...summary,
      totalCredits,
    };
  }
  return calculateUgcCreditWeightedGpa(subjects);
}

/**
 * Separates approved active students in the selected department into:
 * - `cohort`: students strictly matching `activeFromTerm` (case-insensitive)
 * - `unassigned`: students missing `semester_name` (preventing cross-cohort leakage)
 */
export function filterPromotionCohortProfiles<
  T extends Pick<
    Profile,
    | "id"
    | "role"
    | "is_approved"
    | "account_status"
    | "department_id"
    | "semester_name"
    | "academic_year"
  >,
>(
  profiles: readonly T[],
  options: {
    activeDeptId: string;
    activeFromTerm: string;
    graduatedProfileIds: ReadonlySet<string>;
  }
): { cohort: T[]; unassigned: T[] } {
  const cleanDept = options.activeDeptId.trim();
  const cleanFromTerm = options.activeFromTerm.trim().toLowerCase();

  const cohort: T[] = [];
  const unassigned: T[] = [];

  for (const p of profiles) {
    if (p.role !== "student" || !p.is_approved) continue;
    if (p.account_status === "suspended" || p.account_status === "rejected") continue;
    if (p.semester_name === "Graduated") continue;
    if (p.academic_year?.startsWith("Graduated")) continue;
    if (options.graduatedProfileIds.has(p.id)) continue;
    if (cleanDept && p.department_id !== cleanDept) continue;

    const sem = p.semester_name?.trim() || "";
    if (!sem) {
      unassigned.push(p);
      continue;
    }

    if (!cleanFromTerm || sem.toLowerCase() === cleanFromTerm) {
      cohort.push(p);
    }
  }

  return { cohort, unassigned };
}

export interface PromotionCandidateLike {
  profileId: string;
  studentId: string;
  studentName: string;
  currentRoll: number | null;
  meritPosition: number | null;
  finalGpa: number;
  totalMarks: number;
}

export interface PromotionPreviewRow<T extends PromotionCandidateLike> {
  candidate: T;
  willPromote: boolean;
  status: "promoted" | "retained" | "graduated";
  newRoll: number | null;
}

export interface PromotionExecutionEntry {
  studentProfileId: string;
  studentId: string;
  studentName: string;
  departmentId: string;
  fromTerm: string;
  toTerm: string;
  fromRoll: number | null;
  toRoll: number | null;
  meritPosition: number | null;
  gpa: number;
  totalMarks: number;
  status: "promoted" | "retained" | "graduated";
}

/**
 * Single source of truth for both the Promotion Preview table and batch execution,
 * ensuring merit roll numbering (`nextRoll++`) increments ONLY for `status === "promoted"`.
 */
export function buildPromotionPlan<T extends PromotionCandidateLike>(
  candidates: readonly T[],
  options: {
    isSelected: (candidate: T) => boolean;
    departmentId: string;
    fromTerm: string;
    toTerm: string;
    autoMeritRoll: boolean;
    /** Positive class rolls already occupied in the target `(department, toTerm)` cohort. */
    occupiedTargetRolls?: Iterable<number>;
  }
): {
  previewRows: Array<PromotionPreviewRow<T>>;
  entries: PromotionExecutionEntry[];
} {
  const usedRolls = new Set<number>();
  if (options.occupiedTargetRolls) {
    for (const r of options.occupiedTargetRolls) {
      if (typeof r === "number" && Number.isInteger(r) && r > 0) {
        usedRolls.add(r);
      }
    }
  }

  let nextRoll = 1;
  const allocateNextFreeRoll = (): number => {
    while (usedRolls.has(nextRoll)) {
      nextRoll += 1;
    }
    const assigned = nextRoll;
    usedRolls.add(assigned);
    nextRoll += 1;
    return assigned;
  };

  const previewRows: Array<PromotionPreviewRow<T>> = [];
  const entries: PromotionExecutionEntry[] = [];

  for (const c of candidates) {
    const willPromote = options.isSelected(c);
    const status: "promoted" | "retained" | "graduated" = !willPromote
      ? "retained"
      : options.toTerm === "Graduated"
        ? "graduated"
        : "promoted";

    let newRoll: number | null = null;
    if (status === "promoted") {
      if (options.autoMeritRoll) {
        newRoll = allocateNextFreeRoll();
      } else if (
        c.currentRoll !== null &&
        Number.isInteger(c.currentRoll) &&
        c.currentRoll > 0 &&
        !usedRolls.has(c.currentRoll)
      ) {
        usedRolls.add(c.currentRoll);
        newRoll = c.currentRoll;
      } else {
        newRoll = allocateNextFreeRoll();
      }
    }

    previewRows.push({
      candidate: c,
      willPromote,
      status,
      newRoll,
    });

    entries.push({
      studentProfileId: c.profileId,
      studentId: c.studentId,
      studentName: c.studentName,
      departmentId: options.departmentId,
      fromTerm: options.fromTerm,
      toTerm: status === "retained" ? options.fromTerm : options.toTerm,
      fromRoll: c.currentRoll,
      toRoll: newRoll,
      meritPosition: c.meritPosition,
      gpa: c.finalGpa,
      totalMarks: c.totalMarks,
      status,
    });
  }

  return { previewRows, entries };
}

export interface PromotionTermGradeLike {
  departmentId?: string | null;
  semesterName?: string | null;
  examTermId?: string | null;
  examTermName?: string | null;
  isSubmitted?: boolean;
  total?: number;
}

/**
 * Isolates grade rows by exam term, submitted status, publish state, department,
 * and source term so annual promotion never mixes Half-Yearly, Model Test,
 * unsubmitted drafts, or cross-department records.
 */
export function filterGradesForPromotionTerm<T extends PromotionTermGradeLike>(
  grades: readonly T[],
  options: {
    activeFromTerm?: string | null;
    activeExam?: { id: string; name: string; is_published?: boolean } | null;
    activeDeptId?: string | null;
    requireSubmitted?: boolean;
    requirePublished?: boolean;
  }
): T[] {
  const requireSubmitted = options.requireSubmitted ?? true;
  const requirePublished = options.requirePublished ?? false;

  if (requirePublished && (!options.activeExam || !options.activeExam.is_published)) {
    return [];
  }

  const cleanDept = (options.activeDeptId || "").trim();
  const cleanTerm = (options.activeFromTerm || "").trim().toLowerCase();
  const activeExam = options.activeExam ?? null;

  return grades.filter((g) => {
    if (requireSubmitted) {
      if (g.isSubmitted !== true) return false;
    } else if (!g.isSubmitted && (!g.total || g.total === 0)) {
      return false;
    }

    if (cleanDept && (!g.departmentId || g.departmentId.trim() !== cleanDept)) {
      return false;
    }

    if (
      cleanTerm &&
      (!g.semesterName || g.semesterName.trim().toLowerCase() !== cleanTerm)
    ) {
      return false;
    }

    if (activeExam) {
      if (g.examTermId) {
        if (g.examTermId !== activeExam.id) return false;
      } else if (g.examTermName) {
        if (
          g.examTermName.trim().toLowerCase() !==
          activeExam.name.trim().toLowerCase()
        ) {
          return false;
        }
      } else {
        return false;
      }
    }

    return true;
  });
}
