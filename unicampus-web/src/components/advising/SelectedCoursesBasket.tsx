"use client";

import React from "react";
import { 
  AlertTriangle, 
  CheckCircle2, 
  Clock, 
  Lock,
  Printer, 
  Receipt,
  Trash2, 
  Send 
} from "lucide-react";
import { Badge } from "@/components/ui/Badge";
import { Button } from "@/components/ui/Button";
import type { BillingModel, CreditMode, GradingScale } from "@/types/admin";
import type { 
  AdvisingCourse, 
  SelectedRegistrationItem, 
  AdvisingClash 
} from "./advisingData";

interface SelectedCoursesBasketProps {
  selectedItems: SelectedRegistrationItem[];
  offerings: AdvisingCourse[];
  clashes: AdvisingClash[];
  status: "draft" | "submitted" | "approved";
  hasHold?: boolean;
  cgpa?: number | null;
  gradingScale?: GradingScale;
  minCredits?: number;
  maxCredits?: number;
  honorMaxCredits?: number;
  effectiveMode?: CreditMode;
  billingModel?: BillingModel;
  perCreditRate?: number;
  baseTermFee?: number;
  onRemoveItem: (courseCode: string) => void;
  onSubmit: () => void;
  onWithdraw: () => void;
  onOpenSlip: () => void;
}

