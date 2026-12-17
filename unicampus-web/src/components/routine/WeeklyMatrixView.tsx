"use client";

import { memo, useEffect, useMemo, useState } from "react";
import { LayoutGrid, Coffee } from "lucide-react";
import {
  ADMIN_SETTINGS_UPDATED_EVENT,
  getActiveWorkingDayFullNames,
} from "@/lib/adminSettings";
import type { ClassRoutine } from "@/types/admin";
import {
  DAYS_LIST,
  WEEKLY_TIME_GRID_SLOTS,
  WeeklyMatrixRow,
} from "./routineData";

export type WeeklyDayKey = "sun" | "mon" | "tue" | "wed" | "thu" | "fri" | "sat";

export interface WeeklyMatrixViewProps {
  selectedDay?: string;
  routines?: ClassRoutine[];
  departmentLabel?: string;
  semesterLabel?: string;
  activeDays?: string[];
}

export const DAY_INDEX_TO_KEY: Record<number, WeeklyDayKey | undefined> = {
  0: "sun",
  1: "mon",
  2: "tue",
  3: "wed",
  4: "thu",
  5: "fri",
  6: "sat",
};

function dayNameToKey(dayName: string): WeeklyDayKey {
  const short = dayName.trim().toLowerCase().slice(0, 3);
  if (short === "sun") return "sun";
  if (short === "mon") return "mon";
  if (short === "tue") return "tue";
  if (short === "wed") return "wed";
  if (short === "thu") return "thu";
  if (short === "fri") return "fri";
  return "sat";
}

const MatrixSlotCell = memo(function MatrixSlotCell({ val }: { val: string }) {
  const isLab = val.includes("(Lab)");
  const isActiveSlot = val.includes("(Active)");

  if (val === "-") {
    return (
      <td className="py-3 px-3 text-fg-subtle font-sans text-xs">—</td>
    );
  }

  return (
    <td className="py-2.5 px-3">
      <div
        className={`p-2 rounded-xl border transition-colors ${
          isActiveSlot
            ? "bg-brand-soft border-brand"
            : isLab
            ? "bg-success-light border-success/30 text-success"
            : "bg-surface-2 border-line"
        }`}
      >
        <div className="flex items-center justify-between gap-1.5">
          <span className="font-mono font-semibold text-xs text-fg">
            {val.replace(" (Active)", "").replace(" (Lab)", "")}
          </span>
          {isLab && (
            <span className="font-sans text-xs px-1.5 py-0.5 rounded bg-success-light text-success font-semibold">
              LAB
            </span>
          )}
          {isActiveSlot && (
            <span className="w-1.5 h-1.5 rounded-full bg-brand shrink-0" aria-hidden="true" />
          )}
        </div>
      </div>
    </td>
  );
});

const MatrixTableRow = memo(function MatrixTableRow({
  row,
  displayedDays,
}: {
  row: WeeklyMatrixRow;
  displayedDays: readonly string[];
}) {
  const activeDayKeys = displayedDays.map(dayNameToKey);
  const isBreakRow =
    activeDayKeys.some((key) => row[key] === "Break") ||
    row.sun === "Break" ||
    row.mon === "Break";
  if (isBreakRow) {
    return (
      <tr className="bg-warning-light/40 border-y border-warning/25">
        <td className="py-2.5 px-3 font-sans tabular-nums text-xs font-semibold text-warning whitespace-nowrap bg-warning-light/60">
          {row.time}
        </td>
        <td colSpan={displayedDays.length} className="py-2.5 px-4 text-center">
          <span className="inline-flex items-center gap-1.5 font-sans text-xs font-semibold text-warning">
            <Coffee className="w-3.5 h-3.5" aria-hidden="true" />
            Midday Recess &amp; Campus Prayer Break (All Departments)
          </span>
        </td>
      </tr>
    );
  }

  return (
    <tr className="hover:bg-surface-2/60 transition-colors">
      <td className="py-3 px-3 font-sans tabular-nums text-xs font-semibold text-fg-muted whitespace-nowrap bg-surface-2/40">
        {row.time}
      </td>
      {displayedDays.map((day) => {
        const slotKey = dayNameToKey(day);
        return <MatrixSlotCell key={day} val={row[slotKey] || "-"} />;
      })}
    </tr>
  );
});

