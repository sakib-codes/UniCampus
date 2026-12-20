/**
 * UniCampus Canonical Campus Data & Identity Layer
 *
 * Pure, framework-agnostic single source of truth shared across Student,
 * Teacher, and Admin portals as well as mock/service layers.
 */

import { calculateGradeByScale } from "./gradingEngine";

export const DEFAULT_ACADEMIC_YEAR = String(new Date().getFullYear());

export function formatAcademicTerm(yearOverride?: string | null): string {
  const trimmed = (yearOverride ?? "").trim();
  if (!trimmed) return `Academic Year ${new Date().getFullYear()}`;
  if (/^academic\s+year\b/i.test(trimmed)) return trimmed;
  return `Academic Year ${trimmed}`;
}

export const ACTIVE_TERM = formatAcademicTerm();

export const MIN_PROGRAM_SEMESTERS = 2 as const;
export const MAX_PROGRAM_SEMESTERS = 12 as const;
export const DEFAULT_PROGRAM_SEMESTERS = 8 as const;

export const ALL_ORDINAL_SEMESTERS = [
  "1st Semester",
  "2nd Semester",
  "3rd Semester",
  "4th Semester",
  "5th Semester",
  "6th Semester",
  "7th Semester",
  "8th Semester",
  "9th Semester",
  "10th Semester",
  "11th Semester",
  "12th Semester",
] as const;

export const ALL_SCHOOL_CLASS_TERMS = [
  "Play",
  "Nursery",
  "KG",
  "Class 1",
  "Class 2",
  "Class 3",
  "Class 4",
  "Class 5",
  "Class 6",
  "Class 7",
  "Class 8",
  "Class 9",
  "Class 10",
] as const;

export const ALL_HSC_TERMS = ["HSC 1st Year", "HSC 2nd Year"] as const;

export type CanonicalOrdinalSemester = (typeof ALL_ORDINAL_SEMESTERS)[number];

export function isOrdinalSemester(term: string): term is CanonicalOrdinalSemester {
  return ALL_ORDINAL_SEMESTERS.includes(term as CanonicalOrdinalSemester);
}

export function clampProgramSemesters(count?: number | null): number {
  if (typeof count !== "number" || !Number.isFinite(count)) {
    return DEFAULT_PROGRAM_SEMESTERS;
  }
  return Math.min(MAX_PROGRAM_SEMESTERS, Math.max(MIN_PROGRAM_SEMESTERS, Math.round(count)));
}

export function getOrdinalSemesterName(index: number): CanonicalOrdinalSemester {
  const clamped = Math.min(MAX_PROGRAM_SEMESTERS, Math.max(1, Math.round(index)));
  return ALL_ORDINAL_SEMESTERS[clamped - 1];
}

export function getSemestersForCount(count?: number | null): CanonicalOrdinalSemester[] {
  return ALL_ORDINAL_SEMESTERS.slice(0, clampProgramSemesters(count));
}

export function getSemesterIndex(
  semester: string,
  termLabels?: readonly string[]
): number {
  const trimmed = semester.trim();
  if (termLabels && termLabels.length > 0) {
    const labelIdx = termLabels.findIndex(
      (label) => label.toLowerCase() === trimmed.toLowerCase()
    );
    if (labelIdx >= 0) return Math.min(20, labelIdx + 1);
  }
  const exactIdx = ALL_ORDINAL_SEMESTERS.indexOf(trimmed as CanonicalOrdinalSemester);
  if (exactIdx >= 0) return exactIdx + 1;

  const schoolIdx = ALL_SCHOOL_CLASS_TERMS.findIndex(
    (label) => label.toLowerCase() === trimmed.toLowerCase()
  );
  if (schoolIdx >= 0) return schoolIdx + 1;

  const hscIdx = ALL_HSC_TERMS.findIndex(
    (label) => label.toLowerCase() === trimmed.toLowerCase()
  );
  if (hscIdx >= 0) return hscIdx + 1;

  const numMatch = trimmed.match(/(\d+)/);
  if (numMatch) {
    const parsed = parseInt(numMatch[1], 10);
    if (parsed >= 1 && parsed <= 20) return parsed;
  }
  return 1;
}

