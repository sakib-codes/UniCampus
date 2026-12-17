"use client";

import React, { memo } from "react";
import {
  CheckCircle2,
  AlertCircle,
  Upload,
  Download,
  Lock,
  Search,
  X,
  ChevronLeft,
  ChevronRight,
} from "lucide-react";
import type { GradingScale } from "@/types/admin";
import {
  StudentMarkEntry,
  LIMITS,
  BD_SPLIT_PRESETS,
  ScoreField,
  EditableScoreField,
  getGradeBadge,
  type BdAssessmentLimits,
} from "./gradesData";

const scoreInputClass = (isActive: boolean) =>
  `w-20 h-9 text-right px-2.5 py-1.5 rounded-lg font-sans text-xs tabular-nums transition-colors duration-150 border text-fg outline-none focus:border-brand focus:ring-2 focus:ring-brand/15 [appearance:textfield] [&::-webkit-outer-spin-button]:appearance-none [&::-webkit-inner-spin-button]:appearance-none ${
    isActive
      ? "bg-surface border-brand ring-2 ring-brand/15 text-fg font-semibold"
      : "bg-surface-2 border-line hover:border-line/80 hover:bg-surface text-fg"
  }`;

interface GradeEntryRowProps {
  student: StudentMarkEntry;
  gradingScale: GradingScale;
  bdLimits: BdAssessmentLimits;
  isLocked: boolean;
  activeCellId: string;
  onFocusCell: (cellId: string) => void;
  onScoreChange: (id: string, field: ScoreField, rawVal: string) => void;
  onScoreKeyDown: (
    e: React.KeyboardEvent<HTMLInputElement>,
    id: string,
    field: EditableScoreField,
    currentVal: number
  ) => void;
}

