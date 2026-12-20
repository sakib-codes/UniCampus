/**
 * UniCampus Course Advising & Pre-Registration Engine Data Layer
 */

import type {
  ClassRoutine,
  CreditMode,
  Department,
  Semester,
  Subject,
  SubjectCreditMode,
} from "@/types/admin";

export interface PrerequisiteGradeRecord {
  courseCode: string;
  gpa: number;
  letterGrade: string;
  isSubmitted?: boolean;
}

export interface PrerequisiteEvaluationResult {
  prerequisites: string[];
  prereqMet: boolean;
  missingPrerequisites: string[];
  prereqGrade?: string;
}

export function normalizeCourseCode(code: string): string {
  const collapsed = String(code ?? "")
    .trim()
    .toUpperCase()
    .replace(/\s+/g, "-")
    .replace(/-+/g, "-");
  if (!collapsed) return "";
  const match = collapsed.match(/^([A-Z]+)[-\s]*(\d+.*)$/);
  if (match) {
    return `${match[1]}-${match[2]}`;
  }
  return collapsed;
}

function deriveSectionSlug(sectionName: string): string {
  const stripped = sectionName
    .trim()
    .toLowerCase()
    .replace(/\s*\([^)]*\)\s*/g, " ")
    .trim();
  const secMatch = stripped.match(/^sec(?:tion)?[\s_-]*(.+)$/i);
  const rawToken = (secMatch ? secMatch[1] : stripped).trim();
  const slug = rawToken.replace(/[^a-z0-9]+/g, "-").replace(/^-+|-+$/g, "");
  return slug || "a";
}

export function hasPassedSubject(
  courseCode: string,
  studentGrades: ReadonlyArray<PrerequisiteGradeRecord>
): boolean {
  const target = normalizeCourseCode(courseCode);
  if (!target) return false;
  return studentGrades.some((g) => {
    if (normalizeCourseCode(g.courseCode) !== target) return false;
    if (g.isSubmitted !== true) return false;
    const letter = String(g.letterGrade || "").trim().toUpperCase();
    return Number(g.gpa) > 0 && letter !== "F";
  });
}

export function evaluatePrerequisites(
  prerequisites: ReadonlyArray<string> | undefined | null,
  studentGrades: ReadonlyArray<PrerequisiteGradeRecord> = []
): PrerequisiteEvaluationResult {
  const seen = new Set<string>();
  const cleanPrereqs: string[] = [];
  for (const raw of prerequisites ?? []) {
    if (typeof raw !== "string") continue;
    const normalized = normalizeCourseCode(raw);
    if (!normalized || seen.has(normalized)) continue;
    seen.add(normalized);
    cleanPrereqs.push(normalized);
  }

  if (cleanPrereqs.length === 0) {
    return {
      prerequisites: [],
      prereqMet: true,
      missingPrerequisites: [],
    };
  }

  const missingPrerequisites: string[] = [];
  let bestPassingGrade: { gpa: number; letterGrade: string } | null = null;

  for (const code of cleanPrereqs) {
    const passed = hasPassedSubject(code, studentGrades);
    if (!passed) {
      missingPrerequisites.push(code);
      continue;
    }
    const matchingPassing = studentGrades
      .filter(
        (g) =>
          normalizeCourseCode(g.courseCode) === code &&
          g.isSubmitted === true &&
          Number(g.gpa) > 0 &&
          String(g.letterGrade || "").trim().toUpperCase() !== "F"
      )
      .sort((a, b) => Number(b.gpa) - Number(a.gpa))[0];
    if (
      matchingPassing &&
      (!bestPassingGrade || Number(matchingPassing.gpa) > bestPassingGrade.gpa)
    ) {
      bestPassingGrade = {
        gpa: Number(matchingPassing.gpa),
        letterGrade: matchingPassing.letterGrade,
      };
    }
  }

  return {
    prerequisites: cleanPrereqs,
    prereqMet: missingPrerequisites.length === 0,
    missingPrerequisites,
    prereqGrade:
      missingPrerequisites.length === 0 ? bestPassingGrade?.letterGrade : undefined,
  };
}

