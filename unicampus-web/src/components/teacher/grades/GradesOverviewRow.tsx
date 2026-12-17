"use client";

import React, { useState } from "react";
import { Award, BookOpen, Calendar, ChevronDown, Users } from "lucide-react";
import type { GradingScale } from "@/types/admin";
import {
  BD_SPLIT_PRESETS,
  COURSE_OPTIONS,
  SEMESTER_OPTIONS,
  type BdAssessmentLimits,
  type BdSplitPresetKey,
  type StudentMarkEntry,
} from "./gradesData";

export interface GradesOverviewRowProps {
  selectedCourse: string;
  onSelectCourse: (course: string) => void;
  selectedSemester: string;
  onSelectSemester: (semester: string) => void;
  selectedSection?: string;
  onSelectSection?: (section: string) => void;
  sectionOptions?: readonly string[];
  enrolledCount: number;
  rows?: StudentMarkEntry[];
  courseOptions?: readonly string[];
  semesterOptions?: readonly string[];
  examTermOptions?: { value: string; label: string }[];
  selectedExamTermId?: string;
  onSelectExamTerm?: (id: string) => void;
  gradingScale?: GradingScale;
  bdLimits?: BdAssessmentLimits;
  bdPresetKey?: BdSplitPresetKey;
  onSelectBdPreset?: (key: BdSplitPresetKey) => void;
}

