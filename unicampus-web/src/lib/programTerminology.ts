import type {
  AcademicProgram,
  InstitutionPresetKey,
  ProgramTerminology,
  ProgramTierCategory,
} from "@/types/admin";
import {
  COLLEGE_TERMINOLOGY,
  SCHOOL_TERMINOLOGY,
  UNIVERSITY_TERMINOLOGY,
} from "@/lib/academicPrograms";

export const MIXED_CAMPUS_TERMINOLOGY: ProgramTerminology = {
  termLabel: "Class / Semester",
  termLabelPlural: "Classes & Semesters",
  unitLabel: "Group / Department",
  unitLabelPlural: "Classes, Groups & Departments",
  facultyLabel: "Teacher / Faculty",
  facultyLabelPlural: "Teachers & Faculty",
  studentIdLabel: "ID / Roll No.",
  courseLabel: "Subject / Course",
  courseLabelPlural: "Subjects & Courses",
  gpaLabel: "GPA / CGPA",
  advisingClosedLabel: "My Courses",
};

export interface InstitutionBranding {
  name: string;
  shortName: string;
  tagline: string;
  logoUrl: string | null;
  preset: InstitutionPresetKey;
}

export const DEFAULT_INSTITUTION_BRANDING: InstitutionBranding = {
  name: "UniCampus",
  shortName: "UC",
  tagline: "Unified Campus ERP",
  logoUrl: null,
  preset: "university",
};

export function isSchoolOrCollegeTier(tier?: ProgramTierCategory | null): boolean {
  return tier === "primary" || tier === "secondary" || tier === "higher_secondary";
}

export function isUniversityTier(tier?: ProgramTierCategory | null): boolean {
  return tier === "undergraduate" || tier === "postgraduate";
}

/**
 * Resolves terminology for a specific user's program (used in Student/Teacher portals).
 */
export function resolveProgramTerminology(
  program?: AcademicProgram | null
): ProgramTerminology {
  if (!program) return UNIVERSITY_TERMINOLOGY;
  if (program.terminology) {
    return {
      ...UNIVERSITY_TERMINOLOGY,
      ...program.terminology,
    };
  }
  if (program.tier_category === "higher_secondary") return COLLEGE_TERMINOLOGY;
  if (isSchoolOrCollegeTier(program.tier_category)) return SCHOOL_TERMINOLOGY;
  return UNIVERSITY_TERMINOLOGY;
}

/**
 * Resolves institution-wide terminology based on the currently enabled programs
 * (used in Admin portal headers, public registration, and shared navigation).
 */
export function resolveInstitutionTerminology(
  enabledPrograms: readonly AcademicProgram[]
): ProgramTerminology {
  const active = enabledPrograms.filter((p) => p.is_enabled);
  if (active.length === 0) return UNIVERSITY_TERMINOLOGY;
  if (active.length === 1) return resolveProgramTerminology(active[0]);

  const allSchoolOrCollege = active.every((p) => isSchoolOrCollegeTier(p.tier_category));
  if (allSchoolOrCollege) {
    const onlyHsc = active.every((p) => p.tier_category === "higher_secondary");
    return onlyHsc ? COLLEGE_TERMINOLOGY : SCHOOL_TERMINOLOGY;
  }

  const allUniversity = active.every((p) => isUniversityTier(p.tier_category));
  if (allUniversity) {
    return UNIVERSITY_TERMINOLOGY;
  }

  return MIXED_CAMPUS_TERMINOLOGY;
}

/**
 * Resolves adaptive Student navigation labels (e.g. Advising vs My Subjects / My Courses,
 * Faculty vs Teachers).
 */
export function getStudentNavLabels(options: {
  program?: AcademicProgram | null;
  advisingEnabled: boolean;
}): {
  advisingLabel: string;
  facultyLabel: string;
  coursesLabel: string;
} {
  const terms = resolveProgramTerminology(options.program);
  return {
    advisingLabel: options.advisingEnabled
      ? "Course Advising"
      : terms.advisingClosedLabel || (isSchoolOrCollegeTier(options.program?.tier_category) ? "My Subjects" : "My Courses"),
    facultyLabel: terms.facultyLabelPlural,
    coursesLabel: terms.courseLabelPlural,
  };
}

/**
 * Extracts normalized white-label institution branding from AdminSettingsData or partial config.
 */
export function getInstitutionBranding(settings?: {
  institutionName?: string | null;
  institutionShortName?: string | null;
  institutionTagline?: string | null;
  institutionLogoUrl?: string | null;
  institutionPreset?: InstitutionPresetKey | null;
} | null): InstitutionBranding {
  const name = settings?.institutionName?.trim() || DEFAULT_INSTITUTION_BRANDING.name;
  const shortName =
    settings?.institutionShortName?.trim() ||
    name
      .split(/\s+/)
      .filter(Boolean)
      .slice(0, 3)
      .map((w) => w[0]?.toUpperCase() || "")
      .join("") ||
    DEFAULT_INSTITUTION_BRANDING.shortName;
  const tagline =
    settings?.institutionTagline?.trim() || DEFAULT_INSTITUTION_BRANDING.tagline;
  const logoUrl = settings?.institutionLogoUrl?.trim() || null;
  const preset = settings?.institutionPreset || DEFAULT_INSTITUTION_BRANDING.preset;

  return {
    name,
    shortName,
    tagline,
    logoUrl,
    preset,
  };
}
