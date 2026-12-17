import type { GradingScale } from "@/types/admin";

export interface GradeBand {
  minMarks: number;
  maxMarks: number;
  letterGrade: string;
  gpa: number;
  remarks: string;
}

export interface GradeCalculationResult {
  letterGrade: string;
  gpa: number;
  scale: GradingScale;
  maxGpa: number;
  isPass: boolean;
  remarks: string;
}

export interface AssessmentComponent {
  key: string;
  label: string;
  shortLabel: string;
  maxMarks: number;
}

/**
 * Bangladesh National Education Board 5.00 GPA scale (Primary, Secondary/SSC, HSC).
 */
export const BD_BOARD_GPA_5_LEGEND: readonly GradeBand[] = [
  { minMarks: 80, maxMarks: 100, letterGrade: "A+", gpa: 5.0, remarks: "Outstanding" },
  { minMarks: 70, maxMarks: 79, letterGrade: "A", gpa: 4.0, remarks: "Excellent" },
  { minMarks: 60, maxMarks: 69, letterGrade: "A-", gpa: 3.5, remarks: "Very Good" },
  { minMarks: 50, maxMarks: 59, letterGrade: "B", gpa: 3.0, remarks: "Good" },
  { minMarks: 40, maxMarks: 49, letterGrade: "C", gpa: 2.0, remarks: "Satisfactory" },
  { minMarks: 33, maxMarks: 39, letterGrade: "D", gpa: 1.0, remarks: "Pass" },
  { minMarks: 0, maxMarks: 32, letterGrade: "F", gpa: 0.0, remarks: "Fail" },
] as const;

/**
 * Bangladesh UGC Uniform 4.00 CGPA scale (Undergraduate & Postgraduate).
 */
export const UGC_CGPA_4_LEGEND: readonly GradeBand[] = [
  { minMarks: 80, maxMarks: 100, letterGrade: "A+", gpa: 4.0, remarks: "Outstanding" },
  { minMarks: 75, maxMarks: 79, letterGrade: "A", gpa: 3.75, remarks: "Excellent" },
  { minMarks: 70, maxMarks: 74, letterGrade: "A-", gpa: 3.5, remarks: "Very Good" },
  { minMarks: 65, maxMarks: 69, letterGrade: "B+", gpa: 3.25, remarks: "Good" },
  { minMarks: 60, maxMarks: 64, letterGrade: "B", gpa: 3.0, remarks: "Satisfactory" },
  { minMarks: 55, maxMarks: 59, letterGrade: "B-", gpa: 2.75, remarks: "Above Average" },
  { minMarks: 50, maxMarks: 54, letterGrade: "C+", gpa: 2.5, remarks: "Average" },
  { minMarks: 45, maxMarks: 49, letterGrade: "C", gpa: 2.25, remarks: "Below Average" },
  { minMarks: 40, maxMarks: 44, letterGrade: "D", gpa: 2.0, remarks: "Pass" },
  { minMarks: 0, maxMarks: 39, letterGrade: "F", gpa: 0.0, remarks: "Fail" },
] as const;

export const BD_SCHOOL_ASSESSMENT_SCHEMA: readonly AssessmentComponent[] = [
  { key: "classTest", label: "Class Test", shortLabel: "CT", maxMarks: 10 },
  { key: "mcq", label: "MCQ", shortLabel: "MCQ", maxMarks: 30 },
  { key: "cq", label: "CQ / Written", shortLabel: "CQ", maxMarks: 50 },
  { key: "practical", label: "Practical", shortLabel: "Prac", maxMarks: 10 },
] as const;

export const UGC_UNIVERSITY_ASSESSMENT_SCHEMA: readonly AssessmentComponent[] = [
  { key: "attendance", label: "Attendance", shortLabel: "Att", maxMarks: 10 },
  { key: "quiz", label: "Quiz", shortLabel: "Quiz", maxMarks: 10 },
  { key: "midterm", label: "Midterm", shortLabel: "Mid", maxMarks: 25 },
  { key: "lab", label: "Lab / Assignment", shortLabel: "Lab", maxMarks: 15 },
  { key: "finalExam", label: "Final Exam", shortLabel: "Final", maxMarks: 40 },
] as const;

export function getMaxGpaForScale(scale: GradingScale): number {
  return scale === "gpa_5" ? 5.0 : 4.0;
}

export function getGradeScaleLegend(scale: GradingScale): readonly GradeBand[] {
  return scale === "gpa_5" ? BD_BOARD_GPA_5_LEGEND : UGC_CGPA_4_LEGEND;
}

export function getAssessmentSchema(scale: GradingScale): readonly AssessmentComponent[] {
  return scale === "gpa_5"
    ? BD_SCHOOL_ASSESSMENT_SCHEMA
    : UGC_UNIVERSITY_ASSESSMENT_SCHEMA;
}

