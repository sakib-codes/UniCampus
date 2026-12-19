"use client";

import { useEffect, useState } from "react";
import { formatAcademicTerm } from "@/lib/canonicalCampus";
import { supabaseSyncBridge } from "@/lib/supabase/syncBridge";
import type { InstitutionPresetKey } from "@/types/admin";

export const ADMIN_SETTINGS_STORAGE_KEY = "unicampus_admin_settings_v1";
export const ADMIN_SETTINGS_UPDATED_EVENT = "unicampus:admin-settings-updated";

export type WeekdayShort = "Sun" | "Mon" | "Tue" | "Wed" | "Thu" | "Fri" | "Sat";

export const ALL_WEEKDAYS: readonly WeekdayShort[] = [
  "Sun",
  "Mon",
  "Tue",
  "Wed",
  "Thu",
  "Fri",
  "Sat",
] as const;

export const WEEKDAY_FULL_NAMES: Record<WeekdayShort, string> = {
  Sun: "Sunday",
  Mon: "Monday",
  Tue: "Tuesday",
  Wed: "Wednesday",
  Thu: "Thursday",
  Fri: "Friday",
  Sat: "Saturday",
};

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

export interface AdminSettingsData {
  highDensityTable: boolean;
  pushNotifications: boolean;
  sessionTimeoutMinutes: number;
  maintenanceMode: boolean;
  maintenanceReason: string;
  weeklyHolidays: WeekdayShort[];
  academicIdFormats: AcademicIdFormat[];
  activeStudentIdFormatId: string;
  activeTeacherIdFormatId: string;
  institutionName: string;
  institutionShortName: string;
  institutionTagline: string;
  institutionLogoUrl: string | null;
  institutionPreset: InstitutionPresetKey;
  activeAcademicYear: string;
}

export const DEFAULT_ADMIN_SETTINGS: AdminSettingsData = {
  highDensityTable: true,
  pushNotifications: true,
  sessionTimeoutMinutes: 45,
  maintenanceMode: false,
  maintenanceReason: "Scheduled term-end grade synchronization & maintenance",
  weeklyHolidays: ["Fri", "Sat"],
  academicIdFormats: DEFAULT_ACADEMIC_ID_FORMATS,
  activeStudentIdFormatId: "std-yy-dept-seq4",
  activeTeacherIdFormatId: "tch-fac-dept-seq4",
  institutionName: "UniCampus",
  institutionShortName: "UC",
  institutionTagline: "Unified Campus ERP",
  institutionLogoUrl: null,
  institutionPreset: "university",
  activeAcademicYear: "",
};

function normalizeActiveAcademicYear(raw: unknown): string {
  return typeof raw === "string" ? raw.trim().slice(0, 32) : "";
}

export function clampSessionTimeout(value: number): number {
  if (!Number.isFinite(value)) return DEFAULT_ADMIN_SETTINGS.sessionTimeoutMinutes;
  return Math.min(1440, Math.max(5, Math.round(value)));
}

function normalizeWeeklyHolidays(raw: unknown): WeekdayShort[] {
  if (!Array.isArray(raw)) return DEFAULT_ADMIN_SETTINGS.weeklyHolidays;
  const valid = raw.filter((d): d is WeekdayShort =>
    ALL_WEEKDAYS.includes(d as WeekdayShort)
  );
  // Guarantee at least 1 active working day
  return valid.length >= ALL_WEEKDAYS.length
    ? DEFAULT_ADMIN_SETTINGS.weeklyHolidays
    : Array.from(new Set(valid));
}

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

function normalizeActiveFormatId(
  formats: AcademicIdFormat[],
  role: "student" | "teacher",
  candidate?: string
): string {
  const roleFormats = formats.filter((f) => f.role === role);
  if (candidate && roleFormats.some((f) => f.id === candidate)) {
    return candidate;
  }
  return roleFormats[0]?.id || (role === "student" ? "std-yy-dept-seq4" : "tch-fac-dept-seq4");
}

