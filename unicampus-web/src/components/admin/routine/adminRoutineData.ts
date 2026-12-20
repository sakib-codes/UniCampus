import { CANONICAL_TIME_SLOTS } from "@/lib/canonicalCampus";
import type { Department, Profile, Subject } from "@/types/admin";

export type DeptType = "cse" | "eee" | "bba" | "pharm" | "eng" | "lab";
export type BuildingType = "all" | "bldg-1" | "bldg-2" | "lab";

export function resolveSlotDepartment(
  row: {
    department_id?: string | null;
    department_name?: string | null;
    subject_code?: string | null;
    teacher_id?: string | null;
    teacher_name?: string | null;
  },
  depts: Department[],
  subs: Subject[],
  teachers: Profile[]
): Department | null {
  const rawDeptId = (row.department_id || "").trim();
  if (rawDeptId) {
    const byId = depts.find((d) => d.id === rawDeptId);
    if (byId) return byId;
  }

  const rawDeptName = (row.department_name || "").trim().toLowerCase();
  if (rawDeptName) {
    const byNameOrCode = depts.find(
      (d) =>
        d.name.trim().toLowerCase() === rawDeptName ||
        d.code.trim().toLowerCase() === rawDeptName
    );
    if (byNameOrCode) return byNameOrCode;
  }

  const normCode = (row.subject_code || "").trim().toUpperCase();
  if (normCode) {
    const subMatch = subs.find((s) => s.code.trim().toUpperCase() === normCode);
    if (subMatch?.department_id) {
      const bySubDept = depts.find((d) => d.id === subMatch.department_id);
      if (bySubDept) return bySubDept;
    }
  }

  const rawTeacherId = (row.teacher_id || "").trim();
  const rawTeacherName = (row.teacher_name || "").trim().toLowerCase();
  const teacherMatch =
    (rawTeacherId ? teachers.find((t) => t.id === rawTeacherId) : undefined) ||
    (rawTeacherName
      ? teachers.find((t) => t.full_name.trim().toLowerCase() === rawTeacherName)
      : undefined);
  if (teacherMatch?.department_id) {
    const byTeacherDept = depts.find((d) => d.id === teacherMatch.department_id);
    if (byTeacherDept) return byTeacherDept;
  }

  return null;
}

export function computeWeekInfo(weekOffset = 0, referenceDate = new Date()): {
  sunday: Date;
  rangeLabel: string;
  dayShortDates: Record<string, string>;
  dayIsoDates: Record<string, string>;
  dayFullLabels: Record<string, string>;
} {
  const shortDays = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"];
  const fullDays = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"];
  const base = new Date(
    referenceDate.getFullYear(),
    referenceDate.getMonth(),
    referenceDate.getDate()
  );
  const sunday = new Date(base);
  sunday.setDate(base.getDate() - base.getDay() + weekOffset * 7);
  const saturday = new Date(sunday);
  saturday.setDate(sunday.getDate() + 6);

  const fmtMonthDay = (d: Date) =>
    d.toLocaleDateString("en-US", { month: "short", day: "numeric" });
  const rangeLabel = `${fmtMonthDay(sunday)} – ${fmtMonthDay(saturday)}, ${saturday.getFullYear()}`;

  const dayShortDates: Record<string, string> = {};
  const dayIsoDates: Record<string, string> = {};
  const dayFullLabels: Record<string, string> = {};

  for (let i = 0; i < 7; i += 1) {
    const d = new Date(sunday);
    d.setDate(sunday.getDate() + i);
    const yyyy = d.getFullYear();
    const mm = String(d.getMonth() + 1).padStart(2, "0");
    const dd = String(d.getDate()).padStart(2, "0");
    const iso = `${yyyy}-${mm}-${dd}`;
    const shortFmt = fmtMonthDay(d);
    const fullFmt = d.toLocaleDateString("en-US", {
      weekday: "long",
      month: "short",
      day: "numeric",
      year: "numeric",
    });
    dayShortDates[shortDays[i]] = shortFmt;
    dayShortDates[fullDays[i]] = shortFmt;
    dayIsoDates[shortDays[i]] = iso;
    dayIsoDates[fullDays[i]] = iso;
    dayFullLabels[shortDays[i]] = fullFmt;
    dayFullLabels[fullDays[i]] = fullFmt;
  }

  return { sunday, rangeLabel, dayShortDates, dayIsoDates, dayFullLabels };
}

export interface SlotData {
  id: string;
  room: string;
  roomCapacity: number;
  roomType: string;
  slotIndex: number;
  slotSpan?: number;
  day: string;
  timeRange: string;
  courseCode: string;
  courseName: string;
  section: string;
  instructor: string;
  instructorDept: string;
  initials: string;
  enrolled: number;
  deptType: DeptType;
  departmentCode?: string;
  conflictFree: boolean;
  meetingUrl?: string;
}

export const COURSE_OPTIONS: {
  code: string;
  title: string;
  instructor: string;
  instructorDept: string;
  initials: string;
  deptType: DeptType;
}[] = [];

export const INITIAL_SLOTS: SlotData[] = [];

export const TIME_SLOTS = [
  { label: CANONICAL_TIME_SLOTS[0], sub: "Slot 1 • 90m" },
  { label: CANONICAL_TIME_SLOTS[1], sub: "Slot 2 • 90m" },
  { label: CANONICAL_TIME_SLOTS[2], sub: "Slot 3 • Midday", isBreak: true },
  { label: CANONICAL_TIME_SLOTS[3], sub: "Slot 4 • 90m" },
  { label: CANONICAL_TIME_SLOTS[4], sub: "Slot 5 • 120m" },
  { label: "04:45–06:00", sub: "Slot 6 • 75m" },
];

export const ROOMS = [
  { id: "r101", name: "Room 101", capacity: 60, util: "90%", type: "Auditorium Tier", building: "bldg-1" as const },
  { id: "r102", name: "Room 102", capacity: 60, util: "80%", type: "Multimedia Enabled", building: "bldg-1" as const },
  { id: "r402", name: "Room 402", capacity: 50, util: "90%", type: "Interactive Board", building: "bldg-2" as const },
  { id: "l4a", name: "Lab 4A", capacity: 40, util: "95%", type: "Computing Lab", isLab: true, building: "lab" as const },
  { id: "l4b", name: "Lab 4B", capacity: 40, util: "Maint", type: "Network Sim Lab", isLab: true, building: "lab" as const },
];

export type RoomItem = (typeof ROOMS)[number];
