"use client";

import React from "react";
import {
  BookOpen,
  CheckCircle2,
  Clock,
  Lock,
  MapPin,
  Printer,
  ShieldCheck,
  User,
} from "lucide-react";
import {
  Badge,
  Button,
  EmptyState,
  MotionItem,
  MotionSection,
  MotionStagger,
} from "@/components/ui";
import { formatYearSemester } from "@/lib/canonicalCampus";
import { resolveReligionSubjectTitle } from "@/lib/gradingEngine";
import { useAdminAuth } from "@/context/AdminAuthContext";
import type { ProgramTerminology } from "@/types/admin";
import type { AdvisingCourse } from "./advisingData";

interface FixedCurriculumViewProps {
  courses: AdvisingCourse[];
  studentName: string;
  studentId: string;
  departmentName: string;
  departmentCode: string;
  semesterName: string;
  programName: string;
  sectionName?: string;
  isSchoolOrCollege: boolean;
  terminology: ProgramTerminology;
  advisorName: string;
  onOpenSlip: () => void;
}

export function FixedCurriculumView({
  courses,
  studentName,
  studentId,
  departmentName,
  departmentCode,
  semesterName,
  programName,
  sectionName,
  isSchoolOrCollege,
  terminology,
  advisorName,
  onOpenSlip,
}: FixedCurriculumViewProps) {
  const { currentUser } = useAdminAuth();
  const totalCredits = courses.reduce((sum, c) => sum + (c.credits || 0), 0);
  const labCount = courses.filter((c) => c.type === "Lab").length;
  const optionalCount = courses.filter((c) => c.isOptionalSubject).length;
  const compulsoryCount = courses.length - optionalCount;

  const coursePluralLower = terminology.courseLabelPlural.toLowerCase();
  const pageTitle = terminology.advisingClosedLabel || (isSchoolOrCollege ? "My Subjects" : "My Courses");
  const termDisplay = isSchoolOrCollege ? semesterName : formatYearSemester(semesterName);

  return (
    <div className="w-full space-y-6 pb-16">
      {/* Studio Header */}
      <MotionSection>
        <section className="rounded-[20px] bg-surface border border-line p-5 sm:p-6 space-y-4">
          <div className="flex flex-col lg:flex-row lg:items-center justify-between gap-4">
            <div className="space-y-1.5 min-w-0">
              <div className="flex items-center gap-2 flex-wrap">
                <Badge variant="brand">
                  <Lock className="w-3 h-3" />
                  <span>Fixed Curriculum</span>
                </Badge>
                <Badge variant="success">
                  <CheckCircle2 className="w-3 h-3" />
                  <span>Auto-Enrolled</span>
                </Badge>
                <span className="text-xs font-medium text-fg-muted">
                  {termDisplay} • {departmentCode}
                </span>
              </div>

              <h1 className="text-2xl sm:text-3xl font-semibold tracking-tight text-fg">
                {pageTitle}
              </h1>
              <p className="text-xs sm:text-sm text-fg-muted">
                {programName} — {departmentName}
                {sectionName ? ` • ${sectionName}` : ""}
              </p>
            </div>

            <div className="flex flex-wrap items-center gap-2.5 shrink-0">
              <Button
                type="button"
                variant="primary"
                size="md"
                onClick={onOpenSlip}
                disabled={courses.length === 0}
                leftIcon={<Printer className="w-4 h-4" />}
                className="min-h-[44px] font-semibold"
              >
                Print Enrollment / Syllabus Slip
              </Button>
            </div>
          </div>

          {/* Auto-Enrollment Policy Banner */}
          <div className="p-3.5 rounded-xl bg-brand-soft/60 border border-brand/25 flex items-start gap-3 text-xs text-fg">
            <ShieldCheck className="w-4 h-4 text-brand shrink-0 mt-0.5" />
            <div className="space-y-0.5 leading-relaxed">
              <p className="font-semibold text-fg">
                Closed-Credit Auto-Enrollment Active
              </p>
              <p className="text-fg-muted">
                You are automatically enrolled in all{" "}
                <strong className="text-fg tabular-nums">{courses.length}</strong>{" "}
                prescribed {coursePluralLower} for{" "}
                <strong className="text-fg">{termDisplay}</strong>. Under this
                program&apos;s fixed curriculum policy, students cannot add, drop, or
                take fewer or more {coursePluralLower} than the official term design.
              </p>
            </div>
          </div>
        </section>
      </MotionSection>

      {/* Summary Strip */}
      <MotionSection delay={0.05}>
        <div className="grid grid-cols-2 lg:grid-cols-4 gap-4">
          <div className="p-4 rounded-[20px] bg-surface border border-line">
            <span className="text-xs text-fg-muted">
              Enrolled {terminology.courseLabelPlural}
            </span>
            <div className="text-2xl font-semibold text-fg tabular-nums mt-1">
              {courses.length}
            </div>
          </div>

          {isSchoolOrCollege ? (
            <div className="p-4 rounded-[20px] bg-surface border border-line">
              <span className="text-xs text-fg-muted">Compulsory / Optional</span>
              <div className="text-2xl font-semibold text-fg tabular-nums mt-1">
                {compulsoryCount}
                <span className="text-sm font-medium text-fg-muted ml-1.5">
                  / {optionalCount} opt
                </span>
              </div>
            </div>
          ) : (
            <div className="p-4 rounded-[20px] bg-surface border border-line">
              <span className="text-xs text-fg-muted">Fixed Term Credits</span>
              <div className="text-2xl font-semibold text-brand tabular-nums mt-1">
                {totalCredits.toFixed(1)}
              </div>
            </div>
          )}

          <div className="p-4 rounded-[20px] bg-surface border border-line">
            <span className="text-xs text-fg-muted">Theory / Practical</span>
            <div className="text-2xl font-semibold text-fg tabular-nums mt-1">
              {courses.length - labCount}
              <span className="text-sm font-medium text-fg-muted ml-1.5">
                / {labCount} lab
              </span>
            </div>
          </div>

          <div className="p-4 rounded-[20px] bg-surface border border-line min-w-0">
            <span className="text-xs text-fg-muted">
              {isSchoolOrCollege ? "Class Teacher / Coordinator" : "Academic Advisor"}
            </span>
            <div className="text-sm font-semibold text-fg truncate mt-2">
              {advisorName}
            </div>
            <div className="text-xs text-fg-muted font-mono truncate">
              {studentName} • {studentId}
            </div>
          </div>
        </div>
      </MotionSection>

      {/* Fixed Curriculum Courses Grid */}
      {courses.length === 0 ? (
        <div className="rounded-[20px] bg-surface border border-line p-10">
          <EmptyState
            icon={<BookOpen className="w-6 h-6" />}
            title={`No ${coursePluralLower} published yet`}
            description={`Your institution has not assigned ${coursePluralLower} for ${termDisplay} yet. Once published in the curriculum, they will appear here automatically.`}
          />
        </div>
      ) : (
        <MotionStagger className="grid grid-cols-1 md:grid-cols-2 xl:grid-cols-3 gap-4">
          {courses.map((course) => {
            const primarySection = course.sections[0];
            return (
              <MotionItem key={course.code}>
                <article className="h-full rounded-[20px] bg-surface border border-line p-5 flex flex-col justify-between gap-4">
                  <div className="space-y-2.5">
                    <div className="flex items-center justify-between gap-2 flex-wrap">
                      <div className="flex items-center gap-2 flex-wrap">
                        <span className="font-mono text-xs font-semibold text-brand bg-brand-soft px-2.5 py-0.5 rounded-md">
                          {course.code}
                        </span>
                        <Badge variant={course.type === "Lab" ? "neutral" : "brand"}>
                          {course.type === "Lab"
                            ? isSchoolOrCollege
                              ? "Practical"
                              : "Lab"
                            : "Theory"}
                        </Badge>
                        {course.isOptionalSubject ? (
                          <Badge variant="warning">Optional / 4th</Badge>
                        ) : (
                          <Badge variant="neutral">Compulsory</Badge>
                        )}
                      </div>

                      <span
                        title="Locked by Fixed Curriculum"
                        className="inline-flex items-center gap-1 text-xs font-medium text-fg-muted bg-surface-2 px-2 py-0.5 rounded-md border border-line shrink-0"
                      >
                        <Lock className="w-3 h-3" />
                        <span>Locked</span>
                      </span>
                    </div>

                    <div>
                      <h2 className="text-[15px] font-semibold text-fg tracking-tight leading-snug">
                        {resolveReligionSubjectTitle(course.title, currentUser?.religion)}
                      </h2>
                      {!isSchoolOrCollege && course.credits > 0 && (
                        <p className="text-xs text-fg-muted mt-0.5 tabular-nums">
                          {course.credits.toFixed(1)} Credits • {course.department}
                        </p>
                      )}
                    </div>
                  </div>

                  {/* Schedule & Instructor Meta */}
                  <div className="pt-3 border-t border-line space-y-1.5 text-xs text-fg-muted">
                    <div className="flex items-center gap-2 min-w-0">
                      <User className="w-3.5 h-3.5 text-fg-subtle shrink-0" />
                      <span className="truncate text-fg font-medium">
                        {primarySection?.instructor || "Assigned Faculty"}
                      </span>
                    </div>
                    <div className="flex items-center gap-2 min-w-0">
                      <Clock className="w-3.5 h-3.5 text-fg-subtle shrink-0" />
                      <span className="truncate">
                        {primarySection
                          ? `${primarySection.days.join(", ")} • ${primarySection.timeSlot}`
                          : "Scheduled per class routine"}
                      </span>
                    </div>
                    <div className="flex items-center gap-2 min-w-0">
                      <MapPin className="w-3.5 h-3.5 text-fg-subtle shrink-0" />
                      <span className="truncate">
                        {primarySection
                          ? `${primarySection.room} • ${primarySection.sectionName}`
                          : sectionName || "Section A"}
                      </span>
                    </div>
                  </div>
                </article>
              </MotionItem>
            );
          })}
        </MotionStagger>
      )}
    </div>
  );
}
