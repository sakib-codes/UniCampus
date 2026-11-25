"use client";

import React, { useState } from "react";
import { CheckCircle2, Layers, BookOpen } from "lucide-react";
import {
  BANGLADESH_PROGRAM_SEED_TEMPLATES,
  type AcademicProgram,
} from "@/lib/academicPrograms";
import { Switch } from "@/components/common/Switch";
import { Button, Modal } from "@/components/ui";

interface ProgramSeedModalProps {
  program: AcademicProgram | null;
  onClose: () => void;
  onConfirmSeed: (program: AcademicProgram, includeSubjects: boolean) => void;
}

export function ProgramSeedModal({
  program,
  onClose,
  onConfirmSeed,
}: ProgramSeedModalProps) {
  const [includeSubjects, setIncludeSubjects] = useState(true);
  const template = program
    ? BANGLADESH_PROGRAM_SEED_TEMPLATES[program.slug]
    : undefined;

  const totalSubjects =
    template?.units.reduce((sum, u) => sum + u.subjects.length, 0) ?? 0;

  return (
    <Modal
      open={Boolean(program && template)}
      onClose={onClose}
      size="md"
      title={template?.title || "Provision Starter Curriculum"}
      description={
        template?.description ||
        "Create standard Bangladesh classes, groups, and starter subjects in one click."
      }
      footer={
        <>
          <Button variant="ghost" size="sm" onClick={onClose}>
            Skip for Now
          </Button>
          <Button
            variant="primary"
            size="sm"
            leftIcon={<Layers className="w-4 h-4" />}
            onClick={() => {
              if (program) {
                onConfirmSeed(program, includeSubjects);
              }
            }}
          >
            Provision Starter Structure
          </Button>
        </>
      }
    >
      {template && (
        <div className="space-y-4">
          <div className="space-y-2">
            <div className="text-xs font-semibold text-fg flex items-center gap-1.5">
              <Layers className="w-3.5 h-3.5 text-brand" aria-hidden="true" />
              <span>
                Academic Units to Create ({template.units.length})
              </span>
            </div>
            <div className="space-y-2">
              {template.units.map((unit) => (
                <div
                  key={unit.code}
                  className="p-3 rounded-xl bg-surface-2 border border-line flex items-center justify-between gap-3"
                >
                  <div className="min-w-0">
                    <div className="flex items-center gap-2 flex-wrap">
                      <span className="font-mono text-xs font-semibold text-brand bg-surface px-2 py-0.5 rounded border border-line">
                        {unit.code}
                      </span>
                      <span className="text-xs font-semibold text-fg truncate">
                        {unit.name}
                      </span>
                    </div>
                    <p className="text-[11px] text-fg-muted mt-1 truncate">
                      Terms: {unit.termLabels.join(", ")}
                    </p>
                  </div>
                  <span className="text-[11px] font-medium text-fg-muted tabular-nums shrink-0">
                    {unit.subjects.length} subjects
                  </span>
                </div>
              ))}
            </div>
          </div>

          <div className="p-3.5 rounded-xl bg-surface-2 border border-line flex items-center justify-between gap-4">
            <div className="min-w-0">
              <div className="text-xs font-semibold text-fg flex items-center gap-1.5">
                <BookOpen className="w-3.5 h-3.5 text-brand" aria-hidden="true" />
                <span>Include NCTB Starter Subjects ({totalSubjects})</span>
              </div>
              <p className="text-[11px] text-fg-muted mt-0.5">
                Pre-populate core and optional 4th subjects for each class/group. You can edit or add more anytime.
              </p>
            </div>
            <Switch
              checked={includeSubjects}
              onChange={setIncludeSubjects}
              ariaLabel="Include NCTB starter subjects"
            />
          </div>

          <div className="flex items-center gap-2 text-xs text-success">
            <CheckCircle2 className="w-4 h-4 shrink-0" aria-hidden="true" />
            <span>
              Safe &amp; idempotent — existing units or subject codes will never be duplicated.
            </span>
          </div>
        </div>
      )}
    </Modal>
  );
}
