import { FileText, ExternalLink, Video, FolderOpen } from "lucide-react";

export type ScheduleSlot = {
  id: string;
  startTime: string;
  endTime: string;
  isBreak?: boolean;
  breakLabel?: string;
  breakDuration?: string;
  breakLocation?: string;
  courseCode?: string;
  courseTitle?: string;
  status?: "completed" | "active" | "upcoming";
  statusText?: string;
  instructorName?: string;
  instructorAvatar?: string;
  room?: string;
  metaTopic?: string;
  isLab?: boolean;
  labHours?: string;
  meetingUrl?: string | null;
  primaryAction?: {
    label: string;
    icon: typeof Video | typeof ExternalLink;
    href?: string;
  };
  secondaryAction?: {
    label: string;
    icon: typeof FileText | typeof FolderOpen;
    href?: string;
  };
};

export function sanitizeHttpUrl(raw?: string | null): string | null {
  if (!raw || typeof raw !== "string") return null;
  const trimmed = raw.trim();
  if (!trimmed) return null;
  try {
    const parsed = new URL(trimmed);
    if (parsed.protocol === "http:" || parsed.protocol === "https:") {
      return parsed.toString();
    }
    return null;
  } catch {
    return null;
  }
}

export function resolveClassroomLink(
  courseCode?: string,
  meetingUrl?: string | null
): { href: string; isExternal: boolean } {
  const safeUrl = sanitizeHttpUrl(meetingUrl);
  if (safeUrl) {
    return { href: safeUrl, isExternal: true };
  }
  const code = courseCode?.trim();
  return {
    href: code ? `/materials?course=${encodeURIComponent(code)}` : "/materials",
    isExternal: false,
  };
}

export type WeeklyMatrixRow = {
  time: string;
  sun?: string;
  mon: string;
  tue: string;
  wed: string;
  thu: string;
  fri: string;
  sat: string;
};

export const WEEKLY_ROUTINE_DATA: Record<string, ScheduleSlot[]> = {
  Sunday: [],
  Monday: [],
  Tuesday: [],
  Wednesday: [],
  Thursday: [],
  Friday: [],
  Saturday: [],
};

export const DAYS_LIST = [
  "Sunday",
  "Monday",
  "Tuesday",
  "Wednesday",
  "Thursday",
  "Friday",
  "Saturday",
] as const;

export const WEEKLY_TIME_GRID_SLOTS: WeeklyMatrixRow[] = [];
