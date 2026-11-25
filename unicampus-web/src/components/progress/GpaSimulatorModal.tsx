"use client";

import { Select } from "@/components/ui/Select";
import { Button, Modal } from "@/components/ui";

import { memo } from "react";
import { RotateCcw, Sliders } from "lucide-react";
import type { GradeScale, SimCourse } from "./progressData";

interface SimCourseRowProps {
  course: SimCourse;
  index: number;
  onUpdateGrade: (index: number, grade: GradeScale) => void;
}

export const SimCourseRow = memo(function SimCourseRow({
  course,
  index,
  onUpdateGrade,
}: SimCourseRowProps) {
  return (
    <div className="p-2.5 rounded-xl bg-surface-2/70 border border-line flex items-center justify-between gap-3 text-xs">
      <div className="min-w-0">
        <div className="font-mono font-semibold text-brand">
          {course.code}
        </div>
        <div className="text-fg font-medium truncate max-w-[260px]">
          {course.name}
        </div>
        <div className="text-xs text-fg-muted font-sans tabular-nums">
          {course.credits} Credits
        </div>
      </div>

      <div className="flex items-center gap-1.5 shrink-0 w-32">
        <Select
          ariaLabel={`Target grade for ${course.code}`}
          value={course.grade}
          onChange={(val) => onUpdateGrade(index, val as GradeScale)}
          options={[
            { value: "A+", label: "A+ (4.00)" },
            { value: "A", label: "A (3.75)" },
            { value: "A-", label: "A- (3.50)" },
            { value: "B+", label: "B+ (3.25)" },
            { value: "B", label: "B (3.00)" },
            { value: "B-", label: "B- (2.75)" },
            { value: "C+", label: "C+ (2.50)" },
            { value: "C", label: "C (2.25)" },
            { value: "F", label: "F (0.00)" },
          ]}
          size="sm"
          variant="surface"
          menuAlign="right"
        />
      </div>
    </div>
  );
});

interface GpaSimulatorModalProps {
  isOpen: boolean;
  simCourses: SimCourse[];
  simulationResults: {
    termCredits: number;
    projectedSGPA: string;
    simulatedCGPA: string;
    cgpaDelta: string;
    isPositive: boolean;
  };
  onClose: () => void;
  onUpdateGrade: (index: number, grade: GradeScale) => void;
  onReset: () => void;
}

export const GpaSimulatorModal = memo(function GpaSimulatorModal({
  isOpen,
  simCourses,
  simulationResults,
  onClose,
  onUpdateGrade,
  onReset,
}: GpaSimulatorModalProps) {
  return (
    <Modal
      open={isOpen}
      onClose={onClose}
      size="lg"
      icon={<Sliders className="w-4 h-4" aria-hidden="true" />}
      title="Interactive GPA Scenario Simulator"
      description="Adjust target grades for 3rd Year · 6th Semester courses to calculate projected SGPA and cumulative CGPA."
      footer={
        <div className="w-full flex items-center justify-between gap-3">
          <Button
            variant="ghost"
            size="sm"
            leftIcon={<RotateCcw className="w-3.5 h-3.5" />}
            onClick={onReset}
          >
            Reset to Baseline
          </Button>
          <Button variant="primary" size="sm" onClick={onClose}>
            Done &amp; Close Simulator
          </Button>
        </div>
      }
    >
            <div className="mb-4 p-3.5 rounded-2xl bg-surface-2 border border-line grid grid-cols-3 gap-3 text-center">
              <div>
                <div className="text-xs font-sans text-fg-muted">
                  Projected SGPA
                </div>
                <div className="text-xl font-sans font-bold text-brand mt-0.5 tabular-nums">
                  {simulationResults.projectedSGPA}
                </div>
                <div className="text-xs text-fg-muted mt-0.5 tabular-nums">
                  {simulationResults.termCredits.toFixed(1)} Credits Term
                </div>
              </div>

              <div className="border-x border-line">
                <div className="text-xs font-sans text-fg-muted">
                  New Cumulative CGPA
                </div>
                <div className="text-xl font-sans font-bold text-fg mt-0.5 tabular-nums">
                  {simulationResults.simulatedCGPA}
                </div>
                <div className="text-xs text-fg-muted mt-0.5 tabular-nums">Base 96 + 15 = 111 Cr</div>
              </div>

              <div>
                <div className="text-xs font-sans text-fg-muted">
                  CGPA Trajectory
                </div>
                <div
                  className={`text-xl font-sans font-bold mt-0.5 tabular-nums ${
                    simulationResults.isPositive ? "text-success" : "text-warning"
                  }`}
                >
                  {simulationResults.cgpaDelta}
                </div>
                <div className="text-xs text-fg-muted mt-0.5 tabular-nums">vs Current 3.78</div>
              </div>
            </div>

            <div className="space-y-2 max-h-60 overflow-y-auto pr-1">
              {simCourses.map((course, idx) => (
                <SimCourseRow
                  key={course.code}
                  course={course}
                  index={idx}
                  onUpdateGrade={onUpdateGrade}
                />
              ))}
            </div>
    </Modal>
  );
});
