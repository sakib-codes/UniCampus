"use client";

import React, { memo, useMemo } from "react";
import {
  BookOpen,
  Users,
  Calendar,
  Edit3,
  PauseCircle,
  PlayCircle,
} from "lucide-react";
import { Select, type SelectOption } from "@/components/ui/Select";

export interface SessionConfigBarProps {
  selectedCourse: string;
  courseName?: string;
  selectedSection: string;
  sessionDate: string;
  sessionTopic: string;
  isRotating: boolean;
  onToggleRotate: () => void;
  courseOptions?: { code: string; title: string }[];
  onSelectCourse?: (code: string) => void;
  sectionOptions?: { value: string; label: string }[];
  onSelectSection?: (section: string) => void;
}

const DEFAULT_SECTION_OPTIONS: SelectOption[] = [
  { value: "Section A", label: "Section A" },
  { value: "Section B", label: "Section B" },
  { value: "Section C", label: "Section C" },
];

export const SessionConfigBar = memo(function SessionConfigBar({
  selectedCourse,
  courseName = "Design & Analysis of Algorithms",
  selectedSection,
  sessionDate,
  sessionTopic,
  isRotating,
  onToggleRotate,
  courseOptions = [],
  onSelectCourse,
  sectionOptions,
  onSelectSection,
}: SessionConfigBarProps) {
  const resolvedCourseOptions = useMemo<SelectOption[]>(() => {
    if (courseOptions.length === 0) {
      return [{ value: selectedCourse, label: `${selectedCourse} • ${courseName}` }];
    }
    const hasSelected = courseOptions.some((c) => c.code === selectedCourse);
    const list = hasSelected
      ? courseOptions
      : [{ code: selectedCourse, title: courseName }, ...courseOptions];
    return list.map((c) => ({
      value: c.code,
      label: `${c.code} • ${c.title}`,
    }));
  }, [courseName, courseOptions, selectedCourse]);

  const resolvedSectionOptions = useMemo<SelectOption[]>(() => {
    const base =
      sectionOptions && sectionOptions.length > 0
        ? sectionOptions
        : DEFAULT_SECTION_OPTIONS;
    const hasSelected = base.some((s) => s.value === selectedSection);
    return hasSelected
      ? base
      : [{ value: selectedSection, label: selectedSection }, ...base];
  }, [sectionOptions, selectedSection]);

  return (
    <section className="bg-surface rounded-2xl p-4 sm:p-5 border border-line flex flex-col xl:flex-row items-stretch xl:items-end justify-between gap-4 shadow-xs min-w-0">
      {/* Interactive Course & Section Selectors + Session Metadata */}
      <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-4 xl:flex xl:items-end gap-3 flex-1 min-w-0">
        {/* Course Selector */}
        <div className="min-w-0 xl:w-[270px] xl:shrink-0">
          <label
            htmlFor="attendance-course-select"
            className="text-xs font-semibold text-fg-muted leading-none flex items-center gap-1.5 mb-1.5"
          >
            <BookOpen className="w-3.5 h-3.5 text-fg-muted shrink-0" aria-hidden="true" />
            <span>Course</span>
          </label>
          <Select
            id="attendance-course-select"
            ariaLabel="Select course"
            value={selectedCourse}
            onChange={(val) => onSelectCourse?.(val)}
            options={resolvedCourseOptions}
            disabled={!onSelectCourse}
            size="lg"
            variant="surface2"
            className="w-full"
          />
        </div>

        {/* Section Selector */}
        <div className="min-w-0 xl:w-[190px] xl:shrink-0">
          <label
            htmlFor="attendance-section-select"
            className="text-xs font-semibold text-fg-muted leading-none flex items-center gap-1.5 mb-1.5"
          >
            <Users className="w-3.5 h-3.5 text-fg-muted shrink-0" aria-hidden="true" />
            <span>Section</span>
          </label>
          <Select
            id="attendance-section-select"
            ariaLabel="Select section"
            value={selectedSection}
            onChange={(val) => onSelectSection?.(val)}
            options={resolvedSectionOptions}
            disabled={!onSelectSection}
            size="lg"
            variant="surface2"
            className="w-full"
          />
        </div>

        {/* Date & Slot (Read-only info chip) */}
        <div className="min-w-0 xl:shrink-0">
          <span className="text-xs font-semibold text-fg-muted leading-none flex items-center gap-1.5 mb-1.5">
            <Calendar className="w-3.5 h-3.5 text-fg-muted shrink-0" aria-hidden="true" />
            <span>Date &amp; Slot</span>
          </span>
          <div className="h-11 px-3.5 rounded-xl bg-surface-2 border border-line flex items-center text-xs sm:text-[13px] font-semibold text-fg truncate">
            <span className="truncate">{sessionDate}</span>
          </div>
        </div>

        {/* Lecture Topic */}
        <div className="min-w-0 sm:col-span-2 lg:col-span-1 xl:flex-1">
          <span className="text-xs font-semibold text-fg-muted leading-none flex items-center gap-1.5 mb-1.5">
            <Edit3 className="w-3.5 h-3.5 text-fg-muted shrink-0" aria-hidden="true" />
            <span>Lecture Topic</span>
          </span>
          <div
            className="h-11 px-3.5 rounded-xl bg-surface-2 border border-line flex items-center text-xs sm:text-[13px] font-semibold text-fg min-w-0"
            title={sessionTopic}
          >
            <span className="truncate">{sessionTopic}</span>
          </div>
        </div>
      </div>

      {/* Right Pause / Resume Button */}
      <button
        type="button"
        onClick={onToggleRotate}
        className="min-h-[44px] px-4 py-2.5 rounded-xl bg-surface-2 hover:bg-surface border border-line text-fg font-medium text-xs sm:text-[13px] flex items-center gap-2 transition-colors duration-150 active:scale-[0.98] cursor-pointer shadow-xs whitespace-nowrap justify-center focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand shrink-0"
      >
        {isRotating ? (
          <>
            <PauseCircle className="w-4 h-4 text-warning shrink-0" aria-hidden="true" />
            <span>Pause QR Rotation</span>
          </>
        ) : (
          <>
            <PlayCircle className="w-4 h-4 text-success shrink-0" aria-hidden="true" />
            <span>Resume QR Rotation</span>
          </>
        )}
      </button>
    </section>
  );
});
