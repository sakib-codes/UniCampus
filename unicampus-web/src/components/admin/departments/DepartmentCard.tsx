"use client";

import React from "react";
import {
  Users,
  BookOpen,
  Settings,
  UserCog,
  Lock,
  Unlock,
  Layers,
} from "lucide-react";
import type { DepartmentData } from "./departmentsData";
import { clampProgramSemesters } from "@/lib/canonicalCampus";

interface DepartmentCardProps {
  dept: DepartmentData;
  isSuperAdmin?: boolean;
  onSelectRoster: (dept: DepartmentData) => void;
  onSelectCurriculum: (dept: DepartmentData) => void;
  onSelectSections?: (dept: DepartmentData) => void;
  onSelectSettings: (dept: DepartmentData) => void;
  onAssignHod?: (dept: DepartmentData) => void;
}

function getCreditPillMeta(mode?: DepartmentData["effectiveCreditMode"]) {
  if (mode === "open") {
    return {
      label: "Open Credit",
      icon: Unlock,
      className: "bg-success-light text-success border-success/30",
    };
  }
  if (mode === "hybrid") {
    return {
      label: "Hybrid",
      icon: Layers,
      className: "bg-brand-soft text-brand border-brand/30",
    };
  }
  return {
    label: "Closed",
    icon: Lock,
    className: "bg-surface-2 text-fg-muted border-line",
  };
}

function getTermSummaryLabel(dept: DepartmentData): {
  heading: string;
  value: string;
} {
  const count = dept.termLabels?.length || clampProgramSemesters(dept.totalSemesters);
  if (dept.programTier === "primary" || dept.programTier === "secondary") {
    return { heading: "Classes", value: `${count} Classes` };
  }
  if (dept.programTier === "higher_secondary") {
    return { heading: "Years", value: `${count} ${count === 1 ? "Year" : "Years"}` };
  }
  return { heading: "Program Length", value: `${count} Sem` };
}