export function readAdminSettings(): AdminSettingsData {
  if (typeof window === "undefined") {
    return DEFAULT_ADMIN_SETTINGS;
  }
  try {
    const raw = window.localStorage.getItem(ADMIN_SETTINGS_STORAGE_KEY);
    if (!raw) return DEFAULT_ADMIN_SETTINGS;
    const parsed = JSON.parse(raw) as Partial<AdminSettingsData>;
    const formats = normalizeAcademicIdFormats(parsed.academicIdFormats);
    return {
      ...DEFAULT_ADMIN_SETTINGS,
      ...parsed,
      sessionTimeoutMinutes: clampSessionTimeout(
        typeof parsed.sessionTimeoutMinutes === "number"
          ? parsed.sessionTimeoutMinutes
          : DEFAULT_ADMIN_SETTINGS.sessionTimeoutMinutes
      ),
      weeklyHolidays: normalizeWeeklyHolidays(parsed.weeklyHolidays),
      academicIdFormats: formats,
      activeStudentIdFormatId: normalizeActiveFormatId(
        formats,
        "student",
        parsed.activeStudentIdFormatId
      ),
      activeTeacherIdFormatId: normalizeActiveFormatId(
        formats,
        "teacher",
        parsed.activeTeacherIdFormatId
      ),
      activeAcademicYear: normalizeActiveAcademicYear(parsed.activeAcademicYear),
    };
  } catch {
    return DEFAULT_ADMIN_SETTINGS;
  }
}

export function getActiveWorkingDays(holidays?: WeekdayShort[]): WeekdayShort[] {
  const offDays = new Set(holidays ?? readAdminSettings().weeklyHolidays);
  return ALL_WEEKDAYS.filter((day) => !offDays.has(day));
}

export function getActiveWorkingDayFullNames(holidays?: WeekdayShort[]): string[] {
  return getActiveWorkingDays(holidays).map((d) => WEEKDAY_FULL_NAMES[d]);
}

export function applyAdminDensity(highDensityTable: boolean): void {
  if (typeof document === "undefined") return;
  document.documentElement.setAttribute(
    "data-density",
    highDensityTable ? "compact" : "comfortable"
  );
}

export function syncAdminDensityFromStorage(): void {
  const settings = readAdminSettings();
  applyAdminDensity(settings.highDensityTable);
}

export function saveAdminSettings(
  settings: AdminSettingsData,
  actorName?: string
): AdminSettingsData {
  const formats = normalizeAcademicIdFormats(settings.academicIdFormats);
  const normalized: AdminSettingsData = {
    ...DEFAULT_ADMIN_SETTINGS,
    ...settings,
    sessionTimeoutMinutes: clampSessionTimeout(settings.sessionTimeoutMinutes),
    weeklyHolidays: normalizeWeeklyHolidays(settings.weeklyHolidays),
    academicIdFormats: formats,
    activeStudentIdFormatId: normalizeActiveFormatId(
      formats,
      "student",
      settings.activeStudentIdFormatId
    ),
    activeTeacherIdFormatId: normalizeActiveFormatId(
      formats,
      "teacher",
      settings.activeTeacherIdFormatId
    ),
    activeAcademicYear: normalizeActiveAcademicYear(settings.activeAcademicYear),
  };
  if (typeof window !== "undefined") {
    try {
      window.localStorage.setItem(
        ADMIN_SETTINGS_STORAGE_KEY,
        JSON.stringify(normalized)
      );
    } catch {
      // ignore storage quota errors
    }
    applyAdminDensity(normalized.highDensityTable);
    window.dispatchEvent(new Event(ADMIN_SETTINGS_UPDATED_EVENT));
  }
  if (supabaseSyncBridge.isLive()) {
    void supabaseSyncBridge.upsertSystemSettings(normalized, actorName);
  }
  return normalized;
}

