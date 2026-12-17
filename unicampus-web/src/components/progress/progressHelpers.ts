import { normalizeCourseCode } from "@/components/advising/advisingData";
import {
  calculateBdCombinedGpa,
  getGradeScaleLegend,
  type BdSubjectScoreEntry,
} from "@/lib/gradingEngine";
import {
  evaluateTabulationStudent,
  type EvaluatedTabulationSummary,
  type TabulationScoreInput,
} from "@/lib/tabulationUtils";
import type { SyncStudentGradeRow } from "@/lib/supabase/syncBridge";
import type { ExamTerm, GradingScale, Subject } from "@/types/admin";
import type { SimCourse } from "./progressData";

/**
 * Preserves `0` credits for non-credit BD Primary / School / College subjects.
 * Never coerces `0` to `3`.
 */
export function resolveSafeCredits(
  primary?: number | null,
  fallbackSubjectCredit?: number | null,
  defaultCredits = 3
): number {
  if (typeof primary === "number" && Number.isFinite(primary) && primary >= 0) {
    return primary;
  }
  if (
    typeof fallbackSubjectCredit === "number" &&
    Number.isFinite(fallbackSubjectCredit) &&
    fallbackSubjectCredit >= 0
  ) {
    return fallbackSubjectCredit;
  }
  return defaultCredits;
}

export interface PublishableGradeLike {
  isSubmitted?: boolean;
  examTermId?: string | null;
  examTermName?: string | null;
}

/**
 * Strictly excludes unsubmitted faculty drafts (`isSubmitted !== true`) and
 * grades belonging to unpublished exam terms (`exam_terms.is_published === false`).
 */
export function filterStudentPublishedGrades<T extends PublishableGradeLike>(
  grades: readonly T[],
  examTerms: readonly Pick<ExamTerm, "id" | "name" | "is_published">[]
): T[] {
  const termPublishedById = new Map<string, boolean>();
  const unpublishedTermNames = new Set<string>();
  for (const term of examTerms) {
    const isPublished = Boolean(term.is_published);
    termPublishedById.set(term.id, isPublished);
    if (!isPublished && term.name) {
      unpublishedTermNames.add(term.name.trim().toLowerCase());
    }
  }

  return grades.filter((g) => {
    if (g.isSubmitted !== true) return false;
    if (g.examTermId) {
      return termPublishedById.get(g.examTermId) === true;
    }
    if (g.examTermName) {
      const nameLower = g.examTermName.trim().toLowerCase();
      if (unpublishedTermNames.has(nameLower)) return false;
    }
    return true;
  });
}

export interface StudentScaleEvaluation {
  finalGpa: number;
  letterGrade: string;
  isPass: boolean;
  completedCredits: number;
  gradedCredits: number;
  passedSubjectsCount: number;
  evaluatedCount: number;
  termCount: number;
  latestTermSummary: EvaluatedTabulationSummary | null;
}

/**
 * Evaluates a student's published grade rows using the active BD grading scale:
 * - `gpa_5`: groups by exam term and applies `evaluateTabulationStudent(..., "gpa_5")`
 *   (`calculateBdCombinedGpa` — compulsory fail -> 0.00, 4th-subject bonus).
 * - `cgpa_4`: applies `evaluateTabulationStudent(..., "cgpa_4")` (credit-weighted, 0-credit preserved).
 */
