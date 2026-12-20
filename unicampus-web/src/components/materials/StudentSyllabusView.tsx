"use client";

import React, { useMemo } from "react";
import {
  BookOpen,
  Calendar,
  Clock,
  Download,
  FileText,
  User,
} from "lucide-react";
import { Badge, EmptyState } from "@/components/ui";
import { filterLessonsForStudent } from "@/lib/services/courseLessonsService";
import { resolveReligionSubjectTitle } from "@/lib/gradingEngine";
import type { GradingScale, Subject } from "@/types/admin";
import type { SyncCourseLesson } from "@/lib/supabase/syncBridge";
import type { MaterialItem } from "./materialsData";

const DAY_LABELS = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"];

export function StudentSyllabusView({
  subjects,
  lessons,
  syllabusFilesByCourse,
  selectedCourse,
  studentSection,
  departmentId,
  gradingScale,
  religion,
  onDownloadFile,
}: {
  subjects: Subject[];
  lessons: SyncCourseLesson[];
  syllabusFilesByCourse: Map<string, MaterialItem[]>;
  selectedCourse: string;
  studentSection?: string | null;
  departmentId?: string | null;
  gradingScale: GradingScale;
  religion?: string | null;
  onDownloadFile: (item: MaterialItem) => void;
}) {
  const visibleSubjects = useMemo(() => {
    if (selectedCourse === "all") return subjects;
    return subjects.filter(
      (s) => s.code.toUpperCase() === selectedCourse.toUpperCase()
    );
  }, [selectedCourse, subjects]);

  if (visibleSubjects.length === 0) {
    return (
      <div className="rounded-2xl bg-surface border border-line p-10">
        <EmptyState
          icon={<BookOpen className="w-6 h-6" />}
          title="No enrolled subjects found"
          description="Once your department assigns subjects for your term, their syllabus and day-wise lesson plans will appear here automatically."
        />
      </div>
    );
  }

  return (
    <div className="space-y-4">
      {visibleSubjects.map((subj) => {
        const courseLessons = filterLessonsForStudent(lessons, {
          courseCode: subj.code,
          section: studentSection,
          departmentId,
        });
        const completedCount = courseLessons.filter(
          (l) => l.status === "completed"
        ).length;
        const progressPct =
          courseLessons.length > 0
            ? Math.round((completedCount / courseLessons.length) * 100)
            : 0;
        const files = syllabusFilesByCourse.get(subj.code.toUpperCase()) || [];

        return (
          <article
            key={subj.id || subj.code}
            className="rounded-[20px] bg-surface border border-line p-5 space-y-4"
          >
            <div className="flex flex-col sm:flex-row sm:items-start justify-between gap-3">
              <div className="min-w-0 space-y-1.5">
                <div className="flex flex-wrap items-center gap-2">
                  <span className="font-mono text-xs font-semibold text-brand bg-brand-soft px-2.5 py-0.5 rounded-md">
                    {subj.code}
                  </span>
                  <Badge variant={subj.is_optional_subject ? "warning" : "neutral"}>
                    {subj.is_optional_subject ? "Optional / 4th" : "Compulsory"}
                  </Badge>
                  <Badge variant="brand">
                    {gradingScale === "gpa_5" ? "BD GPA 5.00" : "UGC CGPA 4.00"}
                  </Badge>
                </div>
                <h2 className="text-base font-semibold text-fg leading-snug">
                  {resolveReligionSubjectTitle(subj.title, religion)}
                </h2>
                <div className="flex flex-wrap items-center gap-x-3 gap-y-1 text-xs text-fg-muted">
                  <span className="inline-flex items-center gap-1">
                    <User className="w-3.5 h-3.5" aria-hidden="true" />
                    <span>{subj.assigned_teacher_name || "Assigned Faculty"}</span>
                  </span>
                  {gradingScale !== "gpa_5" && subj.credit > 0 && (
                    <span className="tabular-nums">{subj.credit.toFixed(1)} Credits</span>
                  )}
                </div>
              </div>

              <div className="shrink-0 sm:text-right space-y-1">
                <p className="text-xs font-semibold text-fg tabular-nums">
                  {courseLessons.length > 0
                    ? `${completedCount} / ${courseLessons.length} Completed (${progressPct}%)`
                    : "No lessons posted yet"}
                </p>
                {courseLessons.length > 0 && (
                  <div className="w-full sm:w-40 h-1.5 rounded-full bg-surface-2 overflow-hidden">
                    <div
                      className="h-full bg-brand rounded-full transition-all"
                      style={{ width: `${progressPct}%` }}
                    />
                  </div>
                )}
              </div>
            </div>

            {files.length > 0 && (
              <div className="flex flex-wrap gap-2">
                {files.map((file) => (
                  <button
                    key={file.id}
                    type="button"
                    onClick={() => onDownloadFile(file)}
                    className="min-h-[40px] px-3 rounded-xl bg-surface-2 hover:bg-brand-soft hover:text-brand border border-line inline-flex items-center gap-2 text-xs font-medium text-fg transition-colors cursor-pointer focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
                  >
                    <FileText className="w-3.5 h-3.5 shrink-0" aria-hidden="true" />
                    <span className="truncate max-w-[220px]">{file.title}</span>
                    <Download className="w-3.5 h-3.5 shrink-0" aria-hidden="true" />
                  </button>
                ))}
              </div>
            )}

            {courseLessons.length === 0 ? (
              <p className="text-xs text-fg-muted bg-surface-2 border border-line rounded-xl px-4 py-3">
                Your assigned teacher has not posted day-wise lessons for this subject yet.
              </p>
            ) : (
              <div className="space-y-2 pt-1">
                {courseLessons.map((lesson) => (
                  <div
                    key={lesson.id}
                    className="rounded-xl bg-surface-2 border border-line p-3.5 space-y-1.5"
                  >
                    <div className="flex flex-wrap items-center justify-between gap-2">
                      <div className="flex flex-wrap items-center gap-2">
                        <span className="text-xs font-semibold text-brand tabular-nums">
                          Lesson {lesson.lessonNumber}
                        </span>
                        <span className="text-xs font-semibold text-fg">
                          {lesson.moduleTitle}
                        </span>
                      </div>
                      <Badge
                        variant={
                          lesson.status === "completed"
                            ? "success"
                            : lesson.status === "in_progress"
                            ? "warning"
                            : "neutral"
                        }
                      >
                        {lesson.status === "completed"
                          ? "Completed"
                          : lesson.status === "in_progress"
                          ? "In Progress"
                          : "Planned"}
                      </Badge>
                    </div>

                    <div className="flex flex-wrap items-center gap-x-3 gap-y-1 text-xs text-fg-muted">
                      {lesson.dayOfWeek != null && (
                        <span className="inline-flex items-center gap-1">
                          <Clock className="w-3 h-3" aria-hidden="true" />
                          <span>{DAY_LABELS[lesson.dayOfWeek]}</span>
                        </span>
                      )}
                      {lesson.scheduledDate && (
                        <span className="inline-flex items-center gap-1 tabular-nums">
                          <Calendar className="w-3 h-3" aria-hidden="true" />
                          <span>{lesson.scheduledDate}</span>
                        </span>
                      )}
                      <span>{lesson.section}</span>
                    </div>

                    {lesson.topics && (
                      <p className="text-xs text-fg-muted whitespace-pre-line leading-relaxed">
                        {lesson.topics}
                      </p>
                    )}
                    {lesson.homeworkOrNotes && (
                      <p className="text-xs text-fg pt-1">
                        <span className="font-semibold">Notes: </span>
                        {lesson.homeworkOrNotes}
                      </p>
                    )}
                  </div>
                ))}
              </div>
            )}
          </article>
        );
      })}
    </div>
  );
}
