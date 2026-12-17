"use client";

import { Select } from "@/components/ui/Select";
import { Button, Modal } from "@/components/ui";

import { memo, useMemo } from "react";
import { RotateCcw, Sliders } from "lucide-react";
import type { GradingScale } from "@/types/admin";
import { getGradeScaleLegend } from "@/lib/gradingEngine";
import type { GradeScale, SimCourse } from "./progressData";

interface SimCourseRowProps {
  course: SimCourse;
  index: number;
  isGpa5?: boolean;
  gradeOptions: { value: string; label: string }[];
  onUpdateGrade: (index: number, grade: GradeScale) => void;
}

export const SimCourseRow = memo(function SimCourseRow({
  course,
  index,
  isGpa5 = false,
  gradeOptions,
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
          {course.isOptionalSubject
            ? "Optional (4th Subject)"
            : course.credits === 0
            ? isGpa5
              ? "Compulsory"
              : "Non-Credit"
            : `${course.credits} Credits`}
        </div>
      </div>

      <div className="flex items-center gap-1.5 shrink-0 w-32">
        <Select
          ariaLabel={`Target grade for ${course.code}`}
          value={course.grade}
          onChange={(val) => onUpdateGrade(index, val as GradeScale)}
          options={gradeOptions}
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
  baseCredits?: number;
  currentCgpa?: number;
  termLabel?: string;
  gradingScale?: GradingScale;
  onClose: () => void;
  onUpdateGrade: (index: number, grade: GradeScale) => void;
  onReset: () => void;
}

export const GpaSimulatorModal = memo(function GpaSimulatorModal({
  isOpen,
  simCourses,
  simulationResults,
  baseCredits = 0,
  currentCgpa = 0,
  termLabel = "Current Term",
  gradingScale = "cgpa_4",
  onClose,
  onUpdateGrade,
  onReset,
}: GpaSimulatorModalProps) {
  const isGpa5 = gradingScale === "gpa_5";
  const gradeOptions = useMemo(
    () =>
      getGradeScaleLegend(gradingScale).map((band) => ({
        value: band.letterGrade,
        label: `${band.letterGrade} (${band.gpa.toFixed(2)})`,
      })),
    [gradingScale]
  );

  return (
    <Modal
      open={isOpen}
      onClose={onClose}
      size="lg"
      icon={<Sliders className="w-4 h-4" aria-hidden="true" />}
      title="Interactive GPA Scenario Simulator"
      description={`Adjust target grades for ${termLabel} courses to calculate projected ${
        isGpa5 ? "Term GPA" : "SGPA"
      } and cumulative ${isGpa5 ? "GPA" : "CGPA"}.`}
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
                  {isGpa5 ? "Projected Term GPA" : "Projected SGPA"}
                </div>
                <div className="text-xl font-sans font-bold text-brand mt-0.5 tabular-nums">
                  {simulationResults.projectedSGPA}
                </div>
                <div className="text-xs text-fg-muted mt-0.5 tabular-nums">
                  {isGpa5
                    ? `${simCourses.length} Subjects`
                    : `${simulationResults.termCredits.toFixed(1)} Credits Term`}
                </div>
              </div>

              <div className="border-x border-line">
                <div className="text-xs font-sans text-fg-muted">
                  {isGpa5 ? "New Cumulative GPA" : "New Cumulative CGPA"}
                </div>
                <div className="text-xl font-sans font-bold text-fg mt-0.5 tabular-nums">
                  {simulationResults.simulatedCGPA}
                </div>
                <div className="text-xs text-fg-muted mt-0.5 tabular-nums">
                  {isGpa5
                    ? `Base ${baseCredits} + ${simCourses.length} Subj`
                    : `Base ${baseCredits} + ${simulationResults.termCredits} = ${
                        baseCredits + simulationResults.termCredits
                      } Cr`}
                </div>
              </div>

              <div>
                <div className="text-xs font-sans text-fg-muted">
                  {isGpa5 ? "GPA Trajectory" : "CGPA Trajectory"}
                </div>
                <div
                  className={`text-xl font-sans font-bold mt-0.5 tabular-nums ${
                    simulationResults.isPositive ? "text-success" : "text-warning"
                  }`}
                >
                  {simulationResults.cgpaDelta}
                </div>
                <div className="text-xs text-fg-muted mt-0.5 tabular-nums">
                  vs Current {currentCgpa.toFixed(2)}
                </div>
              </div>
            </div>

            <div className="space-y-2 max-h-60 overflow-y-auto pr-1">
              {simCourses.length === 0 ? (
                <div className="py-8 text-center text-xs text-fg-muted rounded-xl bg-surface-2 border border-line">
                  No enrolled courses available for this term to simulate yet.
                </div>
              ) : (
                simCourses.map((course, idx) => (
                  <SimCourseRow
                    key={`${course.code}-${idx}`}
                    course={course}
                    index={idx}
                    isGpa5={isGpa5}
                    gradeOptions={gradeOptions}
                    onUpdateGrade={onUpdateGrade}
                  />
                ))
              )}
            </div>
    </Modal>
  );
});
