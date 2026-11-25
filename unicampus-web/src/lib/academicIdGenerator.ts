import type { Profile } from "@/types/admin";
import {
  DEFAULT_ACADEMIC_ID_FORMATS,
  readAdminSettings,
  type AcademicIdFormat,
} from "@/lib/adminSettings";

export const ACADEMIC_ID_TOKENS = [
  { token: "{YY}", label: "2-Digit Year", example: "26" },
  { token: "{YYYY}", label: "4-Digit Year", example: "2026" },
  { token: "{DEPT}", label: "Dept Code", example: "CSE" },
  { token: "{SEQ3}", label: "3-Digit Seq", example: "001" },
  { token: "{SEQ4}", label: "4-Digit Seq", example: "1001" },
  { token: "{SEQ5}", label: "5-Digit Seq", example: "01001" },
] as const;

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
  const dept = (departmentCode || "GEN")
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

export function getActiveAcademicIdFormat(
  role: "student" | "teacher",
  overrideFormats?: AcademicIdFormat[],
  overrideActiveId?: string
): AcademicIdFormat {
  const settings = readAdminSettings();
  const formats = overrideFormats ?? settings.academicIdFormats ?? DEFAULT_ACADEMIC_ID_FORMATS;
  const activeId =
    overrideActiveId ??
    (role === "student"
      ? settings.activeStudentIdFormatId
      : settings.activeTeacherIdFormatId);

  return (
    formats.find((f) => f.id === activeId && f.role === role) ||
    formats.find((f) => f.role === role) ||
    (role === "student" ? DEFAULT_ACADEMIC_ID_FORMATS[0] : DEFAULT_ACADEMIC_ID_FORMATS[4])
  );
}

/**
 * Generates an official, unique Student Academic ID using the Admin's active Student ID format.
 */
export function generateStudentAcademicId(
  departmentCode: string,
  existingProfiles: Profile[],
  admissionYear: number = 2026
): string {
  const activeFormat = getActiveAcademicIdFormat("student");
  const existingIds = new Set(
    existingProfiles
      .map((p) => p.student_id?.trim().toUpperCase())
      .filter((id): id is string => Boolean(id))
  );

  let seq =
    Math.max(1, Number(activeFormat.startSeq) || 1001) +
    existingProfiles.filter((p) => p.role === "student").length;
  let candidate = renderAcademicIdFromPattern(
    activeFormat.pattern,
    departmentCode,
    seq,
    admissionYear
  );

  while (existingIds.has(candidate.toUpperCase())) {
    seq += 1;
    candidate = renderAcademicIdFromPattern(
      activeFormat.pattern,
      departmentCode,
      seq,
      admissionYear
    );
  }
  return candidate;
}

/**
 * Generates an official, unique Faculty Academic ID using the Admin's active Teacher ID format.
 */
export function generateTeacherAcademicId(
  departmentCode: string,
  existingProfiles: Profile[],
  admissionYear: number = 2026
): string {
  const activeFormat = getActiveAcademicIdFormat("teacher");
  const existingCodes = new Set(
    existingProfiles
      .map((p) => p.teacher_code?.trim().toUpperCase())
      .filter((code): code is string => Boolean(code))
  );

  let seq =
    Math.max(1, Number(activeFormat.startSeq) || 1040) +
    existingProfiles.filter((p) => p.role === "teacher").length;
  let candidate = renderAcademicIdFromPattern(
    activeFormat.pattern,
    departmentCode,
    seq,
    admissionYear
  );

  while (existingCodes.has(candidate.toUpperCase())) {
    seq += 1;
    candidate = renderAcademicIdFromPattern(
      activeFormat.pattern,
      departmentCode,
      seq,
      admissionYear
    );
  }
  return candidate;
}