const YEAR_LABELS = [
  "1st Year",
  "2nd Year",
  "3rd Year",
  "4th Year",
  "5th Year",
  "6th Year",
] as const;

export function getAcademicYearsForCount(count?: number | null): {
  year: number;
  label: string;
  semesters: CanonicalOrdinalSemester[];
}[] {
  const sems = getSemestersForCount(count);
  const groups: { year: number; label: string; semesters: CanonicalOrdinalSemester[] }[] = [];
  for (let i = 0; i < sems.length; i += 2) {
    const yearNum = Math.floor(i / 2) + 1;
    groups.push({
      year: yearNum,
      label: YEAR_LABELS[yearNum - 1] ?? `${yearNum}th Year`,
      semesters: sems.slice(i, i + 2),
    });
  }
  return groups;
}

export function formatProgramDuration(count?: number | null): string {
  const n = clampProgramSemesters(count);
  if (n % 2 === 0) {
    const years = n / 2;
    return `${years}-Year / ${n}-Semester`;
  }
  return `${n}-Semester Program`;
}

export const ACADEMIC_YEARS = [
  { year: 1, label: "1st Year", semesters: ["1st Semester", "2nd Semester"] as const },
  { year: 2, label: "2nd Year", semesters: ["3rd Semester", "4th Semester"] as const },
  { year: 3, label: "3rd Year", semesters: ["5th Semester", "6th Semester"] as const },
  { year: 4, label: "4th Year", semesters: ["7th Semester", "8th Semester"] as const },
] as const;

export function getAcademicYearForSemester(semester: string): string {
  const trimmed = semester.trim();
  if (!isOrdinalSemester(trimmed)) {
    if (trimmed.toLowerCase().includes("hsc 1st")) return "Class 11";
    if (trimmed.toLowerCase().includes("hsc 2nd")) return "Class 12";
    return trimmed;
  }
  const idx = getSemesterIndex(trimmed);
  const yearNum = Math.ceil(idx / 2);
  return YEAR_LABELS[yearNum - 1] ?? `${yearNum}th Year`;
}

export function formatYearSemester(semester: string): string {
  const trimmed = semester.trim();
  if (!isOrdinalSemester(trimmed)) {
    return trimmed;
  }
  return `${getAcademicYearForSemester(trimmed)} • ${trimmed}`;
}

export const CANONICAL_STUDENT = {
  id: "",
  name: "",
  studentId: "",
  batch: "",
  semester: "",
  semesterId: "",
  departmentId: "",
  departmentCode: "",
  departmentName: "",
  cgpa: 0,
  rank: 0,
  email: "",
  phone: "",
  emergencyPhone: "",
  credits: {
    completed: 0,
    active: 0,
    remaining: 0,
    total: 0,
    majorCore: { done: 0, total: 0 },
    generalElectives: { done: 0, total: 0 },
    mathScience: { done: 0, total: 0 },
  },
} as const;

export const CANONICAL_FACULTY = {
  id: "",
  facultyPageId: "",
  name: "",
  facultyCode: "",
  designation: "",
  departmentCode: "",
  departmentName: "",
  office: "",
  email: "",
  phone: "",
  officeHours: "",
  courses: [] as readonly string[],
} as const;

export const CANONICAL_CSE_HOD = {
  id: "",
  facultyPageId: "",
  facultyCode: "",
  name: "",
  designation: "",
  departmentId: "",
  departmentCode: "",
  departmentName: "",
  office: "",
  email: "",
  phone: "",
} as const;

export const CAMPUS_METRICS = {
  totalUsers: 0,
  students: 0,
  faculty: 0,
  admins: 0,
  departmentsCount: 0,
} as const;

export interface CanonicalDepartment {
  id: string;
  code: string;
  name: string;
  students: number;
  faculty: number;
  courses: number;
  hodId: string;
  hodName: string;
  deptAdminId: string | null;
  deptAdminName: string;
  deptAdminEmail: string | null;
  facultyGroup: string;
  color: string;
}

export const CANONICAL_DEPARTMENTS: readonly CanonicalDepartment[] = [];

export interface CanonicalCourse {
  code: string;
  title: string;
  credit: number;
  type: "Theory" | "Lab";
  semester: string;
  instructor: string;
}

export const CANONICAL_COURSES: Record<string, CanonicalCourse> = {};