export function SelectedCoursesBasket({
  selectedItems,
  offerings,
  clashes,
  status,
  hasHold = false,
  cgpa = null,
  gradingScale = "cgpa_4",
  minCredits = 12.0,
  maxCredits = 21.0,
  honorMaxCredits = 24.0,
  effectiveMode = "open",
  billingModel = "fixed_term",
  perCreditRate = 0,
  baseTermFee = 0,
  onRemoveItem,
  onSubmit,
  onWithdraw,
  onOpenSlip,
}: SelectedCoursesBasketProps) {
  const honorThreshold = gradingScale === "gpa_5" ? 4.5 : 3.75;
  const hasHonorExemption =
    typeof cgpa === "number" &&
    Number.isFinite(cgpa) &&
    cgpa >= honorThreshold &&
    honorMaxCredits > maxCredits;
  const REGULAR_MAX_CREDITS = maxCredits >= 0 ? maxCredits : 21.0;
  const MAX_CREDITS = Math.max(
    hasHonorExemption ? honorMaxCredits : REGULAR_MAX_CREDITS,
    0
  );
  const MIN_FULL_TIME_CREDITS = Math.max(0, minCredits);

  // Resolve detailed items
  const details = selectedItems.map((item) => {
    const course = offerings.find((c) => c.code === item.courseCode);
    const section = course?.sections.find((s) => s.id === item.sectionId);
    return {
      courseCode: item.courseCode,
      title: course?.title || item.courseCode,
      credits: course?.credits || 0,
      type: course?.type || "Theory",
      creditMode: course?.creditMode ?? "open",
      isLocked: Boolean(course?.isLocked),
      sectionName: section?.sectionName || "Section A",
      days: section?.days || [],
      timeSlot: section?.timeSlot || "",
      room: section?.room || "",
    };
  });

  const totalCredits = details.reduce((sum, item) => sum + item.credits, 0);
  const lockedCount = details.filter((d) => d.isLocked).length;
  const creditPercent =
    MAX_CREDITS > 0
      ? Math.min(100, Math.round((totalCredits / MAX_CREDITS) * 100))
      : 0;
  const hasClashes = clashes.length > 0;
  const isCreditOverload = totalCredits > MAX_CREDITS;
  const isBelowMin =
    MIN_FULL_TIME_CREDITS > 0 &&
    totalCredits > 0 &&
    totalCredits < MIN_FULL_TIME_CREDITS;
  const canSubmit =
    !hasHold &&
    status === "draft" &&
    details.length > 0 &&
    totalCredits >= MIN_FULL_TIME_CREDITS &&
    !isCreditOverload &&
    !hasClashes;

  const showPerCreditEstimate =
    billingModel === "per_credit" && perCreditRate > 0;
  const creditTuitionAmount = Math.round(totalCredits * perCreditRate);
  const estimatedTermTotal = creditTuitionAmount + Math.max(0, baseTermFee);

  return (
    <div className="rounded-[20px] bg-surface border border-line p-5 space-y-5 sticky top-20">
      {/* Header */}
      <div className="flex items-center justify-between pb-3 border-b border-line gap-2">
        <div className="min-w-0">
          <div className="flex items-center gap-2 flex-wrap">
            <h2 className="text-base font-semibold text-fg tracking-tight">
              Registration Basket
            </h2>
            {effectiveMode === "hybrid" && (
              <Badge variant="brand">Hybrid</Badge>
            )}
          </div>
          <p className="text-xs text-fg-muted">
            {details.length} course{details.length === 1 ? "" : "s"} selected
            {lockedCount > 0 ? ` • ${lockedCount} locked` : ""}
          </p>
        </div>

        <span className="font-mono text-sm font-semibold text-fg tabular-nums bg-surface-2 px-2.5 py-1 rounded-lg border border-line shrink-0">
          {totalCredits.toFixed(1)} / {MAX_CREDITS.toFixed(1)} Cr
        </span>
      </div>

      {/* Credit Progress Gauge */}
      <div className="space-y-1.5">
        <div className="flex items-center justify-between text-xs font-medium">
          <span className="text-fg-muted">Credit Load</span>
          <span
            className={
              isCreditOverload
                ? "text-danger font-semibold tabular-nums"
                : isBelowMin
                ? "text-warning font-semibold tabular-nums"
                : "text-success font-semibold tabular-nums"
            }
          >
            {totalCredits.toFixed(1)} Credits
          </span>
        </div>

        <div className="w-full h-2 rounded-full bg-surface-2 overflow-hidden border border-line">
          <div
            className={`h-full transition-[width] duration-300 rounded-full ${
              isCreditOverload
                ? "bg-danger"
                : isBelowMin
                ? "bg-warning"
                : "bg-brand"
            }`}
            style={{ width: `${creditPercent}%` }}
          />
        </div>

        <p className="text-xs text-fg-muted tabular-nums">
          Min: {MIN_FULL_TIME_CREDITS.toFixed(0)} Cr • Regular cap: {REGULAR_MAX_CREDITS.toFixed(0)} Cr • Max cap: {MAX_CREDITS.toFixed(0)} Cr
        </p>
      </div>

      {/* Live Per-Credit Tuition Estimate */}
      {showPerCreditEstimate && (
        <div className="p-3.5 rounded-xl bg-surface-2 border border-line space-y-2 text-xs">
          <div className="flex items-center justify-between gap-2">
            <span className="inline-flex items-center gap-1.5 font-semibold text-fg">
              <Receipt className="w-3.5 h-3.5 text-brand shrink-0" />
              <span>Estimated Tuition</span>
            </span>
            <Badge variant="brand">Per-Credit</Badge>
          </div>
          <div className="space-y-1 text-fg-muted tabular-nums">
            <div className="flex items-center justify-between">
              <span>
                {totalCredits.toFixed(1)} Cr × ৳{perCreditRate.toLocaleString()}
              </span>
              <span className="font-mono text-fg">
                ৳{creditTuitionAmount.toLocaleString()}
              </span>
            </div>
            {baseTermFee > 0 && (
              <div className="flex items-center justify-between">
                <span>Base Term Fee</span>
                <span className="font-mono text-fg">
                  ৳{baseTermFee.toLocaleString()}
                </span>
              </div>
            )}
            <div className="flex items-center justify-between pt-1.5 border-t border-line font-semibold text-fg">
              <span>Estimated Total</span>
              <span className="font-mono text-brand">
                ৳{estimatedTermTotal.toLocaleString()}
              </span>
            </div>
          </div>
        </div>
      )}

      {/* Clash Alert Box */}
      {hasClashes && (
        <div className="p-3.5 rounded-xl bg-danger-light border border-danger/30 space-y-2">
          <div className="flex items-center gap-2 text-xs font-semibold text-danger">
            <AlertTriangle className="w-4 h-4 shrink-0" />
            <span>Timetable Schedule Clash Detected!</span>
          </div>
          {clashes.map((c, idx) => (
            <div key={idx} className="text-xs text-danger/90 leading-snug">
              • <strong>{c.courseA}</strong> and <strong>{c.courseB}</strong> collide on{" "}
              {c.day} ({c.timeSlot}).
            </div>
          ))}
          <p className="text-xs text-fg-muted pt-1">
            Change the conflicting section in the course list to proceed.
          </p>
        </div>
      )}

      {/* Below Min Warning */}
      {isBelowMin && (
        <div className="p-3 rounded-xl bg-warning-light border border-warning/30 text-xs text-warning flex items-center gap-2">
          <Clock className="w-4 h-4 shrink-0" />
          <span>
            Minimum load is {MIN_FULL_TIME_CREDITS.toFixed(1)} Credits. Add{" "}
            {(MIN_FULL_TIME_CREDITS - totalCredits).toFixed(1)} more credit(s).
          </span>
        </div>
      )}

      {/* Selected Items List */}
      <div className="space-y-2.5 max-h-[360px] overflow-y-auto pr-0.5">
        {details.length === 0 ? (
          <div className="py-8 text-center text-xs text-fg-muted space-y-1">
            <p className="font-semibold text-fg">No courses selected yet</p>
            <p>Select required core or elective courses from the catalog.</p>
          </div>
        ) : (
          details.map((item) => (
            <div
              key={item.courseCode}
              className="p-3 rounded-xl bg-canvas border border-line space-y-1.5"
            >
              <div className="flex items-start justify-between gap-2">
                <div className="min-w-0">
                  <div className="flex items-center gap-1.5 flex-wrap">
                    <span className="font-mono text-xs font-semibold text-fg">
                      {item.courseCode}
                    </span>
                    <span className="text-xs text-brand font-medium tabular-nums">
                      {item.credits.toFixed(1)} Cr
                    </span>
                    {item.isLocked && (
                      <span className="inline-flex items-center gap-1 px-1.5 py-0.5 rounded bg-surface-2 border border-line text-[11px] font-medium text-fg-muted">
                        <Lock className="w-2.5 h-2.5" />
                        <span>Locked</span>
                      </span>
                    )}
                  </div>
                  <h4 className="text-xs font-medium text-fg truncate">
                    {item.title}
                  </h4>
                </div>

                {status === "draft" && (
                  item.isLocked ? (
                    <button
                      type="button"
                      disabled
                      title="Fixed curriculum course cannot be dropped"
                      aria-label={`${item.courseCode} is locked and cannot be removed`}
                      className="min-w-[32px] min-h-[32px] flex items-center justify-center rounded-lg text-fg-subtle opacity-60 cursor-not-allowed"
                    >
                      <Lock className="w-3.5 h-3.5" />
                    </button>
                  ) : (
                    <button
                      type="button"
                      disabled={hasHold}
                      onClick={() => onRemoveItem(item.courseCode)}
                      aria-label={`Remove ${item.courseCode}`}
                      className="min-w-[44px] min-h-[44px] flex items-center justify-center rounded-xl bg-danger-light/70 hover:bg-danger-light text-danger border border-danger/20 disabled:opacity-40 disabled:cursor-not-allowed transition-colors cursor-pointer"
                    >
                      <Trash2 className="w-3.5 h-3.5" />
                    </button>
                  )
                )}
              </div>

              <div className="text-xs text-fg-muted flex items-center justify-between gap-2 font-sans pt-0.5">
                <span className="shrink-0">{item.sectionName}</span>
                <span className="truncate">{item.days.join(", ")} • {item.timeSlot}</span>
              </div>
            </div>
          ))
        )}
      </div>

      {/* Action Strip */}
      <div className="space-y-2 pt-2 border-t border-line">
        {status === "draft" ? (
          <Button
            type="button"
            variant="primary"
            size="md"
            onClick={onSubmit}
            disabled={!canSubmit}
            className="w-full font-semibold flex items-center justify-center gap-2"
          >
            <Send className="w-4 h-4" />
            <span>Submit Registration Plan</span>
          </Button>
        ) : (
          <div className="space-y-2">
            <div className="p-3 rounded-xl bg-brand-soft border border-brand/20 text-xs text-brand space-y-1">
              <div className="flex items-center gap-2 font-semibold">
                <CheckCircle2 className="w-4 h-4" />
                <span>
                  {status === "approved"
                    ? "Official Registration Approved"
                    : "Plan Submitted to Advisor"}
                </span>
              </div>
              <p className="text-[11px] text-fg-muted">
                {status === "approved"
                  ? "Classes are scheduled in your Weekly Routine."
                  : "Awaiting advisor verification and prerequisite review."}
              </p>
            </div>

            <Button
              type="button"
              variant="secondary"
              size="md"
              onClick={onOpenSlip}
              className="w-full flex items-center justify-center gap-2"
            >
              <Printer className="w-4 h-4" />
              <span>View / Print Advising Slip</span>
            </Button>

            {status === "submitted" && (
              <button
                type="button"
                disabled={hasHold}
                onClick={onWithdraw}
                className="w-full text-center text-xs text-fg-muted hover:text-danger disabled:opacity-40 disabled:cursor-not-allowed font-medium transition-colors py-1 cursor-pointer"
              >
                Withdraw &amp; Unlock Draft
              </button>
            )}
          </div>
        )}
      </div>
    </div>
  );
}
