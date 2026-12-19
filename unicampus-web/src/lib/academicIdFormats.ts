export interface AcademicIdFormat {
  id: string;
  name: string;
  role: "student" | "teacher";
  /** Supported tokens: {YY}, {YYYY}, {DEPT}, {SEQ3}, {SEQ4}, {SEQ5} */
  pattern: string;
  startSeq: number;
  isBuiltIn?: boolean;
}

export const DEFAULT_ACADEMIC_ID_FORMATS: AcademicIdFormat[] = [
  {
    id: "std-yy-dept-seq4",
    name: "Standard Institutional",
    role: "student",
    pattern: "{YY}-{DEPT}-{SEQ4}",
    startSeq: 1001,
    isBuiltIn: true,
  },
  {
    id: "std-yyyy-dept-seq3",
    name: "Full Year Compact",
    role: "student",
    pattern: "{YYYY}-{DEPT}-{SEQ3}",
    startSeq: 1,
    isBuiltIn: true,
  },
  {
    id: "std-dept-yy-seq4",
    name: "Department First",
    role: "student",
    pattern: "{DEPT}-{YY}-{SEQ4}",
    startSeq: 1001,
    isBuiltIn: true,
  },
  {
    id: "std-numeric-bd",
    name: "Numeric Batch-Dept-Roll",
    role: "student",
    pattern: "{YY}1-15-{SEQ4}",
    startSeq: 4401,
    isBuiltIn: true,
  },
  {
    id: "tch-fac-dept-seq4",
    name: "Standard Faculty Code",
    role: "teacher",
    pattern: "FAC-{DEPT}-{SEQ4}",
    startSeq: 1040,
    isBuiltIn: true,
  },
  {
    id: "tch-t-dept-seq3",
    name: "Compact Teacher Code",
    role: "teacher",
    pattern: "T-{DEPT}-{SEQ3}",
    startSeq: 1,
    isBuiltIn: true,
  },
  {
    id: "tch-dept-fac-seq3",
    name: "Department Faculty",
    role: "teacher",
    pattern: "{DEPT}-FAC-{SEQ3}",
    startSeq: 101,
    isBuiltIn: true,
  },
];

export function normalizeAcademicIdFormats(raw: unknown): AcademicIdFormat[] {
  if (!Array.isArray(raw) || raw.length === 0) {
    return DEFAULT_ACADEMIC_ID_FORMATS;
  }
  const valid = raw.filter(
    (item): item is AcademicIdFormat =>
      Boolean(item) &&
      typeof item === "object" &&
      typeof (item as AcademicIdFormat).id === "string" &&
      typeof (item as AcademicIdFormat).name === "string" &&
      ((item as AcademicIdFormat).role === "student" ||
        (item as AcademicIdFormat).role === "teacher") &&
      typeof (item as AcademicIdFormat).pattern === "string" &&
      (item as AcademicIdFormat).pattern.trim().length > 0
  );
  const hasStudent = valid.some((f) => f.role === "student");
  const hasTeacher = valid.some((f) => f.role === "teacher");
  const result = [...valid];
  if (!hasStudent) result.push(DEFAULT_ACADEMIC_ID_FORMATS[0]);
  if (!hasTeacher) result.push(DEFAULT_ACADEMIC_ID_FORMATS[4]);
  return result;
}

export function resolveActiveAcademicIdFormat(
  role: "student" | "teacher",
  formats: AcademicIdFormat[] = DEFAULT_ACADEMIC_ID_FORMATS,
  activeId?: string
): AcademicIdFormat {
  return (
    formats.find((f) => f.id === activeId && f.role === role) ||
    formats.find((f) => f.role === role) ||
    (role === "student"
      ? DEFAULT_ACADEMIC_ID_FORMATS[0]
      : DEFAULT_ACADEMIC_ID_FORMATS[4])
  );
}

/**
 * Renders an Academic ID pattern string into a concrete formatted ID.
 */
export function renderAcademicIdFromPattern(
  pattern: string,
  departmentCode: string,
  seqNumber: number,
  admissionYear: number = new Date().getFullYear()
): string {
  const safeYear = Number.isFinite(admissionYear) ? admissionYear : 2026;
  const yyyy = String(safeYear);
  const yy = yyyy.slice(-2);
  const dept =
    (departmentCode || "GEN")
      .toUpperCase()
      .replace(/[^A-Z0-9]/g, "")
      .slice(0, 6) || "GEN";
  const safeSeq = Math.max(0, Math.floor(seqNumber));

  const trimmed = (pattern || "{YY}-{DEPT}-{SEQ4}").trim();
  const hasSeqToken = /\{SEQ[345]?\}/i.test(trimmed);

  let rendered = trimmed
    .replace(/\{YYYY\}/gi, yyyy)
    .replace(/\{YY\}/gi, yy)
    .replace(/\{DEPT\}/gi, dept)
    .replace(/\{SEQ5\}/gi, String(safeSeq).padStart(5, "0"))
    .replace(/\{SEQ4\}/gi, String(safeSeq).padStart(4, "0"))
    .replace(/\{SEQ3\}/gi, String(safeSeq).padStart(3, "0"))
    .replace(/\{SEQ\}/gi, String(safeSeq));

  // If custom pattern omitted a sequence token, append -{SEQ4} so uniqueness is always possible
  if (!hasSeqToken) {
    rendered = `${rendered}-${String(safeSeq).padStart(4, "0")}`;
  }

  return rendered;
}