export interface CourseSection {
  id: string;
  sectionName: string; // "Section A", "Section B", etc.
  instructor: string;
  instructorAvatar?: string;
  days: string[]; // ["Monday", "Wednesday"]
  timeSlot: string; // "08:30 AM - 10:00 AM"
  startMinutes: number; // minutes from midnight: e.g. 8*60 + 30 = 510
  endMinutes: number; // 10*60 = 600
  room: string;
  totalSeats: number;
  enrolledSeats: number;
}

export interface AdvisingCourse {
  code: string;
  title: string;
  credits: number;
  type: "Theory" | "Lab";
  category: "Core Requirement" | "Major Elective" | "Open Elective";
  department: string;
  creditMode: SubjectCreditMode;
  isLocked: boolean;
  isOptionalSubject?: boolean;
  prerequisites: string[]; // ["CSE-3101"]
  prereqMet: boolean;
  prereqGrade?: string; // "A"
  description: string;
  sections: CourseSection[];
}

export interface SelectedRegistrationItem {
  courseCode: string;
  sectionId: string;
  addedAt: string;
}

export interface AdvisingClash {
  courseA: string;
  sectionA: string;
  courseB: string;
  sectionB: string;
  day: string;
  timeSlot: string;
}

const DAY_FULL_NAMES = [
  "Sunday",
  "Monday",
  "Tuesday",
  "Wednesday",
  "Thursday",
  "Friday",
  "Saturday",
];

function parseTimeMinutes(hhmm: string): number {
  const clean = hhmm.trim();
  const match = clean.match(/(\d{1,2}):(\d{2})\s*(AM|PM)?/i);
  if (!match) return 600;
  let h = parseInt(match[1], 10);
  const m = parseInt(match[2], 10);
  const mer = match[3]?.toUpperCase();
  if (mer === "PM" && h < 12) h += 12;
  if (mer === "AM" && h === 12) h = 0;
  return h * 60 + m;
}

/**
 * Builds dynamic Course Advising Offerings from live Supabase subjects & routines
 */
export function matchesSemesterLoose(
  subjectSemesterId: string | undefined,
  subjectSemesterName: string | undefined,
  targetSemesterId: string | undefined,
  targetSemesterName: string | undefined
): boolean {
  const tId = (targetSemesterId || "").trim();
  const sId = (subjectSemesterId || "").trim();
  if (tId && sId && tId === sId) return true;

  const tName = (targetSemesterName || "").trim().toLowerCase();
  const sName = (subjectSemesterName || "").trim().toLowerCase();
  if (!tName || !sName) return false;
  if (tName === sName) return true;

  const tTokens = tName.split(/\s+/).filter(Boolean);
  const sTokens = sName.split(/\s+/).filter(Boolean);
  if (tTokens.length === 0 || sTokens.length === 0) return false;
  // Match "1st" <-> "1st Semester", "class 9" <-> "class 9 (science)"
  if (tTokens[0] === sTokens[0] && /\d/.test(tTokens[0])) return true;
  if (sName.startsWith(tName) || tName.startsWith(sName)) return true;
  return false;
}

