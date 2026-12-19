"use client";

import React from "react";
import {
  Sliders,
  Layers,
  BookOpen,
  Users,
  Award,
  CreditCard,
  Lock,
  Unlock,
} from "lucide-react";
import { Switch } from "@/components/common/Switch";
import {
  BANGLADESH_PROGRAM_SEED_TEMPLATES,
  isSchoolOrHscTier,
  type AcademicProgram,
} from "@/lib/academicPrograms";
import { cn } from "@/components/ui";

interface ProgramCardProps {
  program: AcademicProgram;
  unitsCount: number;
  studentsCount: number;
  onToggle: (program: AcademicProgram, nextEnabled: boolean) => void;
  onConfigure: (program: AcademicProgram) => void;
  onSeedStarter?: (program: AcademicProgram) => void;
}

function formatTermRangeBadge(program: AcademicProgram): string {
  const labels = program.term_labels;
  if (!labels || labels.length === 0) return "Custom Terms";
  if (labels.length === 1) return labels[0];
  if (program.term_type === "semester") {
    return `${labels.length} Semesters (${labels[0]} – ${labels[labels.length - 1]})`;
  }
  return `${labels[0]} – ${labels[labels.length - 1]}`;
}

function getCreditModeBadge(program: AcademicProgram) {
  const mode = program.default_credit_mode;
  if (isSchoolOrHscTier(program.tier_category) && mode === "closed") {
    return {
      label: "Fixed Syllabus",
      icon: Lock,
      className: "bg-surface-2 text-fg-muted border-line",
    };
  }
  if (mode === "open") {
    return {
      label: "Open Credit",
      icon: Unlock,
      className: "bg-success-light text-success border-success/30",
    };
  }
  if (mode === "hybrid") {
    return {
      label: "Hybrid Credit",
      icon: Layers,
      className: "bg-brand-soft text-brand border-brand/30",
    };
  }
  return {
    label: "Closed (Fixed)",
    icon: Lock,
    className: "bg-surface-2 text-fg-muted border-line",
  };
}

function getBillingLabel(model: AcademicProgram["billing_model"]): string {
  if (model === "monthly") return "Monthly Tuition";
  if (model === "per_credit") return "Per-Credit Fee";
  return "Fixed Term Fee";
}

