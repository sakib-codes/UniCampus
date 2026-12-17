"use client";

import { Users, TrendingUp, Clock, Calendar, MapPin } from "lucide-react";

interface TeacherMetricBentoProps {
  totalAssignedStudents: number;
  sessionCount: number;
  averageAttendancePct: number | null;
  attendanceSessionCount: number;
  pendingGradingCount: number;
  pendingGradingLabel?: string;
  office?: string;
  officeHours?: string;
}

export function TeacherMetricBento({
  totalAssignedStudents,
  sessionCount,
  averageAttendancePct,
  attendanceSessionCount,
  pendingGradingCount,
  pendingGradingLabel,
  office,
  officeHours,
}: TeacherMetricBentoProps) {
  const hasOfficeHours = Boolean(officeHours && officeHours.trim() && officeHours !== "Not set");
  const hasOfficeRoom = Boolean(office && office.trim() && office !== "Not set");

  return (
    <section>
      <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-4 gap-5">
        {/* Card 1: Total Assigned Students */}
        <div className="rounded-2xl bg-surface border border-line p-5 hover:border-brand/30 transition-colors relative">
          <div className="flex items-center justify-between text-fg-muted mb-3">
            <span className="text-xs font-semibold">
              Total Assigned Students
            </span>
            <div className="w-8 h-8 rounded-lg bg-brand-soft border border-brand/20 text-brand flex items-center justify-center">
              <Users className="w-4 h-4" />
            </div>
          </div>
          <div className="flex flex-wrap items-baseline gap-2">
            <span className="text-3xl font-bold text-fg tracking-tight font-sans tabular-nums">
              {totalAssignedStudents}
            </span>
            {totalAssignedStudents > 0 && (
              <span className="text-xs font-sans text-success bg-success-light px-2 py-0.5 rounded-full border border-success/20 font-semibold">
                Active
              </span>
            )}
          </div>
          <p className="text-xs text-fg-muted mt-2 font-normal tabular-nums">
            {sessionCount > 0
              ? `Across ${sessionCount} active ${sessionCount === 1 ? "section" : "sections"}`
              : "No active sections assigned yet"}
          </p>
        </div>

        {/* Card 2: Average Class Attendance */}
        <div className="rounded-2xl bg-surface border border-line p-5 hover:border-brand/30 transition-colors relative">
          <div className="flex items-center justify-between text-fg-muted mb-3">
            <span className="text-xs font-semibold">
              Average Class Attendance
            </span>
            <div className="w-8 h-8 rounded-lg bg-success-light border border-success/20 text-success flex items-center justify-center">
              <TrendingUp className="w-4 h-4" />
            </div>
          </div>
          <div className="flex flex-wrap items-baseline gap-2">
            <span className="text-3xl font-bold text-fg tracking-tight font-sans tabular-nums">
              {averageAttendancePct !== null
                ? `${averageAttendancePct.toFixed(1)}%`
                : "—"}
            </span>
          </div>
          <p className="text-xs text-fg-muted mt-2 font-normal tabular-nums">
            {attendanceSessionCount > 0
              ? `Based on ${attendanceSessionCount} recorded ${attendanceSessionCount === 1 ? "session" : "sessions"}`
              : "No attendance sessions recorded yet"}
          </p>
        </div>

        {/* Card 3: Pending Grading Tasks */}
        <div className="rounded-2xl bg-surface border border-line p-5 hover:border-brand/30 transition-colors relative">
          <div className="flex items-center justify-between text-fg-muted mb-3">
            <span className="text-xs font-semibold">
              Pending Grading Tasks
            </span>
            <div className="w-8 h-8 rounded-lg bg-warning-light border border-warning/20 text-warning flex items-center justify-center">
              <Clock className="w-4 h-4" />
            </div>
          </div>
          <div className="flex flex-wrap items-baseline gap-2">
            <span className="text-3xl font-bold text-fg tracking-tight font-sans tabular-nums">
              {pendingGradingCount}
            </span>
            <span className="text-xs font-semibold text-fg-muted">
              {pendingGradingCount === 1 ? "submission" : "submissions"}
            </span>
          </div>
          <p className="text-xs text-fg-muted mt-2 font-normal truncate">
            {pendingGradingCount > 0
              ? pendingGradingLabel || "Awaiting grade entry"
              : "All caught up — nothing pending"}
          </p>
        </div>

        {/* Card 4: Office Hours */}
        <div className="rounded-2xl bg-surface border border-line p-5 hover:border-brand/30 transition-colors relative">
          <div className="flex items-center justify-between text-fg-muted mb-3">
            <span className="text-xs font-semibold">
              Office Consultation Hours
            </span>
            <div className="w-8 h-8 rounded-lg bg-brand-soft border border-brand/20 text-brand flex items-center justify-center">
              <Calendar className="w-4 h-4" />
            </div>
          </div>
          <div className="flex items-baseline">
            <span className="text-base font-semibold text-fg tracking-tight font-sans tabular-nums">
              {hasOfficeHours ? officeHours : "Not configured"}
            </span>
          </div>
          <p className="text-xs text-fg-muted mt-2 flex items-center gap-1.5 font-normal">
            <MapPin className="w-3.5 h-3.5 text-brand shrink-0" />
            <span className="truncate">
              {hasOfficeRoom ? `${office} • Consultation hours` : "Set room & hours in Profile"}
            </span>
          </p>
        </div>
      </div>
    </section>
  );
}