export async function hydrateAdminSettingsFromSupabase(): Promise<AdminSettingsData> {
  const local = readAdminSettings();
  if (typeof window === "undefined" || !supabaseSyncBridge.isLive()) {
    return local;
  }
  const remote = await supabaseSyncBridge.fetchSystemSettings(() => null);
  if (!remote) return local;
  const formats = normalizeAcademicIdFormats(
    (remote as Partial<AdminSettingsData>).academicIdFormats ?? local.academicIdFormats
  );
  const merged: AdminSettingsData = {
    ...DEFAULT_ADMIN_SETTINGS,
    ...local,
    ...remote,
    institutionName:
      remote.institutionName?.trim() ||
      local.institutionName ||
      DEFAULT_ADMIN_SETTINGS.institutionName,
    institutionShortName:
      remote.institutionShortName?.trim() ||
      local.institutionShortName ||
      DEFAULT_ADMIN_SETTINGS.institutionShortName,
    institutionTagline:
      remote.institutionTagline?.trim() ||
      local.institutionTagline ||
      DEFAULT_ADMIN_SETTINGS.institutionTagline,
    institutionLogoUrl:
      remote.institutionLogoUrl !== undefined
        ? remote.institutionLogoUrl
        : local.institutionLogoUrl,
    institutionPreset:
      (remote.institutionPreset as InstitutionPresetKey | undefined) ||
      local.institutionPreset ||
      DEFAULT_ADMIN_SETTINGS.institutionPreset,
    sessionTimeoutMinutes: clampSessionTimeout(remote.sessionTimeoutMinutes),
    weeklyHolidays: normalizeWeeklyHolidays(remote.weeklyHolidays),
    academicIdFormats: formats,
    activeStudentIdFormatId: normalizeActiveFormatId(
      formats,
      "student",
      (remote as Partial<AdminSettingsData>).activeStudentIdFormatId ??
        local.activeStudentIdFormatId
    ),
    activeTeacherIdFormatId: normalizeActiveFormatId(
      formats,
      "teacher",
      (remote as Partial<AdminSettingsData>).activeTeacherIdFormatId ??
        local.activeTeacherIdFormatId
    ),
    activeAcademicYear: normalizeActiveAcademicYear(
      (remote as Partial<AdminSettingsData>).activeAcademicYear ??
        local.activeAcademicYear
    ),
  };
  try {
    window.localStorage.setItem(
      ADMIN_SETTINGS_STORAGE_KEY,
      JSON.stringify(merged)
    );
  } catch {
    // ignore storage errors
  }
  applyAdminDensity(merged.highDensityTable);
  window.dispatchEvent(new Event(ADMIN_SETTINGS_UPDATED_EVENT));
  return merged;
}

export function isMaintenanceLockdownActive(role?: string | null): boolean {
  if (role === "admin") return false;
  return readAdminSettings().maintenanceMode;
}

export function getMaintenanceLockdownReason(): string {
  return (
    readAdminSettings().maintenanceReason?.trim() ||
    "Campus Maintenance Lockdown is active. Write actions are disabled for non-administrators."
  );
}

export function useMaintenanceLockdown(role?: string | null): {
  isLocked: boolean;
  reason: string;
} {
  const [state, setState] = useState<{ isLocked: boolean; reason: string }>({
    isLocked: false,
    reason: DEFAULT_ADMIN_SETTINGS.maintenanceReason,
  });

  useEffect(() => {
    const sync = () => {
      setState({
        isLocked: isMaintenanceLockdownActive(role),
        reason: getMaintenanceLockdownReason(),
      });
    };

    queueMicrotask(sync);
    window.addEventListener(ADMIN_SETTINGS_UPDATED_EVENT, sync);
    window.addEventListener("storage", sync);
    return () => {
      window.removeEventListener(ADMIN_SETTINGS_UPDATED_EVENT, sync);
      window.removeEventListener("storage", sync);
    };
  }, [role]);

  return state;
}

export function getActiveAcademicTerm(settings?: AdminSettingsData): string {
  const year = (settings ?? readAdminSettings()).activeAcademicYear;
  return formatAcademicTerm(year);
}

export function useActiveAcademicTerm(): string {
  const [term, setTerm] = useState<string>(() => formatAcademicTerm());

  useEffect(() => {
    const sync = () => {
      setTerm(getActiveAcademicTerm());
    };
    queueMicrotask(sync);
    window.addEventListener(ADMIN_SETTINGS_UPDATED_EVENT, sync);
    window.addEventListener("storage", sync);
    return () => {
      window.removeEventListener(ADMIN_SETTINGS_UPDATED_EVENT, sync);
      window.removeEventListener("storage", sync);
    };
  }, []);

  return term;
}