export function calculateGradeByScale(
  total: number,
  scale: GradingScale = "cgpa_4"
): GradeCalculationResult {
  const clamped = Number.isFinite(total) ? Math.min(100, Math.max(0, total)) : 0;
  const legend = getGradeScaleLegend(scale);
  const maxGpa = getMaxGpaForScale(scale);

  for (const band of legend) {
    if (clamped >= band.minMarks) {
      return {
        letterGrade: band.letterGrade,
        gpa: band.gpa,
        scale,
        maxGpa,
        isPass: band.gpa > 0,
        remarks: band.remarks,
      };
    }
  }

  return {
    letterGrade: "F",
    gpa: 0.0,
    scale,
    maxGpa,
    isPass: false,
    remarks: "Fail",
  };
}

export function formatGpaForScale(gpa: number, scale: GradingScale): string {
  const maxGpa = getMaxGpaForScale(scale);
  const safe = Number.isFinite(gpa) ? Math.min(maxGpa, Math.max(0, gpa)) : 0;
  return `${safe.toFixed(2)} / ${maxGpa.toFixed(2)}`;
}

// ============================================================================
// Official Bangladesh Board Combined GPA 5.00 Engine (4th Subject + Separate Pass)
// ============================================================================

export interface BdSubjectComponentInput {
  cq: number;
  mcq: number;
  practical?: number;
  classTest?: number;
  cqMax?: number;
  mcqMax?: number;
  practicalMax?: number;
  enforceSeparatePass?: boolean;
}

export interface BdSubjectPassEvaluation {
  total: number;
  cqPassed: boolean;
  mcqPassed: boolean;
  practicalPassed: boolean;
  passedAllComponents: boolean;
  gpa: number;
  letterGrade: string;
}

/**
 * Evaluates a Bangladeshi Board subject mark with optional separate 33% pass
 * checks for CQ, MCQ, and Practical (standard for Class 9-10 SSC & HSC).
 */
export function evaluateBdSubjectPass(
  input: BdSubjectComponentInput
): BdSubjectPassEvaluation {
  const safeNum = (v: number | undefined) =>
    typeof v === "number" && Number.isFinite(v) ? Math.max(0, v) : 0;
  const cq = safeNum(input.cq);
  const mcq = safeNum(input.mcq);
  const practical = safeNum(input.practical);
  const classTest = safeNum(input.classTest);
  const total = Math.min(100, Number((cq + mcq + practical + classTest).toFixed(2)));

  const cqMax =
    typeof input.cqMax === "number" && Number.isFinite(input.cqMax) ? input.cqMax : 50;
  const mcqMax =
    typeof input.mcqMax === "number" && Number.isFinite(input.mcqMax) ? input.mcqMax : 30;
  const practicalMax =
    typeof input.practicalMax === "number" && Number.isFinite(input.practicalMax)
      ? input.practicalMax
      : 10;

  const cqPassed = !input.enforceSeparatePass || cqMax <= 0 || cq >= Math.ceil(cqMax * 0.33);
  const mcqPassed = !input.enforceSeparatePass || mcqMax <= 0 || mcq >= Math.ceil(mcqMax * 0.33);
  const practicalPassed =
    !input.enforceSeparatePass || practicalMax <= 0 || practical >= Math.ceil(practicalMax * 0.33);
  const passedAllComponents = cqPassed && mcqPassed && practicalPassed;

  if (!passedAllComponents) {
    return {
      total,
      cqPassed,
      mcqPassed,
      practicalPassed,
      passedAllComponents: false,
      gpa: 0.0,
      letterGrade: "F",
    };
  }

  const res = calculateGradeByScale(total, "gpa_5");
  return {
    total,
    cqPassed,
    mcqPassed,
    practicalPassed,
    passedAllComponents: res.isPass,
    gpa: res.gpa,
    letterGrade: res.letterGrade,
  };
}

export interface BdSubjectScoreEntry {
  courseCode: string;
  courseTitle: string;
  totalMarks: number;
  gpa: number;
  letterGrade: string;
  isOptionalSubject?: boolean;
  passedComponents?: boolean;
}

export interface BdCombinedGpaSummary {
  finalGpa: number;
  gpaWithoutOptional: number;
  optionalBonusPoints: number;
  letterGrade: string;
  isPass: boolean;
  failedCompulsoryCount: number;
  totalMarks: number;
  compulsoryCount: number;
  optionalSubjectCode: string | null;
}

/**
 * Official Bangladesh Education Board Combined GPA 5.00 calculation:
 * - Any F (0.00) in a compulsory subject => overall 0.00 (Fail).
 * - Optional (4th) subject contributes max(0, optionalGP - 2.00) to numerator
 *   without increasing compulsory divisor; failing 4th subject does NOT fail student.
 * - Final GPA capped at 5.00.
 */