export function evaluateStudentGradesByScale(
  grades: readonly SyncStudentGradeRow[],
  subjects: readonly Pick<Subject, "code" | "credit" | "is_optional_subject">[],
  gradingScale: GradingScale,
  options?: {
    fallbackSemesterName?: string;
    examTerms?: readonly Pick<ExamTerm, "id" | "name">[];
  }
): StudentScaleEvaluation {
  if (grades.length === 0) {
    return {
      finalGpa: 0,
      letterGrade: "F",
      isPass: false,
      completedCredits: 0,
      gradedCredits: 0,
      passedSubjectsCount: 0,
      evaluatedCount: 0,
      termCount: 0,
      latestTermSummary: null,
    };
  }

  const subjectByCode = new Map<
    string,
    Pick<Subject, "code" | "credit" | "is_optional_subject">
  >();
  for (const s of subjects) {
    const norm = normalizeCourseCode(s.code) || s.code.trim().toUpperCase();
    subjectByCode.set(norm, s);
  }

  const idsByLowerName = new Map<string, Set<string>>();
  for (const term of options?.examTerms ?? []) {
    const id = term.id?.trim();
    const lowerName = term.name?.trim().toLowerCase();
    if (id && lowerName) {
      const set = idsByLowerName.get(lowerName) ?? new Set<string>();
      set.add(id);
      idsByLowerName.set(lowerName, set);
    }
  }
  const uniqueTermIdByName = new Map<string, string>();
  for (const [lowerName, ids] of idsByLowerName.entries()) {
    if (ids.size === 1) {
      uniqueTermIdByName.set(lowerName, Array.from(ids)[0]);
    }
  }
  const fallbackSem =
    options?.fallbackSemesterName?.trim().toLowerCase() || "default-sem";

  const mapped: Array<TabulationScoreInput & { termKey: string }> = grades.map(
    (g) => {
      const norm = normalizeCourseCode(g.courseCode) || g.courseCode.trim().toUpperCase();
      const matchedSub = subjectByCode.get(norm);
      const credits = resolveSafeCredits(
        g.credits,
        matchedSub?.credit,
        gradingScale === "gpa_5" ? 0 : 3
      );
      const isOptionalSubject = Boolean(
        g.isOptionalSubject ?? matchedSub?.is_optional_subject
      );
      const safeGpa = Number.isFinite(g.gpa) ? Math.max(0, g.gpa) : 0;
      const passedComponents =
        safeGpa > 0 &&
        g.letterGrade !== "F" &&
        g.cqPassed !== false &&
        g.mcqPassed !== false &&
        g.practicalPassed !== false;

      const semPart = g.semesterName?.trim().toLowerCase() || fallbackSem;
      const rawTermId = g.examTermId?.trim() || "";
      const rawTermName = g.examTermName?.trim() || "";
      const lowerTermName = rawTermName.toLowerCase();
      const termPart =
        rawTermId.toLowerCase() ||
        (lowerTermName
          ? uniqueTermIdByName.get(lowerTermName)?.toLowerCase()
          : undefined) ||
        (lowerTermName ? `name:${lowerTermName}` : "default-term");

      return {
        courseCode: g.courseCode,
        courseTitle: g.courseTitle || g.courseCode,
        totalMarks: Number.isFinite(g.total) ? g.total : 0,
        gpa: safeGpa,
        credits,
        letterGrade: g.letterGrade || "F",
        isOptionalSubject,
        passedComponents,
        termKey: `${semPart}::${termPart}`,
      };
    }
  );

  const passedSubjectsCount = mapped.filter(
    (m) => m.passedComponents !== false && m.gpa > 0 && m.letterGrade !== "F"
  ).length;
  const completedCredits = Number(
    mapped
      .filter((m) => m.passedComponents !== false && m.gpa > 0 && m.letterGrade !== "F")
      .reduce((sum, m) => sum + (m.credits ?? 0), 0)
      .toFixed(2)
  );
  const gradedCredits = Number(
    mapped.reduce((sum, m) => sum + (m.credits ?? 0), 0).toFixed(2)
  );

  if (gradingScale === "gpa_5") {
    const termGroups = new Map<string, TabulationScoreInput[]>();
    for (const item of mapped) {
      const bucket = termGroups.get(item.termKey);
      if (bucket) bucket.push(item);
      else termGroups.set(item.termKey, [item]);
    }
    const summaries = Array.from(termGroups.values()).map((entries) =>
      evaluateTabulationStudent(entries, "gpa_5")
    );
    const latestTermSummary = summaries[summaries.length - 1] ?? null;
    const avgGpa =
      summaries.length > 0
        ? Number(
            (
              summaries.reduce((sum, s) => sum + s.finalGpa, 0) /
              summaries.length
            ).toFixed(2)
          )
        : 0;
    const finalGpa =
      summaries.length === 1
        ? summaries[0].finalGpa
        : avgGpa;
    const isPass =
      summaries.length === 1
        ? summaries[0].isPass
        : summaries.every((s) => s.isPass);
    const letterGrade =
      summaries.length === 1
        ? summaries[0].letterGrade
        : !isPass
        ? "F"
        : finalGpa >= 5.0
        ? "A+"
        : finalGpa >= 4.0
        ? "A"
        : finalGpa >= 3.5
        ? "A-"
        : finalGpa >= 3.0
        ? "B"
        : finalGpa >= 2.0
        ? "C"
        : finalGpa >= 1.0
        ? "D"
        : "F";

    return {
      finalGpa,
      letterGrade,
      isPass,
      completedCredits,
      gradedCredits,
      passedSubjectsCount,
      evaluatedCount: mapped.length,
      termCount: summaries.length,
      latestTermSummary,
    };
  }

  const ugcSummary = evaluateTabulationStudent(mapped, "cgpa_4");
  return {
    finalGpa: ugcSummary.finalGpa,
    letterGrade: ugcSummary.letterGrade,
    isPass: ugcSummary.isPass,
    completedCredits,
    gradedCredits,
    passedSubjectsCount,
    evaluatedCount: mapped.length,
    termCount: 1,
    latestTermSummary: ugcSummary,
  };
}

