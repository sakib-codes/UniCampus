import { CANONICAL_TIME_SLOTS } from "@/lib/canonicalCampus";

export type DeptType = "cse" | "eee" | "bba" | "pharm" | "eng" | "lab";
export type BuildingType = "all" | "bldg-1" | "bldg-2" | "lab";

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
