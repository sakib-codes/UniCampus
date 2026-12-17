"use client";

import { memo } from "react";
import { AlertCircle, Printer, School } from "lucide-react";
import { Button, Modal } from "@/components/ui";
import { useInstitutionBranding } from "@/hooks/useInstitutionBranding";
import type { GradingScale } from "@/types/admin";
import {
  formatGpaForScale,
  getGradeScaleLegend,
} from "@/lib/gradingEngine";
import {
  semesterMilestones,
  type CourseRecord,
  type SemesterMilestone,
} from "./progressData";

interface TranscriptPreviewModalProps {
  isOpen: boolean;
  transcriptSemester: string;
  transcriptCourses: CourseRecord[];
  activeTranscriptMilestone?: SemesterMilestone;
  milestones?: SemesterMilestone[];
  isHoldRestricted?: boolean;
  holdReason?: string | null;
  studentName?: string;
  studentId?: string;
  programName?: string;
  departmentName?: string;
  cgpa?: number;
  gradingScale?: GradingScale;
  studentIdLabel?: string;
  termLabel?: string;
  termLabelPlural?: string;
  termLabels?: string[];
  courseLabel?: string;
  onClose: () => void;
  onSelectSemester: (semesterId: string) => void;
  onPrint: () => void;
}

function resolveTranscriptTermLabel(
  course: CourseRecord,
  termLabel: string,
  termLabels?: string[]
): string {
  const raw = course.rawSemesterName?.trim();
  if (raw) return raw;
  const match = /^sem-(\d+)$/.exec(course.semester.trim());
  if (match && termLabels && termLabels.length > 0) {
    const idx = parseInt(match[1], 10);
    const fromProgram = idx >= 1 ? termLabels[idx - 1]?.trim() : undefined;
    if (fromProgram) return fromProgram;
  }
  return course.semester.replace("sem-", `${termLabel} `);
}