export function calculateBdCombinedGpa(
  subjects: BdSubjectScoreEntry[]
): BdCombinedGpaSummary {
  const compulsory = subjects.filter((s) => !s.isOptionalSubject);
  const optional = subjects.find((s) => s.isOptionalSubject) ?? null;

  const totalMarks = Number(
    subjects.reduce((sum, s) => sum + (Number.isFinite(s.totalMarks) ? s.totalMarks : 0), 0).toFixed(2)
  );

  if (compulsory.length === 0) {
    return {
      finalGpa: 0,
      gpaWithoutOptional: 0,
      optionalBonusPoints: 0,
      letterGrade: "F",
      isPass: false,
      failedCompulsoryCount: 0,
      totalMarks,
      compulsoryCount: 0,
      optionalSubjectCode: optional?.courseCode ?? null,
    };
  }

  const sanitizeGpa = (gpa: number) =>
    Number.isFinite(gpa) ? Math.min(5.0, Math.max(0.0, gpa)) : 0;

  const failedCompulsory = compulsory.filter(
    (s) =>
      sanitizeGpa(s.gpa) <= 0 ||
      s.letterGrade === "F" ||
      s.passedComponents === false
  );

  if (failedCompulsory.length > 0) {
    return {
      finalGpa: 0,
      gpaWithoutOptional: 0,
      optionalBonusPoints: 0,
      letterGrade: "F",
      isPass: false,
      failedCompulsoryCount: failedCompulsory.length,
      totalMarks,
      compulsoryCount: compulsory.length,
      optionalSubjectCode: optional?.courseCode ?? null,
    };
  }

  const sumCompulsoryGp = compulsory.reduce((sum, s) => sum + sanitizeGpa(s.gpa), 0);
  const gpaWithoutOptional = Number(
    Math.min(5.0, sumCompulsoryGp / compulsory.length).toFixed(2)
  );

  const optionalGp = optional ? sanitizeGpa(optional.gpa) : 0;
  const optionalBonusPoints =
    optional &&
    optionalGp > 2.0 &&
    optional.passedComponents !== false &&
    optional.letterGrade !== "F"
      ? Number((optionalGp - 2.0).toFixed(2))
      : 0;

  const finalGpa = Number(
    Math.min(5.0, (sumCompulsoryGp + optionalBonusPoints) / compulsory.length).toFixed(2)
  );

  const letterGrade =
    finalGpa >= 5.0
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
    gpaWithoutOptional,
    optionalBonusPoints,
    letterGrade,
    isPass: true,
    failedCompulsoryCount: 0,
    totalMarks,
    compulsoryCount: compulsory.length,
    optionalSubjectCode: optional?.courseCode ?? null,
  };
}

export interface TabulationRankable {
  studentId: string;
  isPass: boolean;
  finalGpa: number;
  totalMarks: number;
}

/**
 * Ranks students by official Bangladesh school merit order:
 * Passed students first -> highest GPA -> highest Total Marks -> studentId tie-breaker.
 */
export function rankTabulationStudents<T extends TabulationRankable>(
  rows: T[]
): Array<T & { meritPosition: number | null }> {
  const sorted = [...rows].sort((a, b) => {
    if (a.isPass !== b.isPass) return a.isPass ? -1 : 1;
    if (b.finalGpa !== a.finalGpa) return b.finalGpa - a.finalGpa;
    if (b.totalMarks !== a.totalMarks) return b.totalMarks - a.totalMarks;
    return a.studentId.localeCompare(b.studentId);
  });

  let rank = 1;
  return sorted.map((row) => ({
    ...row,
    meritPosition: row.isPass ? rank++ : null,
  }));
}

/**
 * Auto-maps generic NCTB "Religion & Moral Education" to the student's specific
 * faith (Islam, Hinduism, Christianity, Buddhism) using profiles.religion.
 */
export function resolveReligionSubjectTitle(
  subjectTitle: string,
  studentReligion?: string | null
): string {
  if (!/religion\s*(&|and)\s*moral/i.test(subjectTitle)) {
    return subjectTitle;
  }
  const rel = (studentReligion || "").trim().toLowerCase();
  if (!rel || rel === "other") return subjectTitle;

  let prefix = "Islam";
  if (rel.includes("hindu")) prefix = "Hinduism";
  else if (rel.includes("christ")) prefix = "Christianity";
  else if (rel.includes("buddh")) prefix = "Buddhism";
  else if (rel.includes("islam")) prefix = "Islam";
  else return subjectTitle;

  return subjectTitle.replace(/Religion/i, prefix);
}