export function buildLiveAdvisingOfferings(options: {
  subjects: Subject[];
  routines: ClassRoutine[];
  departments: Department[];
  semesters?: Semester[];
  departmentId?: string;
  departmentCode?: string;
  semesterId?: string;
  semesterName?: string;
  effectiveMode?: CreditMode;
  lockedCourseCodes?: readonly string[];
  approvedSubmissions?: ReadonlyArray<{
    items: SelectedRegistrationItem[];
    status: string;
  }>;
  studentGrades?: ReadonlyArray<PrerequisiteGradeRecord>;
}): AdvisingCourse[] {
  const {
    subjects,
    routines,
    departments,
    semesters = [],
    departmentId,
    departmentCode,
    semesterId,
    semesterName,
    effectiveMode,
    lockedCourseCodes,
    approvedSubmissions = [],
    studentGrades = [],
  } = options;

  if (subjects.length === 0) return [];

  const seatCounts = new Map<string, number>();
  for (const sub of approvedSubmissions) {
    if (sub.status !== "approved") continue;
    for (const item of sub.items || []) {
      const codeKey = normalizeCourseCode(item.courseCode) || item.courseCode.toUpperCase();
      const key = `${codeKey}::${item.sectionId}`;
      seatCounts.set(key, (seatCounts.get(key) ?? 0) + 1);
    }
  }

  const deptMap = new Map(departments.map((d) => [d.id, d]));
  const semMap = new Map(semesters.map((s) => [s.id, s.name]));
  const lockedSet = lockedCourseCodes
    ? new Set(
        lockedCourseCodes.map(
          (c) => normalizeCourseCode(c) || c.trim().toUpperCase()
        )
      )
    : null;

  // Filter subjects by student's department when available
  const deptSubjects = subjects.filter((s) => {
    if (!departmentId && !departmentCode) return true;
    if (departmentId && s.department_id === departmentId) return true;
    const dept = deptMap.get(s.department_id);
    if (
      departmentCode &&
      dept &&
      dept.code.toLowerCase() === departmentCode.toLowerCase()
    ) {
      return true;
    }
    return false;
  });

  const pool = deptSubjects.length > 0 ? deptSubjects : subjects;
  const semFiltered =
    semesterId || semesterName
      ? pool.filter((s) =>
          matchesSemesterLoose(
            s.semester_id,
            semMap.get(s.semester_id),
            semesterId,
            semesterName
          )
        )
      : [];

  const finalSubjects = semFiltered.length > 0 ? semFiltered : pool;

  return finalSubjects.map((sub, idx) => {
    const dept = deptMap.get(sub.department_id);
    const subCodeNorm = normalizeCourseCode(sub.code) || sub.code.trim().toUpperCase();
    const courseSlug = subCodeNorm.toLowerCase().replace(/\s+/g, "-").replace(/-+/g, "-");
    const matchingRoutines = routines.filter(
      (r) =>
        (normalizeCourseCode(r.subject_code) || r.subject_code.trim().toUpperCase()) ===
        subCodeNorm
    );

    let sections: CourseSection[] = [];
    if (matchingRoutines.length > 0) {
      const groupedBySec = new Map<string, ClassRoutine[]>();
      for (const r of matchingRoutines) {
        const secKey = r.section || "Section A";
        const arr = groupedBySec.get(secKey) || [];
        arr.push(r);
        groupedBySec.set(secKey, arr);
      }

      const usedSecIds = new Set<string>();
      sections = Array.from(groupedBySec.entries()).map(([secName, rows]) => {
        const first = rows[0];
        const days = Array.from(
          new Set(rows.map((r) => DAY_FULL_NAMES[r.day_of_week] || "Monday"))
        );
        const slug = deriveSectionSlug(secName);
        const baseSecId = `${courseSlug}-sec-${slug}`;
        let secId = baseSecId;
        let dupIndex = 2;
        while (usedSecIds.has(secId)) {
          secId = `${baseSecId}-${dupIndex}`;
          dupIndex += 1;
        }
        usedSecIds.add(secId);

        const trimmedSec = secName.trim();
        return {
          id: secId,
          sectionName: trimmedSec.toLowerCase().startsWith("sec")
            ? trimmedSec
            : `Section ${trimmedSec}`,
          instructor:
            first.teacher_name ||
            sub.assigned_teacher_name ||
            "Department Faculty",
          days,
          timeSlot: `${first.start_time} - ${first.end_time}`,
          startMinutes: parseTimeMinutes(first.start_time),
          endMinutes: parseTimeMinutes(first.end_time),
          room: first.room || "TBA",
          totalSeats: 45,
          enrolledSeats: seatCounts.get(`${subCodeNorm}::${secId}`) ?? 0,
        };
      });
    } else {
      const defaultStart = 510 + (idx % 4) * 90;
      const defaultEnd = defaultStart + (sub.type === "Lab" ? 180 : 90);
      const fmt = (mins: number) => {
        const h24 = Math.floor(mins / 60);
        const m = mins % 60;
        const mer = h24 >= 12 ? "PM" : "AM";
        const h12 = h24 % 12 === 0 ? 12 : h24 % 12;
        return `${String(h12).padStart(2, "0")}:${String(m).padStart(2, "0")} ${mer}`;
      };
      const secId = `${courseSlug}-sec-a`;
      sections = [
        {
          id: secId,
          sectionName: "Section A",
          instructor: sub.assigned_teacher_name || "Department Faculty",
          days:
            sub.type === "Lab"
              ? [DAY_FULL_NAMES[(idx + 1) % 5]]
              : [DAY_FULL_NAMES[idx % 3], DAY_FULL_NAMES[(idx + 2) % 5]],
          timeSlot: `${fmt(defaultStart)} - ${fmt(defaultEnd)}`,
          startMinutes: defaultStart,
          endMinutes: defaultEnd,
          room: sub.type === "Lab" ? `Lab ${(idx % 4) + 1}` : `Room ${301 + idx}`,
          totalSeats: 45,
          enrolledSeats: seatCounts.get(`${subCodeNorm}::${secId}`) ?? 0,
        },
      ];
    }

    const category: AdvisingCourse["category"] =
      sub.type === "Lab" || idx < 4
        ? "Core Requirement"
        : idx % 3 === 0
        ? "Open Elective"
        : "Major Elective";

    const resolvedCreditMode: SubjectCreditMode =
      effectiveMode === "open" ? "open" : sub.credit_mode ?? "closed";
    const isLocked =
      effectiveMode === "open"
        ? false
        : lockedSet
        ? lockedSet.has(subCodeNorm)
        : resolvedCreditMode === "closed";

    const prereqEval = evaluatePrerequisites(sub.prerequisites, studentGrades);

    return {
      code: sub.code,
      title: sub.title,
      credits: sub.credit,
      type: sub.type || "Theory",
      category,
      department: dept?.name || "Academic Department",
      creditMode: resolvedCreditMode,
      isLocked,
      isOptionalSubject: Boolean(sub.is_optional_subject),
      prerequisites: prereqEval.prerequisites,
      prereqMet: prereqEval.prereqMet,
      prereqGrade: prereqEval.prereqGrade,
      description: `${sub.title} (${sub.credit} Credits • ${
        sub.type || "Theory"
      }) offered by the ${dept?.name || "Department"}.`,
      sections,
    };
  });
}

