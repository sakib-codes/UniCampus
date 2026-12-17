import {
  calculateBdCombinedGpa,
  UGC_CGPA_4_LEGEND,
  type BdCombinedGpaSummary,
  type BdSubjectScoreEntry,
} from "@/lib/gradingEngine";
import type { GradingScale, Profile } from "@/types/admin";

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
  }
): {
  previewRows: Array<PromotionPreviewRow<T>>;
  entries: PromotionExecutionEntry[];
} {
  let nextRoll = 1;
  const previewRows: Array<PromotionPreviewRow<T>> = [];
  const entries: PromotionExecutionEntry[] = [];

  for (const c of candidates) {
    const willPromote = options.isSelected(c);
    const status: "promoted" | "retained" | "graduated" = !willPromote
      ? "retained"
      : options.toTerm === "Graduated"
        ? "graduated"
        : "promoted";

    const newRoll: number | null =
      status === "promoted"
        ? options.autoMeritRoll
          ? nextRoll++
          : c.currentRoll
        : null;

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
