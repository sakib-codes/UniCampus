"use client";

import React, { useCallback, useEffect, useMemo, useState } from "react";
import Link from "next/link";
import {
  Plus,
  Layers,
  Building2,
  Unlock,
  CheckCircle2,
  ArrowUpRight,
} from "lucide-react";
import {
  BANGLADESH_PROGRAM_SEED_TEMPLATES,
  INSTITUTION_PRESETS,
  type AcademicProgram,
  type InstitutionPresetKey,
} from "@/lib/academicPrograms";
import {
  ADMIN_SETTINGS_UPDATED_EVENT,
  readAdminSettings,
} from "@/lib/adminSettings";
import {
  adminService,
  PROGRAMS_UPDATED_EVENT,
} from "@/lib/services/adminService";
import { useAdminAuth } from "@/context/AdminAuthContext";
import { SuperAdminGate } from "@/components/admin/SuperAdminGate";
import { InstitutionPresetBar } from "@/components/admin/programs/InstitutionPresetBar";
import { ProgramCard } from "@/components/admin/programs/ProgramCard";
import { ProgramConfigModal } from "@/components/admin/programs/ProgramConfigModal";
import { ProgramSeedModal } from "@/components/admin/programs/ProgramSeedModal";
import { CreateCustomProgramModal } from "@/components/admin/programs/CreateCustomProgramModal";
import {
  Button,
  MotionItem,
  MotionSection,
  MotionStagger,
  PageHeader,
  Toast,
} from "@/components/ui";