export const ProgramCard = React.memo(function ProgramCard({
  program,
  unitsCount,
  studentsCount,
  onToggle,
  onConfigure,
  onSeedStarter,
}: ProgramCardProps) {
  const creditBadge = getCreditModeBadge(program);
  const CreditIcon = creditBadge.icon;
  const hasSeedTemplate = Boolean(
    BANGLADESH_PROGRAM_SEED_TEMPLATES[program.slug]
  );

  return (
    <div
      className={cn(
        "rounded-2xl bg-surface border p-5 flex flex-col justify-between gap-4 transition-colors",
        program.is_enabled
          ? "border-line hover:border-brand/50"
          : "border-line/70 opacity-80"
      )}
    >
      <div className="space-y-4">
        {/* Top Row: Tier Tag + Switch */}
        <div className="flex items-start justify-between gap-3">
          <div className="min-w-0 space-y-1">
            <div className="flex items-center gap-2 flex-wrap">
              <span
                className={cn(
                  "px-2 py-0.5 rounded-md text-[11px] font-semibold border",
                  program.is_enabled
                    ? "bg-brand-soft text-brand border-brand/25"
                    : "bg-surface-2 text-fg-muted border-line"
                )}
              >
                {program.short_label}
              </span>
              {!program.is_built_in && (
                <span className="px-2 py-0.5 rounded-md text-[11px] font-medium bg-surface-2 text-fg-muted border border-line">
                  Custom
                </span>
              )}
              {program.board_exam_name &&
                !program.short_label
                  .toLowerCase()
                  .includes(program.board_exam_name.toLowerCase()) && (
                  <span className="px-2 py-0.5 rounded-md text-[11px] font-medium bg-surface-2 text-fg-muted border border-line">
                    {program.board_exam_name}
                  </span>
                )}
            </div>
            <h3 className="text-base font-semibold text-fg tracking-tight leading-snug">
              {program.name}
            </h3>
          </div>

          <div className="flex items-center gap-2 shrink-0 pt-0.5">
            <span
              className={cn(
                "text-xs font-semibold",
                program.is_enabled ? "text-success" : "text-fg-muted"
              )}
            >
              {program.is_enabled ? "ON" : "OFF"}
            </span>
            <Switch
              checked={program.is_enabled}
              onChange={(val) => onToggle(program, val)}
              ariaLabel={`Toggle ${program.name}`}
            />
          </div>
        </div>

        {/* Term Structure + Rule Pills */}
        <div className="flex flex-wrap items-center gap-2">
          <span className="inline-flex items-center gap-1.5 px-2.5 py-1 rounded-lg text-xs font-medium bg-surface-2 text-fg border border-line">
            <BookOpen className="w-3.5 h-3.5 text-brand shrink-0" aria-hidden="true" />
            <span>{formatTermRangeBadge(program)}</span>
          </span>

          <span
            className={cn(
              "inline-flex items-center gap-1 px-2.5 py-1 rounded-lg text-xs font-semibold border",
              creditBadge.className
            )}
          >
            <CreditIcon className="w-3 h-3 shrink-0" aria-hidden="true" />
            <span>{creditBadge.label}</span>
          </span>

          <span className="inline-flex items-center gap-1 px-2.5 py-1 rounded-lg text-xs font-medium bg-surface-2 text-fg-muted border border-line">
            <Award className="w-3.5 h-3.5 text-warning shrink-0" aria-hidden="true" />
            <span>
              {program.grading_scale === "gpa_5" ? "GPA 5.00" : "CGPA 4.00"}
            </span>
          </span>

          <span className="inline-flex items-center gap-1 px-2.5 py-1 rounded-lg text-xs font-medium bg-surface-2 text-fg-muted border border-line">
            <CreditCard className="w-3.5 h-3.5 text-success shrink-0" aria-hidden="true" />
            <span>{getBillingLabel(program.billing_model)}</span>
          </span>
        </div>

        {/* Metrics Strip */}
        <div className="grid grid-cols-2 gap-2.5">
          <div className="rounded-xl bg-surface-2 border border-line px-3.5 py-2.5 flex items-center justify-between gap-2">
            <div>
              <div className="text-[11px] text-fg-muted">
                {program.terminology?.unitLabelPlural || "Units"}
              </div>
              <div className="text-base font-semibold text-fg tabular-nums mt-0.5">
                {unitsCount}
              </div>
            </div>
            <Layers className="w-4 h-4 text-fg-muted shrink-0" aria-hidden="true" />
          </div>

          <div className="rounded-xl bg-surface-2 border border-line px-3.5 py-2.5 flex items-center justify-between gap-2">
            <div>
              <div className="text-[11px] text-fg-muted">Enrolled Students</div>
              <div className="text-base font-semibold text-fg tabular-nums mt-0.5">
                {studentsCount.toLocaleString()}
              </div>
            </div>
            <Users className="w-4 h-4 text-fg-muted shrink-0" aria-hidden="true" />
          </div>
        </div>
      </div>

      {/* Footer Actions */}
      <div className="flex flex-wrap items-center justify-between gap-2 pt-3 border-t border-line">
        {program.is_enabled && unitsCount === 0 && hasSeedTemplate && onSeedStarter ? (
          <button
            type="button"
            onClick={() => onSeedStarter(program)}
            className="min-h-[44px] px-3.5 py-2 rounded-xl bg-brand-soft hover:bg-brand/15 text-brand border border-brand/30 text-xs font-semibold inline-flex items-center gap-1.5 cursor-pointer transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
          >
            <Layers className="w-3.5 h-3.5" aria-hidden="true" />
            <span>Seed BD Starter</span>
          </button>
        ) : (
          <span className="text-xs text-fg-muted">
            {program.required_prior_exams.length === 0
              ? "No prior board exam required"
              : `Requires: ${program.required_prior_exams.join(" + ")}`}
          </span>
        )}

        <button
          type="button"
          onClick={() => onConfigure(program)}
          className="min-h-[44px] px-3.5 py-2 rounded-xl bg-surface-2 hover:bg-canvas text-fg border border-line text-xs font-semibold inline-flex items-center gap-1.5 cursor-pointer transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
        >
          <Sliders className="w-3.5 h-3.5 text-brand" aria-hidden="true" />
          <span>Configure</span>
        </button>
      </div>
    </div>
  );
});