export const TranscriptPreviewModal = memo(function TranscriptPreviewModal({
  isOpen,
  transcriptSemester,
  transcriptCourses,
  activeTranscriptMilestone,
  milestones,
  isHoldRestricted = false,
  holdReason = null,
  studentName = "",
  studentId = "",
  programName = "Academic Program",
  departmentName = "Academic Department",
  cgpa = 0,
  gradingScale = "cgpa_4",
  studentIdLabel = "Student ID",
  termLabel = "Semester",
  termLabelPlural,
  termLabels,
  courseLabel = "Course",
  onClose,
  onSelectSemester,
  onPrint,
}: TranscriptPreviewModalProps) {
  const branding = useInstitutionBranding();

  const isGpa5 = gradingScale === "gpa_5";
  const gradeLegend = getGradeScaleLegend(gradingScale);
  const effectiveMilestones = milestones ?? semesterMilestones;
  const resolvedTermLabelPlural =
    termLabelPlural?.trim() ||
    (termLabel.endsWith("s") || termLabel.endsWith("S")
      ? `${termLabel}es`
      : `${termLabel}s`);

  return (
    <Modal
      open={isOpen}
      onClose={onClose}
      className="max-w-3xl"
      icon={
        branding.logoUrl ? (
          // eslint-disable-next-line @next/next/no-img-element
          <img
            src={branding.logoUrl}
            alt={branding.name}
            className="w-full h-full object-contain p-1"
          />
        ) : (
          <School className="w-5 h-5" aria-hidden="true" />
        )
      }
      title={`${branding.name} — Official Academic Grade Sheet`}
      description={`${branding.tagline} • Issued for ${studentName}`}
      footer={
        <div className="w-full flex items-center justify-between text-xs font-sans gap-3 flex-wrap">
          <div>
            <span className="text-fg-muted">Status: </span>
            {isHoldRestricted ? (
              <span className="text-danger font-semibold">
                Official Issuance Blocked — Active Hold
              </span>
            ) : (
              <span className="text-success font-semibold">
                Official Digital Copy Verified · {branding.shortName}
              </span>
            )}
          </div>
          <div className="flex items-center gap-3">
            <span className="text-fg-muted font-medium hidden sm:inline">
              {isGpa5
                ? `Controller of Examinations · ${branding.name}`
                : `Dean, ${departmentName}`}
            </span>
            <Button
              variant="primary"
              size="sm"
              disabled={isHoldRestricted}
              leftIcon={<Printer className="w-3.5 h-3.5" />}
              onClick={onPrint}
            >
              Print PDF
            </Button>
          </div>
        </div>
      }
    >
            {isHoldRestricted && (
              <div className="mb-4 p-3.5 rounded-xl bg-danger-light border border-danger/30 text-xs text-danger flex items-start gap-2.5">
                <AlertCircle className="w-4 h-4 shrink-0 mt-0.5" />
                <div>
                  <div className="font-semibold">
                    Official Transcript Issuance Blocked
                  </div>
                  <p className="text-fg mt-0.5">
                    {holdReason ||
                      "An active academic or financial hold prevents printing or exporting official academic transcripts."}
                  </p>
                </div>
              </div>
            )}

            <div className="my-4 p-4 rounded-2xl bg-surface-2 border border-line grid grid-cols-2 md:grid-cols-4 gap-3 text-xs font-sans">
              <div>
                <span className="text-fg-muted block text-xs font-semibold uppercase">
                  Student Name
                </span>
                <span className="text-fg font-semibold text-sm">{studentName}</span>
              </div>
              <div>
                <span className="text-fg-muted block text-xs font-semibold uppercase">
                  {studentIdLabel}
                </span>
                <span className="font-mono text-brand font-semibold text-sm">
                  {studentId}
                </span>
              </div>
              <div>
                <span className="text-fg-muted block text-xs font-semibold uppercase">
                  Program
                </span>
                <span className="text-fg font-semibold text-sm">{programName}</span>
              </div>
              <div>
                <span className="text-fg-muted block text-xs font-semibold uppercase">
                  {isGpa5 ? "Cumulative GPA" : "Cumulative CGPA"}
                </span>
                <span className="text-success font-semibold text-sm tabular-nums">
                  {formatGpaForScale(cgpa, gradingScale)}
                </span>
              </div>
            </div>

            <div className="flex items-center justify-between gap-2 mb-3 flex-wrap">
              <div className="flex items-center gap-1.5 overflow-x-auto pb-1 custom-scrollbar">
                <button
                  type="button"
                  onClick={() => onSelectSemester("all")}
                  className={`px-3 py-1.5 rounded-lg text-xs font-sans font-semibold transition-colors cursor-pointer whitespace-nowrap focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand ${
                    transcriptSemester === "all"
                      ? "bg-brand text-on-brand"
                      : "bg-surface-2 text-fg-muted hover:text-fg border border-line"
                  }`}
                >
                  All {resolvedTermLabelPlural} (Cumulative)
                </button>
                {effectiveMilestones.map((m) => (
                  <button
                    key={m.id}
                    type="button"
                    onClick={() => onSelectSemester(m.id)}
                    className={`px-2.5 py-1.5 rounded-lg text-xs font-sans font-semibold transition-colors cursor-pointer whitespace-nowrap focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand ${
                      transcriptSemester === m.id
                        ? "bg-brand text-on-brand"
                        : "bg-surface-2 text-fg-muted hover:text-fg border border-line"
                    }`}
                  >
                    {m.termShort}
                  </button>
                ))}
              </div>

              {activeTranscriptMilestone && !isGpa5 && (
                <div className="flex items-center gap-2 font-sans text-xs tabular-nums">
                  <span className="px-2 py-0.5 rounded bg-brand-soft text-brand font-semibold border border-brand/20">
                    Term SGPA: {activeTranscriptMilestone.sgpa.toFixed(2)}
                  </span>
                  <span className="px-2 py-0.5 rounded bg-surface-2 text-fg font-medium border border-line">
                    {activeTranscriptMilestone.credits.toFixed(1)} Credits
                  </span>
                </div>
              )}
            </div>

            <div className="overflow-x-auto border border-line rounded-xl">
              <table className="w-full text-left border-collapse text-xs">
                <thead>
                  <tr className="bg-surface-2 font-sans text-xs text-fg-muted border-b border-line">
                    <th className="py-2.5 px-3 font-semibold">Code</th>
                    <th className="py-2.5 px-3 font-semibold">{courseLabel} Title</th>
                    {!isGpa5 && (
                      <th className="py-2.5 px-3 text-right font-semibold">Cr</th>
                    )}
                    <th className="py-2.5 px-3 text-center font-semibold">Grade</th>
                    <th className="py-2.5 px-3 text-right font-semibold">Point</th>
                    <th className="py-2.5 px-3 text-center font-semibold">{termLabel}</th>
                  </tr>
                </thead>
                <tbody className="divide-y divide-line font-sans tabular-nums">
                  {transcriptCourses.length === 0 ? (
                    <tr>
                      <td
                        colSpan={isGpa5 ? 5 : 6}
                        className="py-8 text-center text-fg-muted"
                      >
                        No published course grades available for this selection yet.
                      </td>
                    </tr>
                  ) : (
                    transcriptCourses.map((c, idx) => (
                      <tr
                        key={`${c.code}-${c.semester}-${c.examTermId || c.examTermName || ""}-${idx}`}
                        className="hover:bg-surface-2/70 transition-colors"
                      >
                        <td className="py-2.5 px-3 font-mono font-semibold text-brand">
                          {c.code}
                        </td>
                        <td className="py-2.5 px-3 font-medium text-fg">{c.name}</td>
                        {!isGpa5 && (
                          <td className="py-2.5 px-3 text-right font-semibold text-fg">
                            {c.credits.toFixed(1)}
                          </td>
                        )}
                        <td className="py-2.5 px-3 text-center font-semibold">
                          {c.grade === "A+" ? (
                            <span className="text-success">{c.grade}</span>
                          ) : c.grade.startsWith("A") ? (
                            <span className="text-brand">{c.grade}</span>
                          ) : c.grade === "F" ? (
                            <span className="text-danger">{c.grade}</span>
                          ) : c.grade === "Not Graded" ? (
                            <span className="text-fg-muted">{c.grade}</span>
                          ) : (
                            <span className="text-warning">{c.grade}</span>
                          )}
                        </td>
                        <td className="py-2.5 px-3 text-right font-semibold text-fg">
                          {c.grade === "Not Graded" ? "—" : c.gradePoint.toFixed(2)}
                        </td>
                        <td className="py-2.5 px-3 text-center text-xs text-fg-muted">
                          {resolveTranscriptTermLabel(c, termLabel, termLabels)}
                        </td>
                      </tr>
                    ))
                  )}
                </tbody>
              </table>
            </div>

            {/* Scale-Appropriate Grading Legend */}
            <div className="mt-4 p-3.5 rounded-xl bg-surface-2 border border-line space-y-2">
              <div className="flex items-center justify-between text-xs">
                <span className="font-semibold text-fg">
                  {isGpa5
                    ? "Bangladesh National Board Grading Scale (GPA 5.00)"
                    : "UGC Uniform Grading Scale (CGPA 4.00)"}
                </span>
                <span className="text-fg-muted tabular-nums">
                  {isGpa5 ? "Pass ≥ 33%" : "Pass ≥ 40%"}
                </span>
              </div>
              <div className="grid grid-cols-3 sm:grid-cols-5 md:grid-cols-7 gap-1.5 text-[11px] tabular-nums">
                {gradeLegend.map((band) => (
                  <div
                    key={band.letterGrade}
                    className="px-2 py-1 rounded-lg bg-surface border border-line text-center"
                  >
                    <span className="font-semibold text-fg">{band.letterGrade}</span>
                    <span className="text-fg-muted block">
                      {band.minMarks}–{band.maxMarks}% · {band.gpa.toFixed(2)}
                    </span>
                  </div>
                ))}
              </div>
            </div>
    </Modal>
  );
});