export const DepartmentCard = React.memo(function DepartmentCard({
  dept,
  isSuperAdmin = false,
  onSelectRoster,
  onSelectCurriculum,
  onSelectSections,
  onSelectSettings,
  onAssignHod,
}: DepartmentCardProps) {
  const creditMeta = getCreditPillMeta(dept.effectiveCreditMode);
  const CreditIcon = creditMeta.icon;
  const termSummary = getTermSummaryLabel(dept);
  const isSchoolOrCollege =
    dept.programTier === "primary" ||
    dept.programTier === "secondary" ||
    dept.programTier === "higher_secondary";

  return (
    <div className="bg-surface border border-line rounded-2xl p-6 relative flex flex-col justify-between hover:border-brand/60 transition-colors group">
      <div>
        {/* Top Row: Monospace Code Pill + Program Badge + Credit Mode + Status Badge */}
        <div className="flex flex-wrap items-center justify-between gap-2 mb-4">
          <div className="flex items-center gap-2 flex-wrap">
            <span className="px-2.5 py-1 rounded-md text-xs font-mono font-semibold bg-brand-soft text-brand border border-brand/30 tracking-tight">
              {dept.code}
            </span>
            {dept.programShortLabel && (
              <span className="px-2 py-0.5 rounded-md text-xs font-medium bg-surface-2 text-fg border border-line">
                {dept.programShortLabel}
              </span>
            )}
            <span
              className={`inline-flex items-center gap-1 px-2 py-0.5 rounded-md text-xs font-semibold border ${creditMeta.className}`}
            >
              <CreditIcon className="w-3 h-3" aria-hidden="true" />
              <span>{creditMeta.label}</span>
            </span>
          </div>
          <span className="flex items-center gap-1.5 px-2.5 py-1 rounded-full text-xs font-sans font-semibold bg-success-light text-success border border-success/30 shrink-0">
            <span className="w-1.5 h-1.5 rounded-full bg-success" />
            <span>
              {isSchoolOrCollege && dept.status === "Accredited • Active"
                ? "Active"
                : dept.status}
            </span>
          </span>
        </div>

        {/* Department / Unit Title */}
        <h2 className="text-xl font-semibold text-fg tracking-tight mb-4">
          {dept.name}
        </h2>

        {/* Head of Department Inset Box */}
        <div className="bg-surface-2 border border-line rounded-xl p-3 mb-5 flex items-center gap-3.5">
          <div className="w-10 h-10 rounded-xl bg-brand-soft border border-brand/30 flex items-center justify-center font-sans font-semibold text-brand text-xs shrink-0">
            {dept.initials}
          </div>
          <div className="min-w-0 flex-1">
            <div className="flex items-center gap-2">
              <span className="text-xs font-semibold text-fg truncate">
                {dept.hodName}
              </span>
              <span className="px-1.5 py-0.5 rounded text-xs font-sans font-semibold bg-surface text-brand border border-brand/30">
                {isSchoolOrCollege ? "Lead" : dept.hodBadge}
              </span>
            </div>
            <div className="text-xs text-fg-muted font-sans flex items-center gap-2 mt-0.5 truncate">
              <span className="font-sans text-fg-muted text-xs truncate">
                Office: {dept.office}
              </span>
            </div>
          </div>
          {isSuperAdmin && (
            <button
              type="button"
              onClick={() =>
                onAssignHod ? onAssignHod(dept) : onSelectSettings(dept)
              }
              title={`Assign or Edit Lead for ${dept.code}`}
              className="min-h-[36px] px-2.5 py-1.5 rounded-lg bg-surface hover:bg-brand-soft text-fg-muted hover:text-brand border border-line hover:border-brand/30 text-xs font-semibold inline-flex items-center gap-1 shrink-0 cursor-pointer transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
            >
              <UserCog className="w-3.5 h-3.5" aria-hidden="true" />
              <span>Edit Lead</span>
            </button>
          )}
        </div>

        {/* 3-Column Metric Strip */}
        <div className="grid grid-cols-3 gap-2.5 mb-6">
          <div className="bg-surface-2 border border-line rounded-xl p-3 text-center">
            <div className="text-xs font-sans text-fg-muted">
              Students
            </div>
            <div className="text-lg font-sans font-semibold text-fg tabular-nums mt-0.5">
              {dept.totalStudents.toLocaleString()}
            </div>
          </div>

          <div className="bg-surface-2 border border-line rounded-xl p-3 text-center">
            <div className="text-xs font-sans text-fg-muted">
              {isSchoolOrCollege ? "Teachers" : "Faculty"}
            </div>
            <div className="text-lg font-sans font-semibold text-fg tabular-nums mt-0.5">
              {dept.totalFaculty}
            </div>
          </div>

          <div className="bg-surface-2 border border-line rounded-xl p-3 text-center">
            <div className="text-xs font-sans text-fg-muted">
              {termSummary.heading}
            </div>
            <div className="text-lg font-sans font-semibold text-brand tabular-nums mt-0.5">
              {termSummary.value}
            </div>
          </div>
        </div>
      </div>

      {/* Bottom Action Links Bar */}
      <div
        className={`grid grid-cols-1 ${
          onSelectSections ? "sm:grid-cols-2 xl:grid-cols-4" : "sm:grid-cols-3"
        } gap-2 pt-3 border-t border-line`}
      >
        <button
          type="button"
          onClick={() => onSelectRoster(dept)}
          className="min-h-[44px] py-2 px-2.5 rounded-xl bg-surface-2 hover:bg-canvas text-fg-muted hover:text-fg text-xs font-sans font-medium border border-line transition-colors flex items-center justify-center gap-1.5 cursor-pointer active:scale-[0.98] focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
        >
          <Users className="w-3.5 h-3.5" aria-hidden="true" />
          <span>{isSchoolOrCollege ? "Teachers" : "Faculty"}</span>
        </button>

        <button
          type="button"
          onClick={() => onSelectCurriculum(dept)}
          className="min-h-[44px] py-2 px-2.5 rounded-xl bg-surface-2 hover:bg-canvas text-fg-muted hover:text-fg text-xs font-sans font-medium border border-line transition-colors flex items-center justify-center gap-1.5 cursor-pointer active:scale-[0.98] focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
        >
          <BookOpen className="w-3.5 h-3.5" aria-hidden="true" />
          <span>Curriculum</span>
        </button>

        {onSelectSections && (
          <button
            type="button"
            onClick={() => onSelectSections(dept)}
            className="min-h-[44px] py-2 px-2.5 rounded-xl bg-surface-2 hover:bg-canvas text-fg-muted hover:text-fg text-xs font-sans font-medium border border-line transition-colors flex items-center justify-center gap-1.5 cursor-pointer active:scale-[0.98] focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
          >
            <Layers className="w-3.5 h-3.5" aria-hidden="true" />
            <span>Sections</span>
          </button>
        )}

        <button
          type="button"
          onClick={() => onSelectSettings(dept)}
          className="min-h-[44px] py-2 px-2.5 rounded-xl bg-brand-soft hover:bg-brand/20 text-brand text-xs font-sans font-semibold border border-brand/30 transition-colors flex items-center justify-center gap-1.5 cursor-pointer active:scale-[0.98] focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
        >
          <Settings className="w-3.5 h-3.5" aria-hidden="true" />
          <span>Settings</span>
        </button>
      </div>
    </div>
  );
});
