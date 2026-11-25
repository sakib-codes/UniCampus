"use client";

import React, { useMemo, useState } from "react";
import {
  CheckCircle2,
  Layers,
  School,
  GraduationCap,
  Building2,
  BookOpen,
  Landmark,
  ArrowRight,
  Power,
} from "lucide-react";
import {
  INSTITUTION_PRESETS,
  type AcademicProgram,
  type InstitutionPresetDefinition,
  type InstitutionPresetKey,
} from "@/lib/academicPrograms";
import { Button, Modal, MotionStagger, MotionItem, cn } from "@/components/ui";

interface InstitutionPresetBarProps {
  programs: AcademicProgram[];
  currentPreset: InstitutionPresetKey;
  onApplyPreset: (presetKey: InstitutionPresetKey) => void;
}

const PRESET_ORDER: InstitutionPresetKey[] = [
  "primary_school",
  "full_school",
  "school_and_college",
  "degree_college",
  "university",
  "full_campus",
];

function getPresetIcon(key: InstitutionPresetKey) {
  switch (key) {
    case "primary_school":
      return BookOpen;
    case "full_school":
      return School;
    case "school_and_college":
      return Building2;
    case "degree_college":
      return Layers;
    case "university":
      return GraduationCap;
    case "full_campus":
      return Landmark;
  }
}

