"use client";

import React from "react";
import Link from "next/link";
import { 
  Clock, 
  MessageSquare,
  ShieldCheck 
} from "lucide-react";
import { Badge } from "@/components/ui/Badge";
import { ACTIVE_TERM, CANONICAL_FACULTY, formatYearSemester } from "@/lib/canonicalCampus";
import type { GradingScale } from "@/types/admin";

interface AdvisingHeaderProps {
  status: "draft" | "submitted" | "approved";
  submittedAt?: string | null;
  onOpenAdvisorChat?: () => void;
  semesterName?: string;
  batchLabel?: string;
  advisorName?: string;
  advisorOffice?: string;
  advisorHours?: string;
  cgpa?: number | null;
  gradingScale?: GradingScale;
  minCredits?: number;
  maxCredits?: number;
  honorMaxCredits?: number;
}

export function AdvisingHeader({
  status,
  submittedAt: _submittedAt,
  semesterName = "7th Semester",
  batchLabel = "Current Cohort",
  advisorName = CANONICAL_FACULTY.name,
  advisorOffice = CANONICAL_FACULTY.office,
  advisorHours = CANONICAL_FACULTY.officeHours,
  cgpa = null,
  gradingScale = "cgpa_4",
  minCredits = 12,
  maxCredits = 18,
  honorMaxCredits = 24,
}: AdvisingHeaderProps) {
  const advisorInitials = advisorName
    .split(" ")
    .filter((w) => !/^(dr\.|prof\.|engr\.)$/i.test(w))
    .map((w) => w[0])
    .slice(0, 2)
    .join("")
    .toUpperCase() || "AD";

  const isGpa5 = gradingScale === "gpa_5";
  const honorThreshold = isGpa5 ? 4.5 : 3.75;
  const gpaLabel = isGpa5 ? "GPA" : "CGPA";
  const hasHonorExemption =
    typeof cgpa === "number" &&
    Number.isFinite(cgpa) &&
    cgpa >= honorThreshold &&
    honorMaxCredits > maxCredits;

  return (
    <section className="rounded-2xl bg-surface border border-line p-5 sm:p-6 transition-colors space-y-4">
      <div className="flex flex-col lg:flex-row lg:items-center justify-between gap-4">
        <div className="space-y-1.5 min-w-0">
          <div className="flex items-center gap-2.5 flex-wrap">
            <span className="px-2.5 py-0.5 rounded-full bg-brand-soft text-brand text-xs font-semibold">
              {formatYearSemester(semesterName)} Advising
            </span>
            <div className="flex items-center gap-1.5 text-xs text-fg-muted font-medium">
              <Clock className="w-3.5 h-3.5 text-brand" />
              <span>
                {ACTIVE_TERM} • {batchLabel}
              </span>
            </div>
            {status === "approved" ? (
              <Badge variant="success">Approved &amp; Enrolled</Badge>
            ) : status === "submitted" ? (
              <Badge variant="brand">Pending Advisor Approval</Badge>
            ) : (
              <Badge variant="neutral">Draft (Unsubmitted)</Badge>
            )}
          </div>

          <h1 className="text-2xl sm:text-3xl font-semibold tracking-tight text-fg">
            Course Advising &amp; Pre-Registration Studio
          </h1>
          <p className="text-xs sm:text-sm text-fg-muted font-sans">
            Select curriculum courses, resolve timetable schedule conflicts in real time, and submit for Faculty Advisor authorization.
          </p>
        </div>

        {/* Advisor & Scholar Badge Strip */}
        <div className="flex flex-wrap sm:flex-nowrap items-center gap-3 p-3 rounded-xl bg-surface-2 border border-line shrink-0">
          <div className="w-9 h-9 rounded-xl bg-brand-soft text-brand flex items-center justify-center font-semibold text-xs shrink-0">
            {advisorInitials}
          </div>
          <div className="min-w-0 text-xs">
            <div className="flex items-center gap-1.5 font-semibold text-fg">
              <span>Advisor: {advisorName}</span>
            </div>
            <p className="text-fg-muted truncate">
              {advisorOffice} • {advisorHours}
            </p>
          </div>

          <Link
            href="/messages"
            className="ml-auto inline-flex items-center gap-1.5 px-3 py-1.5 rounded-lg bg-surface hover:bg-surface-2 border border-line text-xs font-semibold text-fg transition-colors"
          >
            <MessageSquare className="w-3.5 h-3.5 text-brand" />
            <span>Consult</span>
          </Link>
        </div>
      </div>

      {/* Policy Credit Bounds & Exemption Notice Bar */}
      <div className="p-3 rounded-xl bg-canvas border border-line flex flex-col sm:flex-row sm:items-center justify-between gap-3 text-xs">
        <div className="flex items-center gap-2 text-fg">
          <ShieldCheck className="w-4 h-4 text-success shrink-0" />
          {hasHonorExemption ? (
            <span>
              <strong>Academic Exemption Active:</strong> Scholar {gpaLabel} is{" "}
              <span className="font-semibold text-brand tabular-nums">
                {cgpa!.toFixed(2)} ≥ {honorThreshold.toFixed(2)}
              </span>
              . Maximum allowable credit ceiling expanded to{" "}
              <strong className="tabular-nums">{honorMaxCredits.toFixed(1)} Credits</strong>{" "}
              (Standard: <span className="tabular-nums">{maxCredits.toFixed(1)} Cr</span>).
            </span>
          ) : typeof cgpa === "number" && Number.isFinite(cgpa) ? (
            <span>
              <strong>Advising Credit Policy:</strong> Current {gpaLabel} is{" "}
              <span className="font-semibold text-brand tabular-nums">
                {cgpa.toFixed(2)}
              </span>
              . Standard term credit allowance is{" "}
              <strong className="tabular-nums">
                {minCredits.toFixed(1)}–{maxCredits.toFixed(1)} Credits
              </strong>
              .
            </span>
          ) : (
            <span>
              <strong>Advising Credit Policy:</strong> Standard term credit allowance is{" "}
              <strong className="tabular-nums">
                {minCredits.toFixed(1)}–{maxCredits.toFixed(1)} Credits
              </strong>
              .
            </span>
          )}
        </div>
        <div className="text-fg-muted font-medium shrink-0 tabular-nums">
          Regular Full-Time Minimum: {minCredits.toFixed(1)} Cr
        </div>
      </div>
    </section>
  );
}