export interface Gpa5SimulationResult {
  projectedSGPA: number;
  simulatedCGPA: number;
  isPass: boolean;
  optionalBonusPoints: number;
}

/**
 * Evaluates a `gpa_5` GPA scenario simulation using BD Board rules
 * (compulsory fail -> 0.00, 4th-subject optional bonus above 2.00).
 */
export function evaluateGpa5Simulation(
  simCourses: readonly SimCourse[],
  pastTermCount: number,
  pastCumulativeGpa: number
): Gpa5SimulationResult {
  if (simCourses.length === 0) {
    const safePast = Number.isFinite(pastCumulativeGpa) ? pastCumulativeGpa : 0;
    return {
      projectedSGPA: 0,
      simulatedCGPA: safePast,
      isPass: false,
      optionalBonusPoints: 0,
    };
  }

  const legend = getGradeScaleLegend("gpa_5");
  const pointByLetter = new Map(legend.map((b) => [b.letterGrade, b.gpa]));
  const marksByLetter = new Map(legend.map((b) => [b.letterGrade, b.minMarks]));

  const entries: BdSubjectScoreEntry[] = simCourses.map((c) => {
    const gpa = pointByLetter.get(c.grade) ?? 0;
    const totalMarks = marksByLetter.get(c.grade) ?? 0;
    return {
      courseCode: c.code,
      courseTitle: c.name,
      totalMarks,
      gpa,
      letterGrade: c.grade,
      isOptionalSubject: Boolean(c.isOptionalSubject),
      passedComponents: c.grade !== "F" && c.grade !== "Not Graded" && gpa > 0,
    };
  });

  const summary = calculateBdCombinedGpa(entries);
  const projectedSGPA = summary.finalGpa;
  const safePastTerms = Math.max(0, Math.floor(pastTermCount));
  const safePastGpa = Number.isFinite(pastCumulativeGpa)
    ? Math.min(5, Math.max(0, pastCumulativeGpa))
    : 0;
  const simulatedCGPA =
    safePastTerms > 0 && safePastGpa > 0
      ? Number(
          (
            (safePastTerms * safePastGpa + projectedSGPA) /
            (safePastTerms + 1)
          ).toFixed(2)
        )
      : projectedSGPA;

  return {
    projectedSGPA,
    simulatedCGPA,
    isPass: summary.isPass,
    optionalBonusPoints: summary.optionalBonusPoints,
  };
}
