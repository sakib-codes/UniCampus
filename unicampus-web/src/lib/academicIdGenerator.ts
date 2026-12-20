import type { Profile } from "@/types/admin";
import {
  DEFAULT_ACADEMIC_ID_FORMATS,
  renderAcademicIdFromPattern,
  resolveActiveAcademicIdFormat,
  type AcademicIdFormat,
} from "@/lib/academicIdFormats";
import { readAdminSettings } from "@/lib/adminSettings";

export { renderAcademicIdFromPattern };

export const ACADEMIC_ID_TOKENS = [
  { token: "{YY}", label: "2-Digit Year", example: "26" },
  { token: "{YYYY}", label: "4-Digit Year", example: "2026" },
  { token: "{DEPT}", label: "Dept Code", example: "CSE" },
  { token: "{SEQ3}", label: "3-Digit Seq", example: "001" },
  { token: "{SEQ4}", label: "4-Digit Seq", example: "1001" },
  { token: "{SEQ5}", label: "5-Digit Seq", example: "01001" },
] as const;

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

  return resolveActiveAcademicIdFormat(role, formats, activeId);
}

/**
 * Generates an official, unique Student Academic ID using the Admin's active Student ID format.
 */
export function generateStudentAcademicId(
  departmentCode: string,
  existingProfiles: Profile[],
  admissionYear: number = new Date().getFullYear()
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
  admissionYear: number = new Date().getFullYear()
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