export default function AdminProgramsPage() {
  const { currentUser } = useAdminAuth();
  const [programs, setPrograms] = useState<AcademicProgram[]>([]);
  const [departmentsCountByProg, setDepartmentsCountByProg] = useState<
    Record<string, number>
  >({});
  const [studentsCountByProg, setStudentsCountByProg] = useState<
    Record<string, number>
  >({});
  const [currentPreset, setCurrentPreset] =
    useState<InstitutionPresetKey>("university");
  const [editingProgram, setEditingProgram] = useState<AcademicProgram | null>(
    null
  );
  const [seedModalProgram, setSeedModalProgram] =
    useState<AcademicProgram | null>(null);
  const [isCreateOpen, setIsCreateOpen] = useState(false);
  const [toastMessage, setToastMessage] = useState<string | null>(null);

  const actorName = currentUser?.full_name || "Super Admin";

  const refreshData = useCallback(() => {
    const allPrograms = adminService.getPrograms();
    const allDepartments = adminService.getDepartments();
    const allProfiles = adminService.getProfiles();
    const settings = readAdminSettings();

    const deptCounts: Record<string, number> = {};
    const studentCounts: Record<string, number> = {};

    const resolveDeptProgramSlug = (d: (typeof allDepartments)[number]): string => {
      if (d.program_id) {
        const direct = allPrograms.find(
          (p) => p.id === d.program_id || p.slug === d.program_id
        );
        if (direct) return direct.slug;
      }
      const codeUpper = (d.code || "").toUpperCase();
      const hay = `${d.name || ""} ${d.faculty || ""}`.toLowerCase();
      if (codeUpper === "PRI" || hay.includes("primary") || hay.includes("play")) {
        return "primary";
      }
      if (
        codeUpper === "JSC" ||
        codeUpper.startsWith("SSC") ||
        hay.includes("secondary") ||
        hay.includes("class 6") ||
        hay.includes("class 9")
      ) {
        return "secondary_ssc";
      }
      if (codeUpper.startsWith("HSC") || hay.includes("higher secondary")) {
        return "hsc";
      }
      if (
        codeUpper.startsWith("MSC") ||
        codeUpper.startsWith("MBA") ||
        hay.includes("postgraduate") ||
        hay.includes("master")
      ) {
        return "postgraduate";
      }
      return "undergraduate";
    };

    for (const p of allPrograms) {
      const matchingDepts = allDepartments.filter(
        (d) =>
          d.program_id === p.id ||
          d.program_id === p.slug ||
          resolveDeptProgramSlug(d) === p.slug
      );
      deptCounts[p.id] = matchingDepts.length;
      const deptIdSet = new Set(matchingDepts.map((d) => d.id));
      studentCounts[p.id] = allProfiles.filter(
        (prof) =>
          prof.role === "student" &&
          (prof.program_id === p.id ||
            prof.program_id === p.slug ||
            deptIdSet.has(prof.department_id))
      ).length;
    }

    setPrograms(allPrograms);
    setDepartmentsCountByProg(deptCounts);
    setStudentsCountByProg(studentCounts);
    setCurrentPreset(settings.institutionPreset || "university");
  }, []);

  useEffect(() => {
    queueMicrotask(() => {
      refreshData();
    });
    void adminService.hydrateFromSupabase().then((hydrated) => {
      if (hydrated) refreshData();
    });

    window.addEventListener(PROGRAMS_UPDATED_EVENT, refreshData);
    window.addEventListener("unicampus:departments-updated", refreshData);
    window.addEventListener("unicampus:profiles-updated", refreshData);
    window.addEventListener(ADMIN_SETTINGS_UPDATED_EVENT, refreshData);
    return () => {
      window.removeEventListener(PROGRAMS_UPDATED_EVENT, refreshData);
      window.removeEventListener("unicampus:departments-updated", refreshData);
      window.removeEventListener("unicampus:profiles-updated", refreshData);
      window.removeEventListener(ADMIN_SETTINGS_UPDATED_EVENT, refreshData);
    };
  }, [refreshData]);

  const stats = useMemo(() => {
    const enabled = programs.filter((p) => p.is_enabled);
    const openOrHybrid = enabled.filter(
      (p) => p.default_credit_mode !== "closed"
    );
    const totalUnits = Object.values(departmentsCountByProg).reduce(
      (sum, c) => sum + c,
      0
    );
    return {
      enabledCount: enabled.length,
      totalCount: programs.length,
      openOrHybridCount: openOrHybrid.length,
      totalUnits,
    };
  }, [programs, departmentsCountByProg]);

  const handleToggleProgram = useCallback(
    (program: AcademicProgram, nextEnabled: boolean) => {
      const currentlyEnabled = programs.filter((p) => p.is_enabled);
      if (!nextEnabled && currentlyEnabled.length <= 1) {
        setToastMessage(
          "At least one academic program must remain enabled for the institution."
        );
        return;
      }

      adminService.toggleProgram(program.id, nextEnabled, actorName);
      refreshData();

      if (
        nextEnabled &&
        (departmentsCountByProg[program.id] ?? 0) === 0 &&
        BANGLADESH_PROGRAM_SEED_TEMPLATES[program.slug]
      ) {
        setSeedModalProgram({ ...program, is_enabled: true });
      } else {
        setToastMessage(
          `${program.short_label} ${nextEnabled ? "enabled" : "disabled"} across portals.`
        );
      }
    },
    [programs, departmentsCountByProg, actorName, refreshData]
  );

  const handleApplyPreset = useCallback(
    (presetKey: InstitutionPresetKey) => {
      adminService.applyInstitutionPreset(presetKey, actorName);
      refreshData();

      const preset = INSTITUTION_PRESETS[presetKey];
      const latestPrograms = adminService.getPrograms();
      const latestDepts = adminService.getDepartments();
      const firstUnseeded = latestPrograms.find(
        (p) =>
          p.is_enabled &&
          BANGLADESH_PROGRAM_SEED_TEMPLATES[p.slug] &&
          !latestDepts.some(
            (d) => d.program_id === p.id || d.program_id === p.slug
          )
      );

      setToastMessage(`Applied "${preset.label}" campus preset.`);
      if (firstUnseeded) {
        setSeedModalProgram(firstUnseeded);
      }
    },
    [actorName, refreshData]
  );

  const handleSaveConfig = useCallback(
    (programId: string, updates: Partial<AcademicProgram>) => {
      adminService.updateProgram(programId, updates, actorName);
      refreshData();
      setToastMessage("Updated program academic & credit rules.");
    },
    [actorName, refreshData]
  );

  const handleConfirmSeed = useCallback(
    (program: AcademicProgram, includeSubjects: boolean) => {
      const { createdDepartments, createdSubjects } =
        adminService.seedBangladeshProgramTemplate(program.slug, {
          includeSubjects,
          actorName,
        });
      setSeedModalProgram(null);
      refreshData();
      setToastMessage(
        `Provisioned ${createdDepartments.length} units and ${createdSubjects.length} starter subjects for ${program.short_label}.`
      );
    },
    [actorName, refreshData]
  );

  const handleCreateCustom = useCallback(
    (
      data: Omit<
        AcademicProgram,
        "id" | "is_built_in" | "created_at" | "updated_at"
      >
    ) => {
      const created = adminService.createCustomProgram(data, actorName);
      refreshData();
      setToastMessage(`Created custom program "${created.short_label}".`);
    },
    [actorName, refreshData]
  );

  return (
    <SuperAdminGate featureName="Academic Programs & Modular Campus Engine">
      <div className="w-full space-y-6 pb-8">
        <Toast
          open={Boolean(toastMessage)}
          message={toastMessage ?? ""}
          tone="success"
          durationMs={3600}
          onClose={() => setToastMessage(null)}
        />

        <PageHeader
          title="Academic Programs Control Center"
          description="Turn educational tiers ON or OFF, configure Open/Closed credit advising policies, and customize grading & tuition models."
          actions={
            <div className="flex flex-wrap items-center gap-2.5">
              <Link
                href="/admin/departments"
                className="min-h-[44px] px-3.5 py-2 rounded-xl bg-surface border border-line hover:border-brand/40 text-xs font-semibold text-fg inline-flex items-center gap-1.5 transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
              >
                <span>Units &amp; Curriculum</span>
                <ArrowUpRight className="w-3.5 h-3.5 text-fg-muted" aria-hidden="true" />
              </Link>
              <Button
                variant="primary"
                size="md"
                leftIcon={<Plus className="w-4 h-4" />}
                onClick={() => setIsCreateOpen(true)}
              >
                Create Custom Program
              </Button>
            </div>
          }
        />

        {/* KPI Strip */}
        <MotionStagger className="grid grid-cols-2 lg:grid-cols-4 gap-4">
          <MotionItem>
            <div className="rounded-2xl bg-surface border border-line p-4 flex items-center justify-between gap-3">
              <div className="min-w-0">
                <div className="text-xs text-fg-muted">Enabled Programs</div>
                <div className="text-2xl font-semibold text-fg tabular-nums mt-1">
                  {stats.enabledCount}{" "}
                  <span className="text-xs font-normal text-fg-muted">
                    / {stats.totalCount}
                  </span>
                </div>
              </div>
              <div className="w-10 h-10 rounded-xl bg-brand-soft border border-brand/25 text-brand flex items-center justify-center shrink-0">
                <Layers className="w-5 h-5" aria-hidden="true" />
              </div>
            </div>
          </MotionItem>

          <MotionItem>
            <div className="rounded-2xl bg-surface border border-line p-4 flex items-center justify-between gap-3">
              <div className="min-w-0">
                <div className="text-xs text-fg-muted">Active Academic Units</div>
                <div className="text-2xl font-semibold text-fg tabular-nums mt-1">
                  {stats.totalUnits}
                </div>
              </div>
              <div className="w-10 h-10 rounded-xl bg-surface-2 border border-line text-fg-muted flex items-center justify-center shrink-0">
                <Building2 className="w-5 h-5" aria-hidden="true" />
              </div>
            </div>
          </MotionItem>

          <MotionItem>
            <div className="rounded-2xl bg-surface border border-line p-4 flex items-center justify-between gap-3">
              <div className="min-w-0">
                <div className="text-xs text-fg-muted">Advising-Enabled Tiers</div>
                <div className="text-2xl font-semibold text-fg tabular-nums mt-1">
                  {stats.openOrHybridCount}
                </div>
              </div>
              <div className="w-10 h-10 rounded-xl bg-success-light border border-success/25 text-success flex items-center justify-center shrink-0">
                <Unlock className="w-5 h-5" aria-hidden="true" />
              </div>
            </div>
          </MotionItem>

          <MotionItem>
            <div className="rounded-2xl bg-surface border border-line p-4 flex items-center justify-between gap-3">
              <div className="min-w-0">
                <div className="text-xs text-fg-muted">Active Campus Preset</div>
                <div className="text-sm font-semibold text-fg truncate mt-2">
                  {INSTITUTION_PRESETS[currentPreset]?.label || "Custom"}
                </div>
              </div>
              <div className="w-10 h-10 rounded-xl bg-surface-2 border border-line text-brand flex items-center justify-center shrink-0">
                <CheckCircle2 className="w-5 h-5" aria-hidden="true" />
              </div>
            </div>
          </MotionItem>
        </MotionStagger>

        {/* Institution Preset Bar */}
        <MotionSection delay={0.04}>
          <InstitutionPresetBar
            programs={programs}
            currentPreset={currentPreset}
            onApplyPreset={handleApplyPreset}
          />
        </MotionSection>

        {/* Programs Grid */}
        <MotionSection delay={0.08} className="space-y-3">
          <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-2">
            <div>
              <h2 className="text-base font-semibold text-fg tracking-tight">
                Educational Programs ({programs.length})
              </h2>
              <p className="text-xs text-fg-muted">
                Toggle individual tiers ON/OFF or click Configure to tune credit caps, GPA scale, and billing rates.
              </p>
            </div>
          </div>

          <div className="grid grid-cols-1 lg:grid-cols-2 gap-4">
            {programs.map((program) => (
              <ProgramCard
                key={program.id}
                program={program}
                unitsCount={departmentsCountByProg[program.id] ?? 0}
                studentsCount={studentsCountByProg[program.id] ?? 0}
                onToggle={handleToggleProgram}
                onConfigure={(p) => setEditingProgram(p)}
                onSeedStarter={(p) => setSeedModalProgram(p)}
              />
            ))}
          </div>
        </MotionSection>

        <ProgramConfigModal
          program={editingProgram}
          onClose={() => setEditingProgram(null)}
          onSave={handleSaveConfig}
        />

        <ProgramSeedModal
          program={seedModalProgram}
          onClose={() => setSeedModalProgram(null)}
          onConfirmSeed={handleConfirmSeed}
        />

        <CreateCustomProgramModal
          open={isCreateOpen}
          onClose={() => setIsCreateOpen(false)}
          onCreate={handleCreateCustom}
        />
      </div>
    </SuperAdminGate>
  );
}