const GradeEntryRow = memo(function GradeEntryRow({
  student,
  gradingScale,
  bdLimits,
  isLocked,
  activeCellId,
  onFocusCell,
  onScoreChange,
  onScoreKeyDown,
}: GradeEntryRowProps) {
  const isRowHover = "hover:bg-surface-2/60";
  const isGpa5 = gradingScale === "gpa_5";

  return (
    <tr className={`transition-colors duration-150 ${isRowHover}`}>
      {/* 1. Student ID / Roll No. */}
      <td className="py-2.5 px-3.5 font-mono text-xs font-medium text-brand border-r border-line whitespace-nowrap">
        {student.studentId}
      </td>

      {/* 2. Full Name & Badges */}
      <td className="py-2.5 px-3.5 border-r border-line whitespace-nowrap">
        <div className="flex items-center gap-2">
          <span className="font-medium text-xs sm:text-[13px] text-fg">
            {student.name}
          </span>
          {student.rankBadge && (
            <span className="font-sans text-xs px-1.5 py-0.5 bg-brand-soft text-brand border border-brand/30 rounded-md font-semibold">
              {student.rankBadge}
            </span>
          )}
          {student.crBadge && (
            <span className="font-sans text-xs px-1.5 py-0.5 bg-brand-soft text-brand border border-brand/30 rounded-md font-semibold">
              {student.crBadge}
            </span>
          )}
          {isGpa5 &&
            (student.cqPassed === false ||
              student.mcqPassed === false ||
              student.practicalPassed === false) && (
              <span
                className="font-sans text-xs px-1.5 py-0.5 bg-danger-light text-danger border border-danger/30 rounded-md font-semibold flex items-center gap-1"
                title={`Separate Pass Required (≥33%): ${[
                  student.cqPassed === false ? "CQ" : null,
                  student.mcqPassed === false ? "MCQ" : null,
                  student.practicalPassed === false ? "Practical" : null,
                ]
                  .filter(Boolean)
                  .join(", ")}`}
              >
                <span className="w-1.5 h-1.5 rounded-full bg-danger" aria-hidden="true" />
                <span>
                  {[
                    student.cqPassed === false ? "CQ" : null,
                    student.mcqPassed === false ? "MCQ" : null,
                    student.practicalPassed === false ? "Prac" : null,
                  ]
                    .filter(Boolean)
                    .join("/")}
                  {" Fail"}
                </span>
              </span>
            )}
        </div>
      </td>

      {isGpa5 ? (
        <>
          {bdLimits.classTest > 0 && (
            <td className="py-2 px-3 text-right border-r border-line whitespace-nowrap">
              <div className="flex justify-end">
                <input
                  type="number"
                  step="0.5"
                  min="0"
                  max={bdLimits.classTest}
                  disabled={isLocked}
                  value={(student.classTest ?? 0).toFixed(1)}
                  onFocus={() => onFocusCell(`${student.id}-classTest`)}
                  onKeyDown={(e) =>
                    onScoreKeyDown(e, student.id, "classTest", student.classTest ?? 0)
                  }
                  onChange={(e) => onScoreChange(student.id, "classTest", e.target.value)}
                  className={scoreInputClass(activeCellId === `${student.id}-classTest`)}
                  aria-label={`Class Test score for ${student.name}`}
                />
              </div>
            </td>
          )}

          {bdLimits.mcq > 0 && (
            <td className="py-2 px-3 text-right border-r border-line whitespace-nowrap">
              <div className="flex justify-end">
                <input
                  type="number"
                  step="0.5"
                  min="0"
                  max={bdLimits.mcq}
                  disabled={isLocked}
                  value={(student.mcq ?? 0).toFixed(1)}
                  onFocus={() => onFocusCell(`${student.id}-mcq`)}
                  onKeyDown={(e) =>
                    onScoreKeyDown(e, student.id, "mcq", student.mcq ?? 0)
                  }
                  onChange={(e) => onScoreChange(student.id, "mcq", e.target.value)}
                  className={scoreInputClass(activeCellId === `${student.id}-mcq`)}
                  aria-label={`MCQ score for ${student.name}`}
                />
              </div>
            </td>
          )}

          {bdLimits.cq > 0 && (
            <td className="py-2 px-3 text-right border-r border-line whitespace-nowrap">
              <div className="flex justify-end">
                <input
                  type="number"
                  step="0.5"
                  min="0"
                  max={bdLimits.cq}
                  disabled={isLocked}
                  value={(student.cq ?? 0).toFixed(1)}
                  onFocus={() => onFocusCell(`${student.id}-cq`)}
                  onKeyDown={(e) =>
                    onScoreKeyDown(e, student.id, "cq", student.cq ?? 0)
                  }
                  onChange={(e) => onScoreChange(student.id, "cq", e.target.value)}
                  className={scoreInputClass(activeCellId === `${student.id}-cq`)}
                  aria-label={`CQ Written score for ${student.name}`}
                />
              </div>
            </td>
          )}

          {bdLimits.practical > 0 && (
            <td className="py-2 px-3 text-right border-r border-line whitespace-nowrap">
              <div className="flex justify-end">
                <input
                  type="number"
                  step="0.5"
                  min="0"
                  max={bdLimits.practical}
                  disabled={isLocked}
                  value={(student.practical ?? 0).toFixed(1)}
                  onFocus={() => onFocusCell(`${student.id}-practical`)}
                  onKeyDown={(e) =>
                    onScoreKeyDown(e, student.id, "practical", student.practical ?? 0)
                  }
                  onChange={(e) => onScoreChange(student.id, "practical", e.target.value)}
                  className={scoreInputClass(activeCellId === `${student.id}-practical`)}
                  aria-label={`Practical score for ${student.name}`}
                />
              </div>
            </td>
          )}
        </>
      ) : (
        <>
          {/* 3. Attendance (Static Max 10) */}
          <td className="py-2 px-3 text-right font-sans text-xs text-fg-muted font-normal tabular-nums border-r border-line whitespace-nowrap">
            {student.attendance.toFixed(1)}
          </td>

          {/* 4. Quiz (0-10) Editable Input */}
          <td className="py-2 px-3 text-right border-r border-line whitespace-nowrap">
            <div className="flex justify-end">
              <input
                type="number"
                step="0.5"
                min="0"
                max={LIMITS.quiz}
                disabled={isLocked}
                value={student.quiz.toFixed(1)}
                onFocus={() => onFocusCell(`${student.id}-quiz`)}
                onKeyDown={(e) => onScoreKeyDown(e, student.id, "quiz", student.quiz)}
                onChange={(e) => onScoreChange(student.id, "quiz", e.target.value)}
                className={scoreInputClass(activeCellId === `${student.id}-quiz`)}
                aria-label={`Quiz score for ${student.name}`}
              />
            </div>
          </td>

          {/* 5. Midterm (0-25) Editable Input */}
          <td className="py-2 px-3 text-right border-r border-line whitespace-nowrap">
            <div className="flex justify-end">
              <input
                type="number"
                step="0.5"
                min="0"
                max={LIMITS.midterm}
                disabled={isLocked}
                value={student.midterm.toFixed(1)}
                onFocus={() => onFocusCell(`${student.id}-midterm`)}
                onKeyDown={(e) => onScoreKeyDown(e, student.id, "midterm", student.midterm)}
                onChange={(e) => onScoreChange(student.id, "midterm", e.target.value)}
                className={scoreInputClass(activeCellId === `${student.id}-midterm`)}
                aria-label={`Midterm score for ${student.name}`}
              />
            </div>
          </td>

          {/* 6. Lab (0-15) Editable Input */}
          <td className="py-2 px-3 text-right border-r border-line whitespace-nowrap">
            <div className="flex justify-end">
              <input
                type="number"
                step="0.5"
                min="0"
                max={LIMITS.lab}
                disabled={isLocked}
                value={student.lab.toFixed(1)}
                onFocus={() => onFocusCell(`${student.id}-lab`)}
                onKeyDown={(e) => onScoreKeyDown(e, student.id, "lab", student.lab)}
                onChange={(e) => onScoreChange(student.id, "lab", e.target.value)}
                className={scoreInputClass(activeCellId === `${student.id}-lab`)}
                aria-label={`Lab score for ${student.name}`}
              />
            </div>
          </td>

          {/* 7. Final Exam (0-40) Editable Input */}
          <td className="py-2 px-3 text-right border-r border-line whitespace-nowrap">
            <div className="flex justify-end">
              <input
                type="number"
                step="0.5"
                min="0"
                max={LIMITS.final}
                disabled={isLocked}
                value={student.final.toFixed(1)}
                onFocus={() => onFocusCell(`${student.id}-final`)}
                onKeyDown={(e) => onScoreKeyDown(e, student.id, "final", student.final)}
                onChange={(e) => onScoreChange(student.id, "final", e.target.value)}
                className={scoreInputClass(activeCellId === `${student.id}-final`)}
                aria-label={`Final exam score for ${student.name}`}
              />
            </div>
          </td>
        </>
      )}

      {/* Total Marks (100) */}
      <td className="py-2 px-3 text-right font-sans font-semibold text-fg tabular-nums border-r border-line whitespace-nowrap">
        {student.total.toFixed(1)}
      </td>

      {/* Calculated GPA */}
      <td className="py-2 px-3 text-right font-sans font-semibold text-fg tabular-nums border-r border-line whitespace-nowrap">
        {student.gpa.toFixed(2)}
      </td>

      {/* Letter Grade Pill */}
      <td className="py-2 px-3 text-center whitespace-nowrap">
        <span
          className={`inline-block font-sans text-xs font-semibold px-2 py-0.5 rounded-md ${getGradeBadge(
            student.letterGrade
          )}`}
        >
          {student.letterGrade}
        </span>
      </td>
    </tr>
  );
});