export function GradesOverviewRow({
  selectedCourse,
  onSelectCourse,
  selectedSemester,
  onSelectSemester,
  selectedSection = "Section A",
  onSelectSection,
  sectionOptions = ["Section A"],
  enrolledCount,
  rows = [],
  courseOptions = COURSE_OPTIONS,
  semesterOptions = SEMESTER_OPTIONS,
  examTermOptions = [],
  selectedExamTermId = "",
  onSelectExamTerm,
  gradingScale = "cgpa_4",
  bdLimits = BD_SPLIT_PRESETS.standard_lab,
  bdPresetKey,
  onSelectBdPreset,
}: GradesOverviewRowProps) {
  const [courseDropdownOpen, setCourseDropdownOpen] = useState(false);
  const [semesterDropdownOpen, setSemesterDropdownOpen] = useState(false);
  const [sectionDropdownOpen, setSectionDropdownOpen] = useState(false);
  const [examTermDropdownOpen, setExamTermDropdownOpen] = useState(false);
  const activeExamTermLabel =
    examTermOptions.find((t) => t.value === selectedExamTermId)?.label ||
    examTermOptions[0]?.label ||
    "Exam Term";

  const totalRows = rows.length;
  const maxScale = gradingScale === "gpa_5" ? 5.0 : 4.0;
  const avgGpa =
    totalRows > 0
      ? rows.reduce((sum, r) => sum + (Number.isFinite(r.gpa) ? r.gpa : 0), 0) /
        totalRows
      : 0;
  const passingCount = rows.filter((r) => r.gpa > 0).length;
  const passingRate = totalRows > 0 ? (passingCount / totalRows) * 100 : 0;
  const meanRatio = Math.min(1, Math.max(0, avgGpa / maxScale));
  const meanSvgX = Math.round(30 + meanRatio * 260);
  const meanLeftPct = Math.round(14 + meanRatio * 72);

  const countAPlus = rows.filter((r) => r.letterGrade === "A+").length;
  const countA = rows.filter((r) => r.letterGrade === "A").length;
  const countAMinus = rows.filter((r) => r.letterGrade === "A-").length;
  const countBPlus = rows.filter((r) => r.letterGrade === "B+").length;
  const countB = rows.filter((r) => r.letterGrade === "B").length;
  const countCD = rows.filter(
    (r) => r.letterGrade === "C" || r.letterGrade === "D"
  ).length;
  const countF = rows.filter((r) => r.letterGrade === "F").length;
  const countOther = rows.filter(
    (r) => !["A+", "A", "A-", "B+", "B"].includes(r.letterGrade)
  ).length;
  const activePresetKey = bdPresetKey ?? bdLimits.key;

  return (
    <section className="grid grid-cols-1 lg:grid-cols-12 gap-5 items-stretch">
      {/* LEFT CARD (65% / col-span-8): COURSE & WEIGHTS */}
      <div className="lg:col-span-8 bg-surface rounded-2xl p-5 sm:p-6 border border-line flex flex-col justify-between relative">
        <div>
          <div className="flex flex-wrap items-start justify-between gap-3 mb-2">
            <div>
              <span className="font-sans text-xs font-semibold text-brand">
                Course Assessment Matrix
              </span>
              <h1 className="font-semibold text-xl sm:text-2xl text-fg tracking-tight mt-0.5">
                Gradebook &amp; Marks Entry Matrix
              </h1>
            </div>
            <span className="inline-flex items-center gap-1.5 px-3 py-1 rounded-full bg-success-light border border-success/25 text-success font-sans text-xs font-semibold">
              <span className="w-2 h-2 rounded-full bg-success" aria-hidden="true" />
              <span>{selectedSection} Active</span>
            </span>
          </div>

          {/* Interactive Dropdown Selectors */}
          <div className="flex flex-wrap items-center gap-3 mb-5 mt-4">
            {/* Course Selector Dropdown */}
            <div className="relative">
              <button
                type="button"
                onClick={() => {
                  setCourseDropdownOpen((prev) => !prev);
                  setSemesterDropdownOpen(false);
                  setSectionDropdownOpen(false);
                  setExamTermDropdownOpen(false);
                }}
                aria-expanded={courseDropdownOpen}
                className="flex items-center gap-2 h-10 px-3.5 rounded-xl bg-surface-2 border border-line hover:border-brand/60 text-xs font-semibold cursor-pointer transition-colors outline-none focus:outline-none focus:border-brand focus:ring-2 focus:ring-brand/15"
              >
                <BookOpen className="w-3.5 h-3.5 text-brand shrink-0" aria-hidden="true" />
                <span className={selectedCourse ? "text-fg truncate max-w-[220px]" : "text-fg-muted"}>
                  {selectedCourse || "No courses assigned"}
                </span>
                <ChevronDown className="w-3.5 h-3.5 text-fg-muted ml-0.5 shrink-0" aria-hidden="true" />
              </button>
              {courseDropdownOpen && (
                <div className="absolute left-0 mt-1.5 w-72 max-w-[calc(100vw-2rem)] rounded-2xl bg-surface border border-line shadow-lg z-30 p-1.5">
                  {courseOptions.length === 0 ? (
                    <div className="px-3 py-2.5 text-xs text-fg-muted text-center">
                      No courses assigned yet
                    </div>
                  ) : (
                    courseOptions.map((course) => (
                      <button
                        key={course}
                        type="button"
                        onClick={() => {
                          onSelectCourse(course);
                          setCourseDropdownOpen(false);
                        }}
                        className={`w-full text-left px-3 py-2 rounded-xl text-xs font-medium transition-colors cursor-pointer outline-none focus:outline-none focus:ring-2 focus:ring-brand/20 ${
                          selectedCourse === course
                            ? "bg-brand-soft text-brand font-semibold"
                            : "text-fg-muted hover:bg-surface-2 hover:text-fg"
                        }`}
                      >
                        {course}
                      </button>
                    ))
                  )}
                </div>
              )}
            </div>

            {/* Semester Selector Dropdown */}
            <div className="relative">
              <button
                type="button"
                onClick={() => {
                  setSemesterDropdownOpen((prev) => !prev);
                  setCourseDropdownOpen(false);
                  setSectionDropdownOpen(false);
                  setExamTermDropdownOpen(false);
                }}
                aria-expanded={semesterDropdownOpen}
                className="flex items-center gap-2 h-10 px-3.5 rounded-xl bg-surface-2 border border-line hover:border-brand/60 text-xs font-semibold cursor-pointer transition-colors outline-none focus:outline-none focus:border-brand focus:ring-2 focus:ring-brand/15"
              >
                <Calendar className="w-3.5 h-3.5 text-brand shrink-0" aria-hidden="true" />
                <span className={selectedSemester ? "text-fg" : "text-fg-muted"}>
                  {selectedSemester || "No semester"}
                </span>
                <ChevronDown className="w-3.5 h-3.5 text-fg-muted ml-0.5 shrink-0" aria-hidden="true" />
              </button>
              {semesterDropdownOpen && (
                <div className="absolute left-0 mt-1.5 w-56 max-w-[calc(100vw-2rem)] rounded-2xl bg-surface border border-line shadow-lg z-30 p-1.5">
                  {semesterOptions.length === 0 ? (
                    <div className="px-3 py-2.5 text-xs text-fg-muted text-center">
                      No semesters available
                    </div>
                  ) : (
                    semesterOptions.map((sem) => (
                      <button
                        key={sem}
                        type="button"
                        onClick={() => {
                          onSelectSemester(sem);
                          setSemesterDropdownOpen(false);
                        }}
                        className={`w-full text-left px-3 py-2 rounded-xl text-xs font-medium transition-colors cursor-pointer outline-none focus:outline-none focus:ring-2 focus:ring-brand/20 ${
                          selectedSemester === sem
                            ? "bg-brand-soft text-brand font-semibold"
                            : "text-fg-muted hover:bg-surface-2 hover:text-fg"
                        }`}
                      >
                        {sem}
                      </button>
                    ))
                  )}
                </div>
              )}
            </div>

            {/* Section Selector Dropdown */}
            {onSelectSection && sectionOptions.length > 0 && (
              <div className="relative">
                <button
                  type="button"
                  onClick={() => {
                    setSectionDropdownOpen((prev) => !prev);
                    setCourseDropdownOpen(false);
                    setSemesterDropdownOpen(false);
                    setExamTermDropdownOpen(false);
                  }}
                  aria-expanded={sectionDropdownOpen}
                  className="flex items-center gap-2 min-h-[44px] px-3.5 py-2 rounded-xl bg-surface-2 border border-line hover:border-brand/60 text-fg text-xs font-semibold cursor-pointer transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
                >
                  <Users className="w-3.5 h-3.5 text-brand" aria-hidden="true" />
                  <span>{selectedSection}</span>
                  <ChevronDown className="w-3.5 h-3.5 text-fg-muted ml-1" aria-hidden="true" />
                </button>
                {sectionDropdownOpen && (
                  <div className="absolute left-0 mt-1.5 w-48 max-w-[calc(100vw-2rem)] rounded-2xl bg-surface-2 border border-line shadow-lg z-30 p-1.5">
                    {sectionOptions.map((sec) => (
                      <button
                        key={sec}
                        type="button"
                        onClick={() => {
                          onSelectSection(sec);
                          setSectionDropdownOpen(false);
                        }}
                        className={`w-full text-left px-3 py-2 rounded-xl text-xs font-medium transition-colors cursor-pointer focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand ${
                          selectedSection === sec
                            ? "bg-brand-soft text-brand font-semibold"
                            : "text-fg-muted hover:bg-surface hover:text-fg"
                        }`}
                      >
                        {sec}
                      </button>
                    ))}
                  </div>
                )}
              </div>
            )}

            {/* Exam Term Selector Dropdown */}
            {examTermOptions.length > 0 && onSelectExamTerm && (
              <div className="relative">
                <button
                  type="button"
                  onClick={() => {
                    setExamTermDropdownOpen((prev) => !prev);
                    setCourseDropdownOpen(false);
                    setSemesterDropdownOpen(false);
                    setSectionDropdownOpen(false);
                  }}
                  aria-expanded={examTermDropdownOpen}
                  className="flex items-center gap-2 min-h-[40px] px-3.5 py-2 rounded-xl bg-surface-2 border border-line hover:border-brand/60 text-fg text-xs font-semibold cursor-pointer transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
                >
                  <Award className="w-3.5 h-3.5 text-brand" aria-hidden="true" />
                  <span>{activeExamTermLabel}</span>
                  <ChevronDown className="w-3.5 h-3.5 text-fg-muted ml-1" aria-hidden="true" />
                </button>
                {examTermDropdownOpen && (
                  <div className="absolute left-0 mt-1.5 w-64 max-w-[calc(100vw-2rem)] rounded-2xl bg-surface-2 border border-line shadow-lg z-30 p-1.5">
                    {examTermOptions.map((term) => (
                      <button
                        key={term.value}
                        type="button"
                        onClick={() => {
                          onSelectExamTerm(term.value);
                          setExamTermDropdownOpen(false);
                        }}
                        className={`w-full text-left px-3 py-2 rounded-xl text-xs font-medium transition-colors cursor-pointer focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand ${
                          selectedExamTermId === term.value
                            ? "bg-brand-soft text-brand font-semibold"
                            : "text-fg-muted hover:bg-surface hover:text-fg"
                        }`}
                      >
                        {term.label}
                      </button>
                    ))}
                  </div>
                )}
              </div>
            )}
          </div>
        </div>

        {/* Assessment Weight Breakdown Pills */}
        <div className="pt-4 border-t border-line">
          <div className="flex flex-wrap items-center justify-between gap-2 mb-2.5">
            <span className="font-sans text-xs font-semibold text-fg-muted">
              Grading Policy &amp; Weights
            </span>
            <div className="flex items-center gap-2 flex-wrap">
              {gradingScale === "gpa_5" && onSelectBdPreset && (
                <select
                  aria-label="BD assessment weight preset"
                  value={activePresetKey}
                  onChange={(e) => onSelectBdPreset(e.target.value as BdSplitPresetKey)}
                  className="h-8 px-2.5 rounded-lg bg-surface-2 border border-line text-xs font-medium text-fg outline-none focus:border-brand"
                >
                  {Object.values(BD_SPLIT_PRESETS).map((preset) => (
                    <option key={preset.key} value={preset.key}>
                      {preset.label}
                    </option>
                  ))}
                </select>
              )}
              <span className="font-sans text-xs font-semibold text-brand tabular-nums">
                {gradingScale === "gpa_5"
                  ? "BD Board 5.00 · 33% Separate Pass"
                  : "100% Normalized Basis"}
              </span>
            </div>
          </div>
          {gradingScale === "gpa_5" ? (
            <div className="grid grid-cols-2 sm:grid-cols-4 gap-2.5">
              <div className="p-2.5 rounded-2xl bg-surface-2 border border-line flex flex-col justify-between">
                <span className="font-sans text-xs font-medium text-fg-muted">
                  Class Test
                </span>
                <div className="flex items-baseline justify-between mt-1">
                  <span className="font-semibold text-base text-fg tabular-nums">
                    {bdLimits.classTest}%
                  </span>
                  <span className="font-sans text-xs text-fg-muted tabular-nums">
                    {bdLimits.classTest > 0 ? `Max ${bdLimits.classTest}` : "N/A (0)"}
                  </span>
                </div>
              </div>
              <div className="p-2.5 rounded-2xl bg-surface-2 border border-line flex flex-col justify-between">
                <span className="font-sans text-xs font-medium text-fg-muted">
                  MCQ
                </span>
                <div className="flex items-baseline justify-between mt-1">
                  <span className="font-semibold text-base text-fg tabular-nums">
                    {bdLimits.mcq}%
                  </span>
                  <span className="font-sans text-xs text-fg-muted tabular-nums">
                    {bdLimits.mcq > 0
                      ? `Pass ≥ ${Math.ceil(bdLimits.mcq * 0.33)} / ${bdLimits.mcq}`
                      : "N/A (0)"}
                  </span>
                </div>
              </div>
              <div className="p-2.5 rounded-2xl bg-brand-soft border border-brand/35 flex flex-col justify-between">
                <span className="font-sans text-xs font-semibold text-brand">
                  CQ / Written
                </span>
                <div className="flex items-baseline justify-between mt-1">
                  <span className="font-semibold text-base text-brand tabular-nums">
                    {bdLimits.cq}%
                  </span>
                  <span className="font-sans text-xs text-brand/80 tabular-nums">
                    {bdLimits.cq > 0
                      ? `Pass ≥ ${Math.ceil(bdLimits.cq * 0.33)} / ${bdLimits.cq}`
                      : "N/A (0)"}
                  </span>
                </div>
              </div>
              <div className="p-2.5 rounded-2xl bg-surface-2 border border-line flex flex-col justify-between">
                <span className="font-sans text-xs font-medium text-fg-muted">
                  Practical
                </span>
                <div className="flex items-baseline justify-between mt-1">
                  <span className="font-semibold text-base text-fg tabular-nums">
                    {bdLimits.practical}%
                  </span>
                  <span className="font-sans text-xs text-fg-muted tabular-nums">
                    {bdLimits.practical > 0
                      ? `Pass ≥ ${Math.ceil(bdLimits.practical * 0.33)} / ${bdLimits.practical}`
                      : "N/A (0)"}
                  </span>
                </div>
              </div>
            </div>
          ) : (
          <div className="grid grid-cols-2 sm:grid-cols-5 gap-2.5">
            {/* Attendance */}
            <div className="p-2.5 rounded-2xl bg-surface-2 border border-line flex flex-col justify-between">
              <span className="font-sans text-xs font-medium text-fg-muted">
                Attendance
              </span>
              <div className="flex items-baseline justify-between mt-1">
                <span className="font-semibold text-base text-fg tabular-nums">
                  10%
                </span>
                <span className="font-sans text-xs text-fg-muted tabular-nums">
                  Max 10
                </span>
              </div>
            </div>

            {/* Quiz 1 */}
            <div className="p-2.5 rounded-2xl bg-surface-2 border border-line flex flex-col justify-between">
              <span className="font-sans text-xs font-medium text-fg-muted">
                Quiz 1
              </span>
              <div className="flex items-baseline justify-between mt-1">
                <span className="font-semibold text-base text-fg tabular-nums">
                  10%
                </span>
                <span className="font-sans text-xs text-fg-muted tabular-nums">
                  Max 10
                </span>
              </div>
            </div>

            {/* Midterm */}
            <div className="p-2.5 rounded-2xl bg-surface-2 border border-line flex flex-col justify-between">
              <span className="font-sans text-xs font-medium text-fg-muted">
                Midterm
              </span>
              <div className="flex items-baseline justify-between mt-1">
                <span className="font-semibold text-base text-fg tabular-nums">
                  25%
                </span>
                <span className="font-sans text-xs text-fg-muted tabular-nums">
                  Max 25
                </span>
              </div>
            </div>

            {/* Lab Sessional */}
            <div className="p-2.5 rounded-2xl bg-surface-2 border border-line flex flex-col justify-between">
              <span className="font-sans text-xs font-medium text-fg-muted">
                Lab
              </span>
              <div className="flex items-baseline justify-between mt-1">
                <span className="font-semibold text-base text-fg tabular-nums">
                  15%
                </span>
                <span className="font-sans text-xs text-fg-muted tabular-nums">
                  Max 15
                </span>
              </div>
            </div>

            {/* Final Exam (Highlight Pill) */}
            <div className="col-span-2 sm:col-span-1 p-2.5 rounded-2xl bg-brand-soft border border-brand/35 flex flex-col justify-between">
              <span className="font-sans text-xs font-semibold text-brand">
                Final Exam
              </span>
              <div className="flex items-baseline justify-between mt-1">
                <span className="font-semibold text-base text-brand tabular-nums">
                  40%
                </span>
                <span className="font-sans text-xs text-brand/80 tabular-nums">
                  Max 40
                </span>
              </div>
            </div>
          </div>
          )}
        </div>
      </div>

      {/* RIGHT CARD (35% / col-span-4): GRADE DISTRIBUTION */}
      <div className="lg:col-span-4 bg-surface rounded-2xl p-5 sm:p-6 border border-line flex flex-col justify-between">
        <div>
          <div className="flex items-center justify-between mb-1">
            <h2 className="font-semibold text-base sm:text-lg text-fg tracking-tight">
              Grade Distribution Summary
            </h2>
            <span className="font-sans text-xs font-semibold px-2 py-0.5 rounded-lg bg-surface-2 border border-line text-fg-muted tabular-nums">
              {enrolledCount} enrolled
            </span>
          </div>
          <div className="flex items-center gap-3 mb-3">
            <div>
              <span className="text-xs text-fg-muted">Class Avg GPA: </span>
              <span className="font-sans font-semibold text-sm text-fg tabular-nums">
                {totalRows > 0 ? avgGpa.toFixed(2) : "0.00"}
              </span>
            </div>
            <span className="text-line" aria-hidden="true">•</span>
            <div className="text-xs text-success font-semibold tabular-nums">
              Passing Rate {totalRows > 0 ? `${passingRate.toFixed(1)}%` : "0.0%"}
            </div>
          </div>

          {/* MINI SMOOTH BELL-CURVE AREA CHART */}
          <div className="relative h-28 w-full bg-surface-2 rounded-2xl p-2 border border-line flex items-center justify-center overflow-hidden">
            <svg className="w-full h-full overflow-visible" preserveAspectRatio="none" viewBox="0 0 320 90" aria-hidden="true">
              <defs>
                <linearGradient id="bellGlow" x1="0" x2="0" y1="0" y2="1">
                  <stop offset="0%" stopColor="var(--brand)" stopOpacity="0.4" />
                  <stop offset="100%" stopColor="var(--brand)" stopOpacity="0.0" />
                </linearGradient>
              </defs>
              {/* Baseline */}
              <line stroke="currentColor" className="text-line" strokeDasharray="2 2" strokeWidth="1" x1="10" x2="310" y1="80" y2="80" />
              {/* Area Fill */}
              <path
                d="M 15 80 C 80 80, 110 75, 140 30 C 160 5, 185 5, 205 32 C 235 70, 275 80, 305 80 Z"
                fill="url(#bellGlow)"
              />
              {/* Smooth Curve Line */}
              <path
                d="M 15 80 C 80 80, 110 75, 140 30 C 160 5, 185 5, 205 32 C 235 70, 275 80, 305 80"
                fill="none"
                stroke="var(--brand)"
                strokeWidth="2.5"
              />
              {/* Dynamic Mean Indicator */}
              <line stroke="var(--brand)" strokeDasharray="3 3" strokeWidth="1.5" x1={meanSvgX} x2={meanSvgX} y1="12" y2="80" />
              <circle cx={meanSvgX} cy="12" fill="var(--brand)" r="3.5" />
            </svg>
            {/* Mean Indicator Pill */}
            <div
              className="absolute top-2 -translate-x-1/2 px-1.5 py-0.5 rounded bg-brand text-on-brand font-sans text-xs font-semibold tabular-nums"
              style={{ left: `${meanLeftPct}%` }}
            >
              μ = {totalRows > 0 ? avgGpa.toFixed(2) : "0.00"}
            </div>
          </div>
        </div>

        {/* Frequency Grade Badges Breakdown */}
        {gradingScale === "gpa_5" ? (
          <div className="grid grid-cols-2 sm:grid-cols-3 gap-2 mt-4 pt-3 border-t border-line">
            <div className="p-2 rounded-xl bg-surface-2 border border-success/25 flex items-center justify-between">
              <span className="font-sans text-xs font-semibold text-success">A+ (80-100%)</span>
              <span className="font-sans text-xs font-semibold text-fg tabular-nums">{countAPlus} st</span>
            </div>
            <div className="p-2 rounded-xl bg-surface-2 border border-brand/30 flex items-center justify-between">
              <span className="font-sans text-xs font-semibold text-brand">A (70-79%)</span>
              <span className="font-sans text-xs font-semibold text-fg tabular-nums">{countA} st</span>
            </div>
            <div className="p-2 rounded-xl bg-surface-2 border border-brand/20 flex items-center justify-between">
              <span className="font-sans text-xs font-semibold text-brand">A- (60-69%)</span>
              <span className="font-sans text-xs font-semibold text-fg tabular-nums">{countAMinus} st</span>
            </div>
            <div className="p-2 rounded-xl bg-surface-2 border border-warning/25 flex items-center justify-between">
              <span className="font-sans text-xs font-semibold text-warning">B (50-59%)</span>
              <span className="font-sans text-xs font-semibold text-fg tabular-nums">{countB} st</span>
            </div>
            <div className="p-2 rounded-xl bg-surface-2 border border-line flex items-center justify-between">
              <span className="font-sans text-xs font-semibold text-fg-muted">C/D (33-49%)</span>
              <span className="font-sans text-xs font-semibold text-fg tabular-nums">{countCD} st</span>
            </div>
            <div className="p-2 rounded-xl bg-surface-2 border border-danger/25 flex items-center justify-between">
              <span className="font-sans text-xs font-semibold text-danger">F (&lt;33%)</span>
              <span className="font-sans text-xs font-semibold text-fg tabular-nums">{countF} st</span>
            </div>
          </div>
        ) : (
          <div className="grid grid-cols-2 sm:grid-cols-3 gap-2 mt-4 pt-3 border-t border-line">
            <div className="p-2 rounded-xl bg-surface-2 border border-success/25 flex items-center justify-between">
              <span className="font-sans text-xs font-semibold text-success">A+ (80-100%)</span>
              <span className="font-sans text-xs font-semibold text-fg tabular-nums">{countAPlus} st</span>
            </div>
            <div className="p-2 rounded-xl bg-surface-2 border border-brand/30 flex items-center justify-between">
              <span className="font-sans text-xs font-semibold text-brand">A (75-79%)</span>
              <span className="font-sans text-xs font-semibold text-fg tabular-nums">{countA} st</span>
            </div>
            <div className="p-2 rounded-xl bg-surface-2 border border-brand/20 flex items-center justify-between">
              <span className="font-sans text-xs font-semibold text-brand">A- (70-74%)</span>
              <span className="font-sans text-xs font-semibold text-fg tabular-nums">{countAMinus} st</span>
            </div>
            <div className="p-2 rounded-xl bg-surface-2 border border-warning/25 flex items-center justify-between">
              <span className="font-sans text-xs font-semibold text-warning">B+ (65-69%)</span>
              <span className="font-sans text-xs font-semibold text-fg tabular-nums">{countBPlus} st</span>
            </div>
            <div className="p-2 rounded-xl bg-surface-2 border border-warning/25 flex items-center justify-between">
              <span className="font-sans text-xs font-semibold text-warning">B (60-64%)</span>
              <span className="font-sans text-xs font-semibold text-fg tabular-nums">{countB} st</span>
            </div>
            <div className="p-2 rounded-xl bg-surface-2 border border-line flex items-center justify-between">
              <span className="font-sans text-xs font-semibold text-fg-muted">C / Below</span>
              <span className="font-sans text-xs font-semibold text-fg tabular-nums">{countOther} st</span>
            </div>
          </div>
        )}
      </div>
    </section>
  );
}