export const ADVISING_OFFERINGS: AdvisingCourse[] = [];

/**
 * Detects schedule collisions between all selected sections.
 */
export function detectScheduleClashes(
  selectedItems: SelectedRegistrationItem[],
  offerings: AdvisingCourse[] = ADVISING_OFFERINGS
): AdvisingClash[] {
  const clashes: AdvisingClash[] = [];
  const sectionsList: {
    courseCode: string;
    courseTitle: string;
    section: CourseSection;
  }[] = [];

  for (const item of selectedItems) {
    const course = offerings.find((c) => c.code === item.courseCode);
    if (!course) continue;
    const section = course.sections.find((s) => s.id === item.sectionId);
    if (!section) continue;
    sectionsList.push({
      courseCode: course.code,
      courseTitle: course.title,
      section,
    });
  }

  for (let i = 0; i < sectionsList.length; i++) {
    for (let j = i + 1; j < sectionsList.length; j++) {
      const a = sectionsList[i];
      const b = sectionsList[j];

      // Check common days
      const commonDays = a.section.days.filter((d) => b.section.days.includes(d));
      if (commonDays.length === 0) continue;

      // Check time overlap: (startA < endB) && (endA > startB)
      const overlaps =
        a.section.startMinutes < b.section.endMinutes &&
        a.section.endMinutes > b.section.startMinutes;

      if (overlaps) {
        clashes.push({
          courseA: `${a.courseCode} (${a.section.sectionName})`,
          sectionA: a.section.timeSlot,
          courseB: `${b.courseCode} (${b.section.sectionName})`,
          sectionB: b.section.timeSlot,
          day: commonDays.join(" & "),
          timeSlot: `${a.section.timeSlot} vs ${b.section.timeSlot}`,
        });
      }
    }
  }

  return clashes;
}