export interface GradesMatrixTableProps {
  gradingScale?: GradingScale;
  bdLimits?: BdAssessmentLimits;
  studentIdLabel?: string;
  totalRowsCount: number;
  filteredRowsCount: number;
  paginatedRows: StudentMarkEntry[];
  searchQuery: string;
  onSearchChange: (q: string) => void;
  outOfRangeErrors: number;
  isLocked: boolean;
  activeCellId: string;
  onFocusCell: (cellId: string) => void;
  onScoreChange: (id: string, field: ScoreField, rawVal: string) => void;
  onScoreKeyDown: (
    e: React.KeyboardEvent<HTMLInputElement>,
    id: string,
    field: EditableScoreField,
    currentVal: number
  ) => void;
  onOpenImport: () => void;
  onDownloadDraft: () => void;
  onOpenSubmit: () => void;
  currentPage: number;
  pageSize: number;
  totalPages: number;
  onPageChange: (page: number) => void;
}

export function GradesMatrixTable({
  gradingScale = "cgpa_4",
  bdLimits = BD_SPLIT_PRESETS.standard_lab,
  studentIdLabel = "Student ID",
  totalRowsCount,
  filteredRowsCount,
  paginatedRows,
  searchQuery,
  onSearchChange,
  outOfRangeErrors,
  isLocked,
  activeCellId,
  onFocusCell,
  onScoreChange,
  onScoreKeyDown,
  onOpenImport,
  onDownloadDraft,
  onOpenSubmit,
  currentPage,
  pageSize,
  totalPages,
  onPageChange,
}: GradesMatrixTableProps) {
  const isGpa5 = gradingScale === "gpa_5";

  return (
    <section className="bg-surface rounded-2xl border border-line overflow-hidden">
      {/* MATRIX TOOLBAR */}
      <div className="p-4 bg-surface-2 border-b border-line flex flex-wrap items-center justify-between gap-4">
        {/* Left: Search Input + Scale Badge + Validation Status Badge */}
        <div className="flex items-center gap-3 flex-wrap">
          {/* Search Input */}
          <div className="relative w-full sm:w-64">
            <Search className="w-3.5 h-3.5 absolute left-3 top-1/2 -translate-y-1/2 text-fg-muted" aria-hidden="true" />
            <input
              type="text"
              value={searchQuery}
              onChange={(e) => onSearchChange(e.target.value)}
              placeholder="Filter student name or ID..."
              aria-label="Filter student name or ID"
              className="w-full h-11 pl-9 pr-8 rounded-xl bg-surface border border-line text-xs text-fg placeholder:text-fg-muted outline-none focus:border-brand focus:ring-2 focus:ring-brand/15 transition-colors"
            />
            {searchQuery && (
              <button
                type="button"
                onClick={() => onSearchChange("")}
                className="absolute right-2.5 top-1/2 -translate-y-1/2 text-fg-muted hover:text-fg cursor-pointer focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand rounded"
                aria-label="Clear filter"
              >
                <X className="w-3.5 h-3.5" />
              </button>
            )}
          </div>

          <span className="inline-flex items-center px-2.5 py-1.5 rounded-xl bg-brand-soft border border-brand/25 text-brand text-xs font-semibold tabular-nums">
            {isGpa5 ? "BD Board · GPA 5.00" : "UGC · CGPA 4.00"}
          </span>

          {/* Row Validation Notice */}
          <div
            className={`inline-flex items-center gap-2 px-3 py-1.5 rounded-xl text-xs font-sans font-medium transition-colors tabular-nums ${
              outOfRangeErrors === 0
                ? "bg-success-light border border-success/30 text-success"
                : "bg-danger-light border border-danger/30 text-danger"
            }`}
          >
            {outOfRangeErrors === 0 ? (
              <>
                <CheckCircle2 className="w-4 h-4 text-success shrink-0" aria-hidden="true" />
                <span>All {totalRowsCount} rows valid (0 out-of-range errors)</span>
              </>
            ) : (
              <>
                <AlertCircle className="w-4 h-4 text-danger shrink-0" aria-hidden="true" />
                <span>{outOfRangeErrors} out-of-range error(s) detected</span>
              </>
            )}
          </div>
        </div>

        {/* Right: Import / Export & Primary Lock & Submit CTA */}
        <div className="flex flex-wrap items-center gap-2.5">
          {/* Import CSV */}
          <button
            type="button"
            onClick={onOpenImport}
            className="flex items-center gap-2 min-h-[44px] px-3.5 py-2 rounded-xl bg-surface hover:bg-surface-2 border border-line text-fg text-xs font-medium cursor-pointer transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
          >
            <Upload className="w-3.5 h-3.5 text-fg-muted" aria-hidden="true" />
            <span>Import Marks CSV</span>
          </button>

          {/* Download Draft */}
          <button
            type="button"
            onClick={onDownloadDraft}
            className="flex items-center gap-2 min-h-[44px] px-3.5 py-2 rounded-xl bg-surface hover:bg-surface-2 border border-line text-fg text-xs font-medium cursor-pointer transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
          >
            <Download className="w-3.5 h-3.5 text-fg-muted" aria-hidden="true" />
            <span>Download Draft</span>
          </button>

          {/* Lock & Submit to Registrar */}
          <button
            type="button"
            onClick={() => {
              if (!isLocked) onOpenSubmit();
            }}
            disabled={isLocked}
            className={`flex items-center gap-2 min-h-[44px] px-4 py-2 rounded-xl text-xs font-semibold transition-colors duration-150 cursor-pointer active:scale-[0.98] focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand ${
              isLocked
                ? "bg-surface-2 text-fg-muted border border-line cursor-not-allowed opacity-60"
                : "bg-brand hover:bg-brand-hover text-on-brand"
            }`}
          >
            <Lock className="w-3.5 h-3.5" aria-hidden="true" />
            <span>{isLocked ? "Submitted to Registrar" : "Lock & Submit to Registrar"}</span>
          </button>
        </div>
      </div>

      {/* INTERACTIVE SPREADSHEET TABLE */}
      <div className="overflow-x-auto">
        <table className="w-full text-left border-collapse">
          <thead>
            <tr className="bg-surface-2 border-b border-line text-xs font-semibold text-fg-muted font-sans whitespace-nowrap">
              <th className="py-3 px-3.5 text-left border-r border-line">{studentIdLabel}</th>
              <th className="py-3 px-3.5 text-left border-r border-line">Full Name</th>
              {isGpa5 ? (
                <>
                  {bdLimits.classTest > 0 && (
                    <th className="py-3 px-3 text-right border-r border-line">
                      Class Test{" "}
                      <span className="lowercase font-normal text-fg-muted">
                        (0-{bdLimits.classTest})
                      </span>
                    </th>
                  )}
                  {bdLimits.mcq > 0 && (
                    <th className="py-3 px-3 text-right border-r border-line">
                      MCQ{" "}
                      <span className="lowercase font-normal text-fg-muted">
                        (0-{bdLimits.mcq})
                      </span>
                    </th>
                  )}
                  {bdLimits.cq > 0 && (
                    <th className="py-3 px-3 text-right border-r border-line">
                      CQ / Written{" "}
                      <span className="lowercase font-normal text-fg-muted">
                        (0-{bdLimits.cq})
                      </span>
                    </th>
                  )}
                  {bdLimits.practical > 0 && (
                    <th className="py-3 px-3 text-right border-r border-line">
                      Practical{" "}
                      <span className="lowercase font-normal text-fg-muted">
                        (0-{bdLimits.practical})
                      </span>
                    </th>
                  )}
                </>
              ) : (
                <>
                  <th className="py-3 px-3 text-right border-r border-line">
                    Attendance <span className="lowercase font-normal text-fg-muted">(10)</span>
                  </th>
                  <th className="py-3 px-3 text-right border-r border-line">
                    Quiz <span className="lowercase font-normal text-fg-muted">(0-10)</span>
                  </th>
                  <th className="py-3 px-3 text-right border-r border-line">
                    Midterm <span className="lowercase font-normal text-fg-muted">(0-25)</span>
                  </th>
                  <th className="py-3 px-3 text-right border-r border-line">
                    Lab <span className="lowercase font-normal text-fg-muted">(0-15)</span>
                  </th>
                  <th className="py-3 px-3 text-right border-r border-line">
                    Final <span className="lowercase font-normal text-fg-muted">(0-40)</span>
                  </th>
                </>
              )}
              <th className="py-3 px-3 text-right border-r border-line">
                Total <span className="lowercase font-normal text-fg-muted">(100)</span>
              </th>
              <th className="py-3 px-3 text-right border-r border-line">
                {isGpa5 ? "GPA (5.00)" : "Calculated GPA"}
              </th>
              <th className="py-3 px-3 text-center">Letter Grade</th>
            </tr>
          </thead>
          <tbody className="divide-y divide-line text-xs">
            {paginatedRows.map((student) => (
              <GradeEntryRow
                key={student.id}
                student={student}
                gradingScale={gradingScale}
                bdLimits={bdLimits}
                isLocked={isLocked}
                activeCellId={activeCellId}
                onFocusCell={onFocusCell}
                onScoreChange={onScoreChange}
                onScoreKeyDown={onScoreKeyDown}
              />
            ))}
          </tbody>
        </table>
      </div>

      {/* TABLE FOOTER: PAGINATION & KEYBOARD SHORTCUT TIPS */}
      <div className="p-4 bg-surface-2 border-t border-line flex flex-wrap items-center justify-between gap-4">
        {/* Left: Showing count & keyboard hints */}
        <div className="flex items-center gap-4 sm:gap-6 flex-wrap">
          <span className="text-xs text-fg-muted font-sans tabular-nums">
            Showing{" "}
            <span className="font-semibold text-fg">
              {filteredRowsCount === 0 ? 0 : (currentPage - 1) * pageSize + 1}–
              {Math.min(currentPage * pageSize, filteredRowsCount)}
            </span>{" "}
            of{" "}
            <span className="font-semibold text-fg">{filteredRowsCount}</span>{" "}
            enrolled students
          </span>

          <div className="h-4 w-px bg-line hidden sm:block" aria-hidden="true" />

          {/* Keyboard hints */}
          <div className="hidden sm:flex items-center gap-4 text-fg-muted font-sans text-xs">
            <span className="flex items-center gap-1.5">
              <kbd className="px-1.5 py-0.5 rounded-md bg-surface border border-line text-fg-muted text-xs font-mono">
                Tab
              </kbd>
              <span>Move to next cell</span>
            </span>
            <span className="flex items-center gap-1.5">
              <kbd className="px-1.5 py-0.5 rounded-md bg-surface border border-line text-fg-muted text-xs font-mono">
                Enter
              </kbd>
              <span>Commit score</span>
            </span>
            <span className="flex items-center gap-1.5">
              <kbd className="px-1.5 py-0.5 rounded-md bg-surface border border-line text-fg-muted text-xs font-mono">
                ↑ / ↓
              </kbd>
              <span>Step ±0.5</span>
            </span>
          </div>
        </div>

        {/* Right: Pagination Controls */}
        <div className="flex items-center gap-1.5">
          <button
            type="button"
            onClick={() => onPageChange(Math.max(1, currentPage - 1))}
            disabled={currentPage === 1}
            className="p-1.5 rounded-lg bg-surface border border-line text-fg-muted hover:text-fg hover:bg-surface-2 disabled:opacity-30 disabled:cursor-not-allowed transition-colors cursor-pointer focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
            aria-label="Previous Page"
          >
            <ChevronLeft className="w-4 h-4" />
          </button>
          {Array.from({ length: totalPages }, (_, i) => i + 1).map((page) => (
            <button
              key={page}
              type="button"
              onClick={() => onPageChange(page)}
              className={`w-8 h-8 rounded-lg font-sans text-xs font-semibold tabular-nums transition-colors cursor-pointer focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand ${
                currentPage === page
                  ? "bg-brand text-on-brand"
                  : "bg-surface border border-line text-fg-muted hover:text-fg hover:bg-surface-2"
              }`}
            >
              {page}
            </button>
          ))}
          <button
            type="button"
            onClick={() => onPageChange(Math.min(totalPages, currentPage + 1))}
            disabled={currentPage >= totalPages}
            className="p-1.5 rounded-lg bg-surface border border-line text-fg-muted hover:text-fg hover:bg-surface-2 disabled:opacity-30 disabled:cursor-not-allowed transition-colors cursor-pointer focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
            aria-label="Next Page"
          >
            <ChevronRight className="w-4 h-4" />
          </button>
        </div>
      </div>
    </section>
  );
}