export const CANONICAL_COURSES_LIST: readonly CanonicalCourse[] = [];

export const CANONICAL_ROSTER_NAMES: readonly string[] = [];

export const CANONICAL_ROSTER: readonly { studentId: string; name: string }[] = [];

export const DEFAULT_CLASS_SLOT_MINUTES = 45;

export interface CampusTimeSlot {
  label: string;
  sub: string;
  startTime: string;
  endTime: string;
  startMinutes: number;
  endMinutes: number;
  durationMinutes: number;
  isBreak?: boolean;
}

export function clampClassSlotDuration(minutes: number): number {
  if (!Number.isFinite(minutes)) return DEFAULT_CLASS_SLOT_MINUTES;
  return Math.min(180, Math.max(20, Math.round(minutes)));
}

export function formatMinutesTo12Hour(totalMinutes: number): string {
  const normalized = ((Math.round(totalMinutes) % 1440) + 1440) % 1440;
  const h24 = Math.floor(normalized / 60);
  const mins = normalized % 60;
  const mer = h24 >= 12 ? "PM" : "AM";
  const h12 = h24 % 12 === 0 ? 12 : h24 % 12;
  return `${String(h12).padStart(2, "0")}:${String(mins).padStart(2, "0")} ${mer}`;
}

function formatMinutesToCompact(totalMinutes: number): string {
  const normalized = ((Math.round(totalMinutes) % 1440) + 1440) % 1440;
  const h24 = Math.floor(normalized / 60);
  const mins = normalized % 60;
  const h12 = h24 % 12 === 0 ? 12 : h24 % 12;
  return `${String(h12).padStart(2, "0")}:${String(mins).padStart(2, "0")}`;
}

/**
 * Generates campus schedule slots starting at 08:30 AM using the configured single-class duration.
 * Includes a Midday Recess window starting at/after 01:00 PM.
 * Theory classes span 1 slot (duration), Lab classes span 2 consecutive non-break slots (2 × duration).
 */
export function generateCampusTimeSlots(
  slotDurationMinutes: number = DEFAULT_CLASS_SLOT_MINUTES
): CampusTimeSlot[] {
  const duration = clampClassSlotDuration(slotDurationMinutes);
  const dayStart = 8 * 60 + 30; // 08:30 AM
  const dayEnd = 17 * 60; // 05:00 PM
  const middayTarget = 13 * 60; // 01:00 PM
  const slots: CampusTimeSlot[] = [];

  let cursor = dayStart;
  let slotNumber = 1;
  let breakInserted = false;

  while (cursor + duration <= dayEnd && slots.length < 24) {
    if (!breakInserted && cursor >= middayTarget) {
      const breakEnd = cursor + duration;
      slots.push({
        label: `${formatMinutesToCompact(cursor)}–${formatMinutesToCompact(breakEnd)}`,
        sub: `Recess • ${duration}m`,
        startTime: formatMinutesTo12Hour(cursor),
        endTime: formatMinutesTo12Hour(breakEnd),
        startMinutes: cursor,
        endMinutes: breakEnd,
        durationMinutes: duration,
        isBreak: true,
      });
      cursor = breakEnd;
      breakInserted = true;
      continue;
    }

    const end = cursor + duration;
    slots.push({
      label: `${formatMinutesToCompact(cursor)}–${formatMinutesToCompact(end)}`,
      sub: `Slot ${slotNumber} • ${duration}m`,
      startTime: formatMinutesTo12Hour(cursor),
      endTime: formatMinutesTo12Hour(end),
      startMinutes: cursor,
      endMinutes: end,
      durationMinutes: duration,
    });
    slotNumber += 1;
    cursor = end;
  }

  return slots;
}

export const CANONICAL_TIME_SLOTS: readonly string[] = generateCampusTimeSlots(
  DEFAULT_CLASS_SLOT_MINUTES
).map((s) => s.label);

export const GRADE_WEIGHTS = {
  attendance: 10,
  quiz1: 10,
  midterm: 25,
  lab: 15,
  finalExam: 40,
} as const;

export function calculateGrade(total: number): {
  letterGrade: string;
  gpa: number;
} {
  const res = calculateGradeByScale(total, "cgpa_4");
  return { letterGrade: res.letterGrade, gpa: res.gpa };
}
