"use client";

import { memo } from "react";
import { Award, BookOpen, Layers, ShieldCheck, TrendingUp } from "lucide-react";
import type { GradingScale } from "@/types/admin";
import { getMaxGpaForScale } from "@/lib/gradingEngine";

export interface ProgressKpiBentoProps {
  cgpa?: number;
  completedCredits?: number;
  totalCredits?: number;
  gradingScale?: GradingScale;
  subjectsEvaluated?: number;
  totalSubjects?: number;
  averagePercentage?: number;
  boardExamName?: string | null;
  termLabel?: string;
  isDemoMode?: boolean;
  activeCredits?: number;
  activeCourseCount?: number;
  passedCourseCount?: number;
  latestTermSgpa?: number | null;
  latestTermDelta?: number | null;
  latestTermLabel?: string;
}

export const ProgressKpiBento = memo(function ProgressKpiBento({
  cgpa = 3.78,
  completedCredits = 96,
  totalCredits = 144,
  gradingScale = "cgpa_4",
  subjectsEvaluated = 8,
  totalSubjects = 8,
  averagePercentage = 86,
  boardExamName = null,
  termLabel = "Current Term",
  isDemoMode = true,
  activeCredits = 15,
  activeCourseCount = 5,
  passedCourseCount = 8,
  latestTermSgpa = null,
  latestTermDelta = null,
  latestTermLabel,
}: ProgressKpiBentoProps = {}) {
  const isGpa5 = gradingScale === "gpa_5";
  const maxGpa = getMaxGpaForScale(gradingScale);
  const safeTotal = Math.max(1, totalCredits);
  const effectiveActiveCredits = isDemoMode ? 15 : activeCredits;
  const remainingCredits = Math.max(
    0,
    totalCredits - completedCredits - effectiveActiveCredits
  );
  const degreeCompletionPct = Math.min(
    100,
    Math.round((completedCredits / safeTotal) * 100)
  );
  const degreeCompletionWidth = `${Math.min(
    100,
    Math.round((completedCredits / safeTotal) * 1000) / 10
  ).toFixed(1)}%`;
  const activeCreditsWidth = `${Math.min(
    100,
    Math.round((effectiveActiveCredits / safeTotal) * 1000) / 10
  ).toFixed(1)}%`;
  const remainingCreditsWidth = `${Math.min(
    100,
    Math.round((remainingCredits / safeTotal) * 1000) / 10
  ).toFixed(1)}%`;
  const cgpaOffset = (
    301.59 *
    (1 - Math.min(maxGpa, Math.max(0, cgpa)) / maxGpa)
  ).toFixed(2);
  const safeTotalSubjects = Math.max(1, totalSubjects);
  const subjectEvalPct = Math.min(
    100,
    Math.round((subjectsEvaluated / safeTotalSubjects) * 100)
  );

  const honorLabel =
    !isDemoMode && subjectsEvaluated === 0
      ? "Awaiting Grades"
      : isGpa5
      ? cgpa >= 5.0
        ? "Golden A+"
        : cgpa >= 4.0
        ? "Merit List"
        : cgpa >= 1.0
        ? "Good Standing"
        : "Needs Review"
      : cgpa >= 3.5
      ? "Dean's List"
      : cgpa >= 2.0
      ? "Good Standing"
      : "Probation Watch";

  const forecastScore = isDemoMode
    ? isGpa5
      ? Math.min(5.0, cgpa || 4.85).toFixed(2)
      : "3.85"
    : latestTermSgpa != null
    ? latestTermSgpa.toFixed(2)
    : "—";

  return (
    <div className="w-full">
      <section className="grid grid-cols-1 md:grid-cols-2 lg:grid-cols-4 gap-4">
        {/* CARD 1: OVERALL GPA / CGPA (Radial Arc Gauge) */}
        <div className="bg-surface border border-line hover:border-brand/40 rounded-2xl p-5 transition-colors duration-150 flex flex-col justify-between">
          <div className="relative z-10 flex flex-col justify-between h-full">
            <div className="flex items-center justify-between gap-2">
              <span className="text-xs font-semibold text-fg tracking-tight">
                {isGpa5 ? "Overall GPA" : "Overall CGPA"}
              </span>
              <span className="px-2 py-0.5 rounded-md bg-surface-2 border border-line text-[11px] font-medium text-fg-muted tabular-nums">
                {isGpa5 ? "BD 5.00" : "UGC 4.00"}
              </span>
            </div>

            <div className="py-2.5 flex flex-col items-center justify-center relative">
              <div className="relative w-32 h-32 flex items-center justify-center">
                <svg className="w-full h-full -rotate-90" viewBox="0 0 120 120">
                  <circle
                    cx="60"
                    cy="60"
                    r="48"
                    fill="transparent"
                    stroke="currentColor"
                    strokeWidth="9"
                    className="text-surface-2"
                  />
                  <circle
                    cx="60"
                    cy="60"
                    r="48"
                    fill="transparent"
                    stroke="var(--brand)"
                    strokeWidth="9"
                    strokeDasharray="301.59"
                    strokeDashoffset={cgpaOffset}
                    strokeLinecap="round"
                    className="transition-[stroke-dashoffset] duration-1000"
                  />
                </svg>
                <div className="absolute inset-0 flex flex-col items-center justify-center text-center">
                  <span className="font-sans text-2xl font-semibold text-fg tracking-tight tabular-nums">
                    {cgpa.toFixed(2)}
                  </span>
                  <span className="font-sans text-xs text-fg-muted tabular-nums">
                    / {maxGpa.toFixed(2)}
                  </span>
                </div>
              </div>

              <div className="mt-2 flex items-center gap-1.5 px-2.5 py-0.5 rounded-full bg-success-light border border-success/25 text-success font-sans text-xs font-semibold">
                <ShieldCheck className="w-3.5 h-3.5" />
                <span>{honorLabel}</span>
              </div>
            </div>

            <div className="pt-2.5 border-t border-line flex items-center justify-between text-xs font-sans">
              <span className="text-fg-muted">
                {isGpa5
                  ? "Grading Standard"
                  : isDemoMode
                  ? "Cohort Standing"
                  : "Evaluated Courses"}
              </span>
              <span className="text-brand font-semibold tabular-nums">
                {isGpa5
                  ? "Pass ≥ 33% (D)"
                  : isDemoMode
                  ? "Rank #6 (Top 4.2%)"
                  : subjectsEvaluated > 0
                  ? `${subjectsEvaluated} Graded`
                  : "Not Graded Yet"}
              </span>
            </div>
          </div>
        </div>

        {/* CARD 2: SUBJECTS EVALUATED (GPA 5.00) OR DEGREE COMPLETION (CGPA 4.00) */}
        {isGpa5 ? (
          <div className="bg-surface border border-line hover:border-brand/40 rounded-2xl p-5 transition-colors duration-150 flex flex-col justify-between">
            <div className="relative z-10 flex flex-col justify-between h-full">
              <div className="flex items-center justify-between">
                <span className="text-xs font-semibold text-fg tracking-tight">
                  Subjects Evaluated
                </span>
                <BookOpen className="w-4 h-4 text-fg-muted" />
              </div>

              <div className="py-2">
                <div className="flex items-baseline gap-2">
                  <span className="text-3xl font-semibold text-fg leading-none tabular-nums">
                    {averagePercentage.toFixed(1)}%
                  </span>
                  <span className="font-sans text-xs text-success font-semibold bg-success-light px-2 py-0.5 rounded border border-success/20">
                    Avg Score
                  </span>
                </div>
                <div className="font-sans text-xs text-fg-muted mt-2 tabular-nums">
                  <span className="text-fg font-semibold">
                    {subjectsEvaluated} of {totalSubjects} subjects
                  </span>{" "}
                  evaluated
                </div>

                <div className="w-full bg-surface-2 h-2.5 rounded-full mt-3 overflow-hidden p-0.5 border border-line">
                  <div
                    className="bg-brand h-full rounded-full"
                    style={{ width: `${subjectEvalPct}%` }}
                  />
                </div>

                <div className="flex items-center justify-between mt-2.5 text-xs font-sans text-fg-muted tabular-nums">
                  <span>Assessment: CT + MCQ + CQ + Prac</span>
                  <span className="font-semibold text-fg">{subjectEvalPct}%</span>
                </div>
              </div>

              <div className="pt-2.5 border-t border-line flex items-center justify-between text-xs font-sans">
                <span className="text-fg-muted">Active Term</span>
                <span className="text-fg font-semibold">{termLabel}</span>
              </div>
            </div>
          </div>
        ) : (
          <div className="bg-surface border border-line hover:border-brand/40 rounded-2xl p-5 transition-colors duration-150 flex flex-col justify-between">
            <div className="relative z-10 flex flex-col justify-between h-full">
              <div className="flex items-center justify-between">
                <span className="text-xs font-semibold text-fg tracking-tight">
                  Degree Completion
                </span>
                <Layers className="w-4 h-4 text-fg-muted" />
              </div>

              <div className="py-2">
                <div className="flex items-baseline gap-2">
                  <span className="text-3xl font-semibold text-fg leading-none tabular-nums">
                    {degreeCompletionPct}%
                  </span>
                  <span className="font-sans text-xs text-success font-semibold bg-success-light px-2 py-0.5 rounded border border-success/20">
                    On Track
                  </span>
                </div>
                <div className="font-sans text-xs text-fg-muted mt-2 tabular-nums">
                  <span className="text-fg font-semibold">
                    {completedCredits} of {totalCredits} credits
                  </span>{" "}
                  fulfilled
                </div>

                <div className="w-full bg-surface-2 h-2.5 rounded-full mt-3 flex overflow-hidden p-0.5 border border-line">
                  <div
                    className="bg-brand h-full rounded-l-full"
                    style={{ width: degreeCompletionWidth }}
                    title={`Completed ${completedCredits} Credits`}
                  />
                  <div
                    className="bg-success h-full"
                    style={{
                      width: isDemoMode ? "10.4%" : activeCreditsWidth,
                    }}
                    title={`Active ${effectiveActiveCredits} Credits`}
                  />
                  <div
                    className="bg-line h-full rounded-r-full"
                    style={{
                      width: isDemoMode ? "22.9%" : remainingCreditsWidth,
                    }}
                    title="Remaining Credits"
                  />
                </div>

                <div className="flex items-center gap-3 mt-2.5 text-xs font-sans text-fg-muted tabular-nums">
                  <span className="flex items-center gap-1">
                    <span className="w-2 h-2 rounded-full bg-brand" /> Done ({completedCredits})
                  </span>
                  <span className="flex items-center gap-1">
                    <span className="w-2 h-2 rounded-full bg-success" /> Active ({effectiveActiveCredits})
                  </span>
                  <span className="flex items-center gap-1">
                    <span className="w-2 h-2 rounded-full bg-fg-subtle" /> Left ({remainingCredits})
                  </span>
                </div>
              </div>

              <div className="pt-2.5 border-t border-line flex items-center justify-between text-xs font-sans">
                <span className="text-fg-muted">Target Graduation</span>
                <span className="text-fg font-semibold tabular-nums">
                  {Math.max(0, totalCredits - completedCredits)} credits left
                </span>
              </div>
            </div>
          </div>
        )}

        {/* CARD 3: BOARD EXAM / PROMOTION READINESS (GPA 5.00) OR CREDIT DISTRIBUTION (CGPA 4.00) */}
        {isGpa5 ? (
          <div className="bg-surface border border-line hover:border-brand/40 rounded-2xl p-5 transition-colors duration-150 flex flex-col justify-between">
            <div className="relative z-10 flex flex-col justify-between h-full">
              <div className="flex items-center justify-between">
                <span className="text-xs font-semibold text-fg tracking-tight">
                  {boardExamName ? `${boardExamName} Readiness` : "Promotion Readiness"}
                </span>
                <Award className="w-4 h-4 text-brand" />
              </div>

              <div className="space-y-2.5 py-2">
                <div className="flex items-center justify-between text-xs">
                  <span className="text-fg font-medium">Target Milestone</span>
                  <span className="px-2 py-0.5 rounded-md bg-brand-soft text-brand border border-brand/25 font-semibold">
                    {boardExamName || "Annual Promotion"}
                  </span>
                </div>
                <div className="flex items-center justify-between text-xs">
                  <span className="text-fg-muted">Minimum Pass Marks</span>
                  <span className="font-semibold text-fg tabular-nums">33 / 100 (D)</span>
                </div>
                <div className="flex items-center justify-between text-xs">
                  <span className="text-fg-muted">A+ Threshold</span>
                  <span className="font-semibold text-success tabular-nums">80+ (5.00 GPA)</span>
                </div>
              </div>

              <div className="pt-2.5 border-t border-line flex items-center justify-between text-xs font-sans">
                <span className="text-fg-muted">Status</span>
                <span className="text-success font-semibold">
                  {cgpa >= 1.0 ? "Eligible for Promotion" : "Improvement Needed"}
                </span>
              </div>
            </div>
          </div>
        ) : (
          <div className="bg-surface border border-line hover:border-brand/40 rounded-2xl p-5 transition-colors duration-150 flex flex-col justify-between">
            <div className="relative z-10 flex flex-col justify-between h-full">
              <div className="flex items-center justify-between">
                <span className="text-xs font-semibold text-fg tracking-tight">
                  {isDemoMode ? "Credit Distribution" : "Course Completion Summary"}
                </span>
                <BookOpen className="w-4 h-4 text-fg-muted" />
              </div>

              {isDemoMode ? (
                <>
                  <div className="space-y-2.5 py-1">
                    <div>
                      <div className="flex justify-between items-center text-xs mb-1">
                        <span className="text-fg font-medium">Major Core</span>
                        <span className="font-sans text-xs text-brand font-semibold tabular-nums">
                          60 / 90{" "}
                          <span className="text-fg-muted font-normal">
                            ({Math.round((60 / 90) * 100)}%)
                          </span>
                        </span>
                      </div>
                      <div className="w-full bg-surface-2 h-1.5 rounded-full overflow-hidden border border-line">
                        <div className="bg-brand h-full rounded-full" style={{ width: "66.7%" }} />
                      </div>
                    </div>

                    <div>
                      <div className="flex justify-between items-center text-xs mb-1">
                        <span className="text-fg font-medium">General Electives</span>
                        <span className="font-sans text-xs text-info font-semibold tabular-nums">
                          20 / 30{" "}
                          <span className="text-fg-muted font-normal">
                            ({Math.round((20 / 30) * 100)}%)
                          </span>
                        </span>
                      </div>
                      <div className="w-full bg-surface-2 h-1.5 rounded-full overflow-hidden border border-line">
                        <div className="bg-info h-full rounded-full" style={{ width: "66.7%" }} />
                      </div>
                    </div>

                    <div>
                      <div className="flex justify-between items-center text-xs mb-1">
                        <span className="text-fg font-medium">Math &amp; Science</span>
                        <span className="font-sans text-xs text-success font-semibold tabular-nums">
                          16 / 24{" "}
                          <span className="text-fg-muted font-normal">
                            ({Math.round((16 / 24) * 100)}%)
                          </span>
                        </span>
                      </div>
                      <div className="w-full bg-surface-2 h-1.5 rounded-full overflow-hidden border border-line">
                        <div className="bg-success h-full rounded-full" style={{ width: "66.7%" }} />
                      </div>
                    </div>
                  </div>

                  <div className="pt-2.5 border-t border-line flex items-center justify-between text-xs font-sans">
                    <span className="text-fg-muted">Audit Requirement</span>
                    <span className="text-success font-semibold tabular-nums">
                      100% Core Prereqs Met
                    </span>
                  </div>
                </>
              ) : (
                <>
                  <div className="space-y-2.5 py-2">
                    <div className="flex items-center justify-between text-xs">
                      <span className="text-fg-muted">Published Courses</span>
                      <span className="font-semibold text-fg tabular-nums">
                        {subjectsEvaluated}
                      </span>
                    </div>
                    <div className="flex items-center justify-between text-xs">
                      <span className="text-fg-muted">Courses Passed</span>
                      <span className="font-semibold text-success tabular-nums">
                        {passedCourseCount}
                      </span>
                    </div>
                    <div className="flex items-center justify-between text-xs">
                      <span className="text-fg-muted">Active Credits</span>
                      <span className="font-semibold text-brand tabular-nums">
                        {effectiveActiveCredits.toFixed(1)} Cr
                      </span>
                    </div>
                  </div>

                  <div className="pt-2.5 border-t border-line flex items-center justify-between text-xs font-sans">
                    <span className="text-fg-muted">Audit Status</span>
                    <span
                      className={`font-semibold tabular-nums ${
                        subjectsEvaluated > 0 && passedCourseCount === subjectsEvaluated
                          ? "text-success"
                          : "text-fg-muted"
                      }`}
                    >
                      {subjectsEvaluated === 0
                        ? "Awaiting Grades"
                        : passedCourseCount === subjectsEvaluated
                        ? "All Graded Passed"
                        : `${subjectsEvaluated - passedCourseCount} Retake(s)`}
                    </span>
                  </div>
                </>
              )}
            </div>
          </div>
        )}

        {/* CARD 4: CURRENT TERM GPA / SGPA FORECAST */}
        <div className="bg-surface border border-line hover:border-brand/40 rounded-2xl p-5 transition-colors duration-150 flex flex-col justify-between">
          <div className="relative z-10 flex flex-col justify-between h-full">
            <div className="flex items-center justify-between">
              <span className="text-xs font-semibold text-fg tracking-tight">
                {isDemoMode
                  ? isGpa5
                    ? "Term GPA Projection"
                    : "SGPA Forecast"
                  : isGpa5
                  ? "Latest Term GPA"
                  : "Latest Term SGPA"}
              </span>
              <span className="font-sans text-xs bg-brand-soft text-brand border border-brand/20 px-2 py-0.5 rounded font-semibold tabular-nums">
                {isDemoMode
                  ? isGpa5
                    ? termLabel
                    : "Est. Term 6"
                  : latestTermLabel || termLabel}
              </span>
            </div>

            <div className="py-2">
              <div className="flex items-baseline gap-2">
                <span className="font-sans text-3xl font-semibold text-fg leading-none tabular-nums">
                  {forecastScore}
                </span>
                <span className="font-sans text-xs text-fg-muted tabular-nums">
                  / {maxGpa.toFixed(2)} {isDemoMode ? "est." : ""}
                </span>
              </div>

              <div className="mt-2.5 flex items-center gap-1.5">
                <span className="inline-flex items-center gap-1 px-2.5 py-0.5 rounded-full bg-success-light border border-success/25 text-success font-sans text-xs font-semibold tabular-nums">
                  <TrendingUp className="w-3 h-3" />
                  {isDemoMode
                    ? isGpa5
                      ? "Consistent A/A+ Trend"
                      : "+0.07 vs 5th Semester"
                    : latestTermDelta != null
                    ? `${latestTermDelta >= 0 ? "+" : ""}${latestTermDelta.toFixed(2)} vs prior term`
                    : latestTermSgpa != null
                    ? "Published Term Result"
                    : "Awaiting Published Term"}
                </span>
              </div>

              <p className="text-xs text-fg-muted mt-2 font-sans tabular-nums">
                {isDemoMode
                  ? isGpa5
                    ? `${totalSubjects} active subjects · Board Standard`
                    : "5 active courses · 15.0 credits"
                  : isGpa5
                  ? `${totalSubjects} published subjects · Board Standard`
                  : `${activeCourseCount} courses · ${effectiveActiveCredits.toFixed(1)} credits`}
              </p>
            </div>

            <div className="pt-2.5 border-t border-line flex items-center justify-between text-xs font-sans">
              <span className="text-fg-muted">
                {isGpa5 ? "Exam Benchmark" : isDemoMode ? "Midterm Benchmark" : "Term Standing"}
              </span>
              <span className="text-brand font-semibold">
                {isDemoMode
                  ? "All A/A+ range"
                  : subjectsEvaluated > 0
                  ? "Published Results"
                  : "Not Graded Yet"}
              </span>
            </div>
          </div>
        </div>
      </section>
    </div>
  );
});