export const WeeklyMatrixView = memo(function WeeklyMatrixView({
  selectedDay,
  routines,
  departmentLabel = "Academic Unit",
  semesterLabel = "Current Term",
  activeDays,
}: WeeklyMatrixViewProps) {
  const [settingsDays, setSettingsDays] = useState<string[]>(() =>
    getActiveWorkingDayFullNames()
  );

  useEffect(() => {
    const syncDays = () => {
      setSettingsDays(getActiveWorkingDayFullNames());
    };
    queueMicrotask(syncDays);
    window.addEventListener(ADMIN_SETTINGS_UPDATED_EVENT, syncDays);
    window.addEventListener("storage", syncDays);
    return () => {
      window.removeEventListener(ADMIN_SETTINGS_UPDATED_EVENT, syncDays);
      window.removeEventListener("storage", syncDays);
    };
  }, []);

  const displayedDays = useMemo<readonly string[]>(() => {
    if (activeDays && activeDays.length > 0) return activeDays;
    if (settingsDays.length > 0) return settingsDays;
    return DAYS_LIST;
  }, [activeDays, settingsDays]);

  const rows = useMemo<WeeklyMatrixRow[]>(() => {
    if (routines === undefined) {
      return WEEKLY_TIME_GRID_SLOTS;
    }
    if (routines.length === 0) {
      return [];
    }

    const byTime = new Map<string, WeeklyMatrixRow>();
    for (const r of routines) {
      const timeKey = `${r.start_time} – ${r.end_time}`;
      const existing = byTime.get(timeKey) || {
        time: timeKey,
        sun: "-",
        mon: "-",
        tue: "-",
        wed: "-",
        thu: "-",
        fri: "-",
        sat: "-",
      };
      const dayKey = DAY_INDEX_TO_KEY[r.day_of_week];
      if (dayKey) {
        const isLab =
          (r.room ?? "").toLowerCase().includes("lab") ||
          (r.subject_code ?? "").toLowerCase().includes("lab");
        existing[dayKey] = `${r.subject_code ?? ""}${isLab ? " (Lab)" : ""}`;
      }
      byTime.set(timeKey, existing);
    }

    return Array.from(byTime.values()).sort((a, b) => a.time.localeCompare(b.time));
  }, [routines]);

  return (
    <div className="w-full">
      <div className="w-full bg-surface border border-line rounded-2xl p-4 sm:p-5 overflow-hidden">
        <div className="flex flex-col sm:flex-row sm:items-center justify-between pb-3 border-b border-line mb-3 gap-2">
          <div className="flex items-center gap-2.5">
            <div className="p-1.5 rounded-xl bg-brand-soft text-brand border border-brand/25 shrink-0">
              <LayoutGrid className="w-4 h-4" aria-hidden="true" />
            </div>
            <div>
              <h2 className="font-sans font-semibold text-base text-fg">
                {semesterLabel} Master Timetable Grid
              </h2>
              <p className="text-xs text-fg-muted">
                Full weekly department layout • {departmentLabel}
              </p>
            </div>
          </div>
          <div className="flex items-center gap-2 text-xs font-sans flex-wrap">
            <span className="flex items-center gap-1.5 px-2.5 py-1 rounded-lg bg-brand-soft text-brand border border-brand/25 font-medium">
              <span className="w-2 h-2 rounded-full bg-brand" aria-hidden="true" />
              Theory Lecture
            </span>
            <span className="flex items-center gap-1.5 px-2.5 py-1 rounded-lg bg-success-light text-success border border-success/25 font-medium">
              <span className="w-2 h-2 rounded-full bg-success" aria-hidden="true" />
              Lab Sessional
            </span>
          </div>
        </div>

        {/* Timetable Matrix Table */}
        {rows.length === 0 ? (
          <div className="py-10 text-center text-xs text-fg-muted">
            No weekly routine slots have been published for {departmentLabel} ({semesterLabel}) yet.
          </div>
        ) : (
          <div className="w-full overflow-x-auto">
            <table className="w-full border-collapse text-left">
              <thead>
                <tr className="border-b border-line bg-surface-2">
                  <th className="py-3 px-3 font-sans text-xs font-semibold text-fg w-36 whitespace-nowrap">
                    Time Slot
                  </th>
                  {displayedDays.map((day) => (
                    <th
                      key={day}
                      className={`py-3 px-3 font-sans text-xs font-semibold whitespace-nowrap ${
                        day === selectedDay ? "text-brand bg-brand-soft/60" : "text-fg"
                      }`}
                    >
                      {day}
                    </th>
                  ))}
                </tr>
              </thead>
              <tbody className="divide-y divide-line text-xs">
                {rows.map((row) => (
                  <MatrixTableRow
                    key={row.time}
                    row={row}
                    displayedDays={displayedDays}
                  />
                ))}
              </tbody>
            </table>
          </div>
        )}
      </div>
    </div>
  );
});