export function InstitutionPresetBar({
  programs,
  currentPreset,
  onApplyPreset,
}: InstitutionPresetBarProps) {
  const [pendingPreset, setPendingPreset] =
    useState<InstitutionPresetDefinition | null>(null);

  const activePresetKey = useMemo<InstitutionPresetKey | null>(() => {
    const enabledBuiltInSlugs = programs
      .filter((p) => p.is_built_in && p.is_enabled)
      .map((p) => p.slug)
      .sort()
      .join(",");

    for (const key of PRESET_ORDER) {
      const targetSlugs = [...INSTITUTION_PRESETS[key].enabledProgramSlugs]
        .sort()
        .join(",");
      if (targetSlugs === enabledBuiltInSlugs) {
        return key;
      }
    }
    return currentPreset ?? null;
  }, [programs, currentPreset]);

  const diffSummary = useMemo(() => {
    if (!pendingPreset) return { turningOn: [], turningOff: [], unchangedOn: [] };
    const targetSet = new Set(pendingPreset.enabledProgramSlugs);
    const turningOn: AcademicProgram[] = [];
    const turningOff: AcademicProgram[] = [];
    const unchangedOn: AcademicProgram[] = [];

    for (const prog of programs) {
      const nextEnabled = targetSet.has(prog.slug);
      if (nextEnabled && !prog.is_enabled) {
        turningOn.push(prog);
      } else if (!nextEnabled && prog.is_enabled) {
        turningOff.push(prog);
      } else if (nextEnabled && prog.is_enabled) {
        unchangedOn.push(prog);
      }
    }
    return { turningOn, turningOff, unchangedOn };
  }, [pendingPreset, programs]);

  const handleConfirmApply = () => {
    if (!pendingPreset) return;
    onApplyPreset(pendingPreset.key);
    setPendingPreset(null);
  };

  return (
    <section
      aria-label="Institution quick presets"
      className="rounded-2xl bg-surface border border-line p-5 space-y-4"
    >
      <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-2">
        <div>
          <h2 className="text-base font-semibold text-fg tracking-tight">
            One-Click Institution Presets
          </h2>
          <p className="text-xs text-fg-muted mt-0.5">
            Switch your entire campus architecture in one click. Existing records remain safely preserved.
          </p>
        </div>
        <span className="inline-flex items-center gap-1.5 text-xs font-medium text-brand bg-brand-soft border border-brand/25 px-3 py-1 rounded-full self-start sm:self-auto shrink-0">
          <CheckCircle2 className="w-3.5 h-3.5" aria-hidden="true" />
          <span>
            {activePresetKey
              ? INSTITUTION_PRESETS[activePresetKey].label
              : "Custom Configuration"}
          </span>
        </span>
      </div>

      <MotionStagger className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-3 gap-3">
        {PRESET_ORDER.map((key) => {
          const preset = INSTITUTION_PRESETS[key];
          const Icon = getPresetIcon(key);
          const isCurrent = activePresetKey === key;

          return (
            <MotionItem key={key}>
              <button
                type="button"
                onClick={() => setPendingPreset(preset)}
                className={cn(
                  "w-full min-h-[96px] text-left p-4 rounded-xl border transition-colors cursor-pointer flex flex-col justify-between gap-2.5 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand",
                  isCurrent
                    ? "bg-brand-soft/60 border-brand/50"
                    : "bg-surface-2/60 border-line hover:border-brand/40 hover:bg-surface-2"
                )}
              >
                <div className="flex items-start justify-between gap-2">
                  <div className="flex items-center gap-2.5 min-w-0">
                    <div
                      className={cn(
                        "w-8 h-8 rounded-lg border flex items-center justify-center shrink-0",
                        isCurrent
                          ? "bg-brand text-on-brand border-brand"
                          : "bg-surface text-brand border-line"
                      )}
                    >
                      <Icon className="w-4 h-4" aria-hidden="true" />
                    </div>
                    <span className="text-sm font-semibold text-fg leading-snug">
                      {preset.label}
                    </span>
                  </div>
                  {isCurrent && (
                    <span className="text-[11px] font-semibold px-2 py-0.5 rounded-full bg-brand text-on-brand shrink-0">
                      Active
                    </span>
                  )}
                </div>

                <p className="text-xs text-fg-muted leading-relaxed">
                  {preset.shortDescription}
                </p>
              </button>
            </MotionItem>
          );
        })}
      </MotionStagger>

      <Modal
        open={Boolean(pendingPreset)}
        onClose={() => setPendingPreset(null)}
        size="md"
        title={
          pendingPreset
            ? `Apply "${pendingPreset.label}" Preset?`
            : "Apply Institution Preset"
        }
        description="Review which educational programs will be enabled or disabled across Registration, Admin, Teacher, and Student portals."
        footer={
          <>
            <Button
              variant="ghost"
              size="sm"
              onClick={() => setPendingPreset(null)}
            >
              Cancel
            </Button>
            <Button
              variant="primary"
              size="sm"
              rightIcon={<ArrowRight className="w-4 h-4" />}
              onClick={handleConfirmApply}
            >
              Apply Preset
            </Button>
          </>
        }
      >
        {pendingPreset && (
          <div className="space-y-4">
            <div className="p-3.5 rounded-xl bg-surface-2 border border-line text-xs text-fg-muted leading-relaxed">
              <strong className="text-fg font-semibold">Zero-data-loss guarantee:</strong>{" "}
              Turning a program OFF hides it from registration and navigation without deleting any existing students, departments, or grades.
            </div>

            {diffSummary.turningOn.length > 0 && (
              <div className="space-y-2">
                <div className="text-xs font-semibold text-success flex items-center gap-1.5">
                  <Power className="w-3.5 h-3.5" aria-hidden="true" />
                  <span>Will Turn ON ({diffSummary.turningOn.length})</span>
                </div>
                <div className="flex flex-wrap gap-2">
                  {diffSummary.turningOn.map((prog) => (
                    <span
                      key={prog.id}
                      className="px-2.5 py-1 rounded-lg text-xs font-medium bg-success-light text-success border border-success/30"
                    >
                      + {prog.short_label}
                    </span>
                  ))}
                </div>
              </div>
            )}

            {diffSummary.turningOff.length > 0 && (
              <div className="space-y-2">
                <div className="text-xs font-semibold text-warning flex items-center gap-1.5">
                  <Power className="w-3.5 h-3.5" aria-hidden="true" />
                  <span>Will Turn OFF ({diffSummary.turningOff.length})</span>
                </div>
                <div className="flex flex-wrap gap-2">
                  {diffSummary.turningOff.map((prog) => (
                    <span
                      key={prog.id}
                      className="px-2.5 py-1 rounded-lg text-xs font-medium bg-warning-light text-warning border border-warning/30"
                    >
                      − {prog.short_label}
                    </span>
                  ))}
                </div>
              </div>
            )}

            {diffSummary.unchangedOn.length > 0 && (
              <div className="space-y-2">
                <div className="text-xs font-semibold text-fg-muted">
                  Remains Active ({diffSummary.unchangedOn.length})
                </div>
                <div className="flex flex-wrap gap-2">
                  {diffSummary.unchangedOn.map((prog) => (
                    <span
                      key={prog.id}
                      className="px-2.5 py-1 rounded-lg text-xs font-medium bg-surface-2 text-fg border border-line"
                    >
                      {prog.short_label}
                    </span>
                  ))}
                </div>
              </div>
            )}

            {diffSummary.turningOn.length === 0 &&
              diffSummary.turningOff.length === 0 && (
                <p className="text-xs text-fg-muted">
                  Your current enabled programs already match this preset. Applying it will update the saved preset badge.
                </p>
              )}
          </div>
        )}
      </Modal>
    </section>
  );
}
