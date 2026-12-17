import type { GradingScale, ProgramTierCategory } from "@/types/admin";
import { calculateGradeByScale } from "@/lib/gradingEngine";

export interface StudentMarkEntry {
  id: string;
  studentId: string;
  name: string;
  rankBadge?: string;
  crBadge?: string;
  attendance: number; // Max 10 (UGC 4.00)
  quiz: number;       // Max 10 (UGC 4.00)
  midterm: number;    // Max 25 (UGC 4.00)
  lab: number;        // Max 15 (UGC 4.00)
  final: number;      // Max 40 (UGC 4.00)
  classTest?: number; // Max 10 (BD Board 5.00)
  mcq?: number;       // Max 30 (BD Board 5.00)
  cq?: number;        // Max 50 (BD Board 5.00)
  practical?: number; // Max 10 (BD Board 5.00)
  total: number;      // Max 100
  gpa: number;
  letterGrade: string;
  cqPassed?: boolean;
  mcqPassed?: boolean;
  practicalPassed?: boolean;
  isFocused?: boolean;
}

export type BdScoreField = "classTest" | "mcq" | "cq" | "practical";
export type ScoreField =
  | "attendance"
  | "quiz"
  | "midterm"
  | "lab"
  | "final"
  | BdScoreField;
export type EditableScoreField =
  | "quiz"
  | "midterm"
  | "lab"
  | "final"
  | BdScoreField;

export const COURSE_OPTIONS: readonly string[] = [];

export const SEMESTER_OPTIONS: readonly string[] = [];

// Score limits definition (10 + 10 + 25 + 15 + 40 = 100% normalized basis)
export const LIMITS = {
  attendance: 10,
  quiz: 10,
  midterm: 25,
  lab: 15,
  final: 40,
} as const;

export type BdSplitPresetKey =
  | "standard_lab"
  | "nctb_science"
  | "nctb_theory"
  | "primary"
  | "written_only";

export interface BdAssessmentLimits {
  key: BdSplitPresetKey;
  label: string;
  classTest: number;
  mcq: number;
  cq: number;
  practical: number;
}

export const BD_SPLIT_PRESETS: Record<BdSplitPresetKey, BdAssessmentLimits> = {
  standard_lab: {
    key: "standard_lab",
    label: "Standard (CT 10 / MCQ 30 / CQ 50 / Prac 10)",
    classTest: 10,
    mcq: 30,
    cq: 50,
    practical: 10,
  },
  nctb_science: {
    key: "nctb_science",
    label: "NCTB Science Lab (MCQ 25 / CQ 50 / Prac 25)",
    classTest: 0,
    mcq: 25,
    cq: 50,
    practical: 25,
  },
  nctb_theory: {
    key: "nctb_theory",
    label: "NCTB Theory (MCQ 30 / CQ 70)",
    classTest: 0,
    mcq: 30,
    cq: 70,
    practical: 0,
  },
  primary: {
    key: "primary",
    label: "Primary (CT 20 / Written 80)",
    classTest: 20,
    mcq: 0,
    cq: 80,
    practical: 0,
  },
  written_only: {
    key: "written_only",
    label: "Written & CT (CT 10 / CQ 90)",
    classTest: 10,
    mcq: 0,
    cq: 90,
    practical: 0,
  },
};

export function resolveBdAssessmentLimits(options?: {
  programTier?: ProgramTierCategory | null;
  subjectType?: "Theory" | "Lab" | string | null;
  subjectTitle?: string | null;
  overrideKey?: BdSplitPresetKey | null;
}): BdAssessmentLimits {
  if (options?.overrideKey && BD_SPLIT_PRESETS[options.overrideKey]) {
    return BD_SPLIT_PRESETS[options.overrideKey];
  }
  if (options?.programTier === "primary") {
    return BD_SPLIT_PRESETS.primary;
  }
  const title = (options?.subjectTitle || "").toLowerCase();
  const isLab =
    options?.subjectType === "Lab" ||
    /\b(practical|lab|ict|physics|chemistry|biology|computer)\b/i.test(title);
  if (isLab) {
    return BD_SPLIT_PRESETS.standard_lab;
  }
  return BD_SPLIT_PRESETS.nctb_theory;
}

// Default Bangladesh National Education Board 5.00 GPA score limits (10 + 30 + 50 + 10 = 100)
export const BD_BOARD_LIMITS = {
  classTest: 10,
  mcq: 30,
  cq: 50,
  practical: 10,
} as const;

export const ALL_SCORE_LIMITS: Record<ScoreField, number> = {
  ...LIMITS,
  ...BD_BOARD_LIMITS,
};

export const INITIAL_ROWS: StudentMarkEntry[] = [];

// Helper to compute Letter Grade and GPA based on active scale (BD Board 5.00 vs UGC 4.00)
export function calculateGrade(
  total: number,
  scale: GradingScale = "cgpa_4"
): { gpa: number; letter: string } {
  const res = calculateGradeByScale(total, scale);
  return { gpa: res.gpa, letter: res.letterGrade };
}

// Helper for semantic grade pill styling
export function getGradeBadge(grade: string): string {
  switch (grade) {
    case "A+":
      return "bg-success-light text-success border border-success/30";
    case "A":
    case "A-":
      return "bg-brand-soft text-brand border border-brand/30";
    case "B+":
    case "B":
    case "B-":
      return "bg-warning-light text-warning border border-warning/30";
    case "C":
    case "C+":
    case "D":
      return "bg-surface-2 text-fg-muted border border-line";
    case "F":
      return "bg-danger-light text-danger border border-danger/30";
    default:
      return "bg-surface-2 text-fg-muted border border-line";
  }
}
