"use client";

import React, { useEffect, useMemo, useState } from "react";
import {
  Check,
  GraduationCap,
  Hash,
  Plus,
  RefreshCw,
  Trash2,
  UserCheck,
  X,
} from "lucide-react";
import { Badge, Button, Collapse, Tabs } from "@/components/ui";
import {
  ACADEMIC_ID_TOKENS,
  renderAcademicIdFromPattern,
} from "@/lib/academicIdGenerator";
import {
  saveAdminSettings,
  type AcademicIdFormat,
  type AdminSettingsData,
} from "@/lib/adminSettings";
import { adminService } from "@/lib/services/adminService";
import { notifySystem } from "@/lib/systemNotifications";

interface AcademicIdFormatsPanelProps {
  settings: AdminSettingsData;
  onChange: (updater: (prev: AdminSettingsData) => AdminSettingsData) => void;
  actorName?: string;
  onSettingsPersisted?: (normalized: AdminSettingsData) => void;
  onNotify?: (message: string) => void;
}

export function AcademicIdFormatsPanel({
  settings,
  onChange,
  actorName = "Admin",
  onSettingsPersisted,
  onNotify,
}: AcademicIdFormatsPanelProps) {
  const [roleTab, setRoleTab] = useState<"student" | "teacher">("student");
  const [isCreating, setIsCreating] = useState(false);
  const [newName, setNewName] = useState("");
  const [newPattern, setNewPattern] = useState("{YY}-{DEPT}-{SEQ4}");
  const [newStartSeq, setNewStartSeq] = useState("1001");
  const [formError, setFormError] = useState("");
  const [isApplyingBulk, setIsApplyingBulk] = useState(false);
  const [profileTick, setProfileTick] = useState(0);

  useEffect(() => {
    void adminService.hydrateFromSupabase().then((hydrated) => {
      if (hydrated) setProfileTick((v) => v + 1);
    });
    const bump = () => setProfileTick((v) => v + 1);
    window.addEventListener("unicampus:profiles-updated", bump);
    return () => window.removeEventListener("unicampus:profiles-updated", bump);
  }, []);

  const existingRoleCount = useMemo(() => {
    void profileTick;
    return adminService.getProfiles().filter((p) => p.role === roleTab).length;
  }, [roleTab, profileTick]);

  const roleFormats = useMemo(
    () => settings.academicIdFormats.filter((f) => f.role === roleTab),
    [settings.academicIdFormats, roleTab]
  );

  const activeFormatId =
    roleTab === "student"
      ? settings.activeStudentIdFormatId
      : settings.activeTeacherIdFormatId;

  const activeFormat = useMemo(
    () => roleFormats.find((f) => f.id === activeFormatId) || roleFormats[0],
    [roleFormats, activeFormatId]
  );

  const liveCreatePreview = useMemo(() => {
    const seq = Math.max(1, parseInt(newStartSeq, 10) || 1);
    return renderAcademicIdFromPattern(newPattern || "{YY}-{DEPT}-{SEQ4}", "CSE", seq);
  }, [newPattern, newStartSeq]);

  const handleSwitchRole = (nextRole: "student" | "teacher") => {
    setRoleTab(nextRole);
    setFormError("");
    if (isCreating) {
      setNewPattern(nextRole === "student" ? "{YY}-{DEPT}-{SEQ4}" : "FAC-{DEPT}-{SEQ4}");
      setNewStartSeq(nextRole === "student" ? "1001" : "1040");
    }
  };

  const handleSelectActive = (formatId: string) => {
    onChange((prev) => ({
      ...prev,
      ...(roleTab === "student"
        ? { activeStudentIdFormatId: formatId }
        : { activeTeacherIdFormatId: formatId }),
    }));
  };

  const handleApplyToExisting = async () => {
    if (!activeFormat || isApplyingBulk) return;
    setIsApplyingBulk(true);
    try {
      const normalized = saveAdminSettings(settings, actorName);
      onSettingsPersisted?.(normalized);
      const { updatedCount, syncedCount, failedCount, sampleId } =
        await adminService.reformatExistingAcademicIds(
          roleTab,
          activeFormat,
          actorName
        );
      if (updatedCount > 0) {
        if (failedCount > 0) {
          const msg = `Updated ${syncedCount}/${updatedCount} ${roleTab} IDs in Supabase (${failedCount} blocked by DB policy).`;
          notifySystem({
            title: "Partial ID Sync",
            message: msg,
            tone: "warning",
          });
          onNotify?.(msg);
        } else {
          const msg = `Updated ${updatedCount} existing ${roleTab === "student" ? "student" : "teacher"} ${
            updatedCount === 1 ? "ID" : "IDs"
          } to "${activeFormat.name}"${sampleId ? ` (e.g. ${sampleId})` : ""} and synced to Supabase.`;
          notifySystem({
            title: "Academic IDs Updated",
            message: msg,
            tone: "success",
          });
          onNotify?.(msg);
        }
      } else {
        onNotify?.(`No existing ${roleTab} accounts found to update.`);
      }
    } finally {
      setIsApplyingBulk(false);
    }
  };

  const handleOpenCreator = () => {
    setFormError("");
    setNewName("");
    setNewPattern(roleTab === "student" ? "{YY}-{DEPT}-{SEQ4}" : "FAC-{DEPT}-{SEQ4}");
    setNewStartSeq(roleTab === "student" ? "1001" : "1040");
    setIsCreating(true);
  };

  const handleAppendToken = (token: string) => {
    setNewPattern((prev) => {
      const trimmed = prev.trim();
      if (!trimmed) return token;
      const needsDash = !trimmed.endsWith("-") && !trimmed.endsWith("/") && !trimmed.endsWith("_");
      return `${trimmed}${needsDash ? "-" : ""}${token}`;
    });
    if (formError) setFormError("");
  };

  const handleCreateFormat = (e: React.FormEvent) => {
    e.preventDefault();
    const trimmedName = newName.trim();
    const trimmedPattern = newPattern.trim();
    if (!trimmedName) {
      setFormError("Please enter a name for this ID format.");
      return;
    }
    if (!trimmedPattern) {
      setFormError("Please enter a pattern using tokens like {YY}, {DEPT}, and {SEQ4}.");
      return;
    }

    const parsedSeq = Math.max(1, parseInt(newStartSeq, 10) || 1);
    const created: AcademicIdFormat = {
      id: `${roleTab === "student" ? "std" : "tch"}-custom-${Date.now()}`,
      name: trimmedName,
      role: roleTab,
      pattern: trimmedPattern,
      startSeq: parsedSeq,
      isBuiltIn: false,
    };

    onChange((prev) => ({
      ...prev,
      academicIdFormats: [...prev.academicIdFormats, created],
      ...(roleTab === "student"
        ? { activeStudentIdFormatId: created.id }
        : { activeTeacherIdFormatId: created.id }),
    }));

    setIsCreating(false);
    setNewName("");
    setFormError("");
    onNotify?.(`Added "${created.name}" and selected it as active. Click Save Settings to apply globally.`);
  };

  const handleDeleteFormat = (format: AcademicIdFormat) => {
    if (roleFormats.length <= 1) {
      onNotify?.("At least one ID format must remain available for this role.");
      return;
    }

    onChange((prev) => {
      const remaining = prev.academicIdFormats.filter((f) => f.id !== format.id);
      const nextForRole = remaining.find((f) => f.role === format.role);
      const nextActiveStudent =
        format.role === "student" && prev.activeStudentIdFormatId === format.id
          ? nextForRole?.id || prev.activeStudentIdFormatId
          : prev.activeStudentIdFormatId;
      const nextActiveTeacher =
        format.role === "teacher" && prev.activeTeacherIdFormatId === format.id
          ? nextForRole?.id || prev.activeTeacherIdFormatId
          : prev.activeTeacherIdFormatId;

      return {
        ...prev,
        academicIdFormats: remaining,
        activeStudentIdFormatId: nextActiveStudent,
        activeTeacherIdFormatId: nextActiveTeacher,
      };
    });

    onNotify?.(`Removed "${format.name}". Click Save Settings to persist.`);
  };

  return (
    <div className="rounded-2xl bg-surface border border-line p-5 sm:p-6 space-y-6">
      {/* Header */}
      <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-3 pb-4 border-b border-line">
        <div className="space-y-1">
          <h2 className="text-base font-semibold text-fg flex items-center gap-2">
            <Hash className="w-4 h-4 text-brand" />
            <span>Auto Academic ID Formats</span>
          </h2>
          <p className="text-xs text-fg-muted leading-relaxed">
            Choose the active auto-assigned ID pattern for new students and teachers, or create and manage custom institutional formats.
          </p>
        </div>

        <Button
          type="button"
          variant={isCreating ? "secondary" : "primary"}
          size="sm"
          onClick={() => (isCreating ? setIsCreating(false) : handleOpenCreator())}
          leftIcon={isCreating ? <X className="w-3.5 h-3.5" /> : <Plus className="w-3.5 h-3.5" />}
        >
          {isCreating ? "Cancel" : "Create Format"}
        </Button>
      </div>

      {/* Role Switcher */}
      <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-3">
        <Tabs
          value={roleTab}
          onChange={(v) => handleSwitchRole(v as "student" | "teacher")}
          ariaLabel="Academic ID format role"
          layoutId="admin-id-format-role-tab"
          tabs={[
            {
              id: "student",
              label: "Student IDs",
              icon: <GraduationCap className="w-3.5 h-3.5" />,
              count: settings.academicIdFormats.filter((f) => f.role === "student").length,
            },
            {
              id: "teacher",
              label: "Teacher / Faculty IDs",
              icon: <UserCheck className="w-3.5 h-3.5" />,
              count: settings.academicIdFormats.filter((f) => f.role === "teacher").length,
            },
          ]}
        />

        {activeFormat && (
          <div className="flex flex-wrap items-center gap-2">
            <div className="inline-flex items-center gap-2 px-3 py-1.5 rounded-xl bg-brand-soft/60 border border-brand/25 text-xs">
              <Hash className="w-3.5 h-3.5 text-brand shrink-0" />
              <span className="text-fg-muted">Next Preview:</span>
              <span className="font-mono font-semibold text-brand">
                {renderAcademicIdFromPattern(activeFormat.pattern, "CSE", activeFormat.startSeq)}
              </span>
            </div>
            {existingRoleCount > 0 && (
              <Button
                type="button"
                variant="secondary"
                size="sm"
                disabled={isApplyingBulk}
                onClick={() => void handleApplyToExisting()}
                leftIcon={<RefreshCw className={`w-3.5 h-3.5 ${isApplyingBulk ? "animate-spin" : ""}`} />}
              >
                {isApplyingBulk
                  ? "Updating IDs..."
                  : `Apply to Existing ${roleTab === "student" ? "Students" : "Teachers"} (${existingRoleCount})`}
              </Button>
            )}
          </div>
        )}
      </div>

      {/* Collapsible Custom Format Creator */}
      <Collapse open={isCreating} suppressStackMargin spacingClassName="pt-2">
        <form
          onSubmit={handleCreateFormat}
          className="p-4 sm:p-5 rounded-2xl bg-surface-2/60 border border-brand/30 space-y-4"
        >
          <div className="flex items-center justify-between gap-2">
            <div>
              <h3 className="text-sm font-semibold text-fg">
                Create Custom {roleTab === "student" ? "Student" : "Teacher"} ID Format
              </h3>
              <p className="text-xs text-fg-muted mt-0.5">
                Combine fixed prefixes with dynamic tokens to generate unique IDs automatically.
              </p>
            </div>
            <Badge variant="brand">Live Preview: {liveCreatePreview}</Badge>
          </div>

          <div className="grid grid-cols-1 sm:grid-cols-12 gap-3.5">
            <div className="sm:col-span-5 space-y-1.5">
              <label htmlFor="id-format-name" className="text-xs font-semibold text-fg block">
                Format Name *
              </label>
              <input
                id="id-format-name"
                type="text"
                value={newName}
                onChange={(e) => {
                  setNewName(e.target.value);
                  if (formError) setFormError("");
                }}
                placeholder={roleTab === "student" ? "e.g. CSE Batch Standard" : "e.g. Senior Faculty Code"}
                className="w-full h-11 px-3.5 rounded-xl bg-surface border border-line text-xs sm:text-sm text-fg placeholder:text-fg-subtle focus:outline-none focus:border-brand focus:ring-2 focus:ring-brand/15"
              />
            </div>

            <div className="sm:col-span-5 space-y-1.5">
              <label htmlFor="id-format-pattern" className="text-xs font-semibold text-fg block">
                ID Pattern *
              </label>
              <input
                id="id-format-pattern"
                type="text"
                value={newPattern}
                onChange={(e) => {
                  setNewPattern(e.target.value);
                  if (formError) setFormError("");
                }}
                placeholder="{YY}-{DEPT}-{SEQ4}"
                className="w-full h-11 px-3.5 rounded-xl bg-surface border border-line font-mono text-xs sm:text-sm text-fg placeholder:text-fg-subtle focus:outline-none focus:border-brand focus:ring-2 focus:ring-brand/15"
              />
            </div>

            <div className="sm:col-span-2 space-y-1.5">
              <label htmlFor="id-format-seq" className="text-xs font-semibold text-fg block">
                Start #
              </label>
              <input
                id="id-format-seq"
                type="number"
                min={1}
                value={newStartSeq}
                onChange={(e) => setNewStartSeq(e.target.value)}
                className="w-full h-11 px-3 rounded-xl bg-surface border border-line font-mono text-xs sm:text-sm text-fg focus:outline-none focus:border-brand focus:ring-2 focus:ring-brand/15"
              />
            </div>
          </div>

          {/* Clickable Token Chips */}
          <div className="space-y-1.5">
            <span className="text-[11px] font-semibold text-fg-muted uppercase tracking-wider block">
              Insert Dynamic Token
            </span>
            <div className="flex flex-wrap gap-1.5">
              {ACADEMIC_ID_TOKENS.map((t) => (
                <button
                  key={t.token}
                  type="button"
                  onClick={() => handleAppendToken(t.token)}
                  className="px-2.5 py-1 rounded-lg bg-surface border border-line hover:border-brand/50 text-xs text-fg hover:text-brand transition-colors cursor-pointer inline-flex items-center gap-1.5"
                >
                  <span className="font-mono font-semibold">{t.token}</span>
                  <span className="text-fg-muted text-[11px]">({t.example})</span>
                </button>
              ))}
            </div>
          </div>

          <Collapse open={Boolean(formError)} suppressStackMargin spacingClassName="pt-1">
            <p role="alert" className="text-xs font-semibold text-danger">
              {formError}
            </p>
          </Collapse>

          <div className="flex items-center justify-end gap-2 pt-2 border-t border-line">
            <Button type="button" variant="secondary" size="sm" onClick={() => setIsCreating(false)}>
              Cancel
            </Button>
            <Button type="submit" variant="primary" size="sm" leftIcon={<Check className="w-3.5 h-3.5" />}>
              Add &amp; Select Format
            </Button>
          </div>
        </form>
      </Collapse>

      {/* Formats List */}
      <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
        {roleFormats.map((fmt) => {
          const isSelected = fmt.id === activeFormat?.id;
          const sample = renderAcademicIdFromPattern(fmt.pattern, "CSE", fmt.startSeq);
          const canDelete = roleFormats.length > 1;

          return (
            <div
              key={fmt.id}
              className={`rounded-2xl border p-4 transition-colors flex flex-col justify-between gap-3 ${
                isSelected
                  ? "bg-brand-soft/35 border-brand ring-1 ring-brand/30"
                  : "bg-surface-2/40 border-line hover:border-fg-subtle/40"
              }`}
            >
              <div className="flex items-start justify-between gap-2">
                <button
                  type="button"
                  onClick={() => handleSelectActive(fmt.id)}
                  className="flex-1 text-left space-y-1.5 cursor-pointer focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand rounded-lg"
                >
                  <div className="flex items-center gap-2 flex-wrap">
                    <span className="text-sm font-semibold text-fg">{fmt.name}</span>
                    {isSelected && <Badge variant="brand">Active</Badge>}
                    {!fmt.isBuiltIn && <Badge variant="neutral">Custom</Badge>}
                  </div>
                  <div className="flex items-center gap-2 text-xs text-fg-muted">
                    <span>Pattern:</span>
                    <code className="font-mono text-fg bg-surface px-1.5 py-0.5 rounded border border-line">
                      {fmt.pattern}
                    </code>
                  </div>
                </button>

                {canDelete && (
                  <button
                    type="button"
                    onClick={() => handleDeleteFormat(fmt)}
                    aria-label={`Delete ${fmt.name} format`}
                    title="Delete format"
                    className="min-w-[44px] min-h-[44px] rounded-xl inline-flex items-center justify-center bg-danger-light/70 hover:bg-danger-light text-danger border border-danger/20 transition-colors cursor-pointer shrink-0 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
                  >
                    <Trash2 className="w-4 h-4" />
                  </button>
                )}
              </div>

              <div className="pt-2.5 border-t border-line/70 flex items-center justify-between gap-2 text-xs">
                <span className="text-fg-muted">
                  Sample:{" "}
                  <strong className="font-mono text-fg">{sample}</strong>
                </span>
                <button
                  type="button"
                  onClick={() => handleSelectActive(fmt.id)}
                  disabled={isSelected}
                  className={`text-xs font-semibold transition-colors ${
                    isSelected
                      ? "text-brand cursor-default inline-flex items-center gap-1"
                      : "text-fg-muted hover:text-brand cursor-pointer"
                  }`}
                >
                  {isSelected ? (
                    <>
                      <Check className="w-3.5 h-3.5" />
                      <span>Selected</span>
                    </>
                  ) : (
                    <span>Use format</span>
                  )}
                </button>
              </div>
            </div>
          );
        })}
      </div>
    </div>
  );
}
