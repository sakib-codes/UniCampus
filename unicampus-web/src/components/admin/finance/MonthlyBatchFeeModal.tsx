"use client";

import React, { useEffect, useMemo, useState } from "react";
import { AlertCircle, Calendar, Percent, Receipt } from "lucide-react";
import { Badge, Button, Modal, Select } from "@/components/ui";
import { useAdminAuth } from "@/context/AdminAuthContext";
import { adminService } from "@/lib/services/adminService";
import {
  bdEducationService,
  WAIVER_PRESETS,
} from "@/lib/services/bdEducationService";
import {
  buildMonthlyBatchRecords,
  buildMonthlyFeeOptions,
  executeLiveMonthlyBatch,
  formatMonthYearLabel,
} from "@/lib/financeUtils";
import { upsertStudentInvoice } from "@/lib/supabase/invoiceSync";
import { supabaseSyncBridge } from "@/lib/supabase/syncBridge";
import type { StudentWaiverType } from "@/types/admin";

export { buildMonthlyBatchRecords, buildMonthlyFeeOptions };

interface MonthlyBatchFeeModalProps {
  open: boolean;
  onClose: () => void;
  onComplete: (summary: string) => void;
}

function createBatchStampAndToken() {
  const batchNow = new Date();
  const stamp = batchNow.toISOString().slice(0, 10).replace(/-/g, "");
  const timePart = batchNow.getTime().toString(36).slice(-4);
  const randPart =
    typeof crypto !== "undefined" && typeof crypto.randomUUID === "function"
      ? crypto.randomUUID().replace(/-/g, "").slice(0, 3)
      : Math.random().toString(36).slice(2, 5);
  const batchToken = `${timePart}${randPart}`.toUpperCase();
  const dueDateStr = new Date(batchNow.getTime() + 14 * 86400000)
    .toISOString()
    .slice(0, 10);
  return { stamp, batchToken, dueDateStr };
}

export function MonthlyBatchFeeModal({
  open,
  onClose,
  onComplete,
}: MonthlyBatchFeeModalProps) {
  const { currentUser, isDeptAdmin, effectiveDeptId, isDemoMode } = useAdminAuth();
  const [tick, setTick] = useState(0);
  const departments = useMemo(() => {
    void tick;
    const all = adminService.getDepartments();
    if (isDeptAdmin) {
      return currentUser?.department_id
        ? all.filter((d) => d.id === currentUser.department_id)
        : [];
    }
    return all;
  }, [currentUser?.department_id, isDeptAdmin, tick]);

  const [selectedDeptId, setSelectedDeptId] = useState("");
  const monthOptions = useMemo(() => buildMonthlyFeeOptions(), []);
  const [billingMonth, setBillingMonth] = useState(() =>
    formatMonthYearLabel(new Date())
  );
  const [baseTuition, setBaseTuition] = useState("");
  const [examOrSessionAddon, setExamOrSessionAddon] = useState("0");
  const [lateFine, setLateFine] = useState("0");
  const [isSubmitting, setIsSubmitting] = useState(false);
  const [batchError, setBatchError] = useState<string | null>(null);

  const activeDeptId = isDeptAdmin
    ? currentUser?.department_id || ""
    : selectedDeptId ||
      (effectiveDeptId && effectiveDeptId !== "all" ? effectiveDeptId : "") ||
      departments[0]?.id ||
      "";
  const activeDept = departments.find((d) => d.id === activeDeptId);

  useEffect(() => {
    if (!open || !activeDept) return;
    queueMicrotask(() => {
      const defaultFee =
        activeDept.monthly_tuition_fee ?? activeDept.base_term_fee ?? null;
      if (defaultFee !== null && defaultFee !== undefined) {
        setBaseTuition(String(defaultFee));
      }
    });
  }, [open, activeDept]);

  const targetStudents = useMemo(() => {
    void tick;
    if (!activeDeptId) return [];
    return adminService
      .getProfiles()
      .filter(
        (p) =>
          p.role === "student" &&
          p.is_approved &&
          p.department_id === activeDeptId
      );
  }, [activeDeptId, tick]);

  const eligibleCount = useMemo(
    () => targetStudents.filter((st) => Boolean(st.student_id?.trim())).length,
    [targetStudents]
  );

  const baseAmt = Math.max(0, Number(baseTuition) || 0);
  const addonAmt = Math.max(0, Number(examOrSessionAddon) || 0);
  const fineAmt = Math.max(0, Number(lateFine) || 0);

  const handleQuickWaiver = (
    profileId: string,
    waiverType: StudentWaiverType
  ) => {
    const preset = WAIVER_PRESETS[waiverType];
    bdEducationService.updateStudentWaiver(
      profileId,
      waiverType,
      preset.defaultPercent
    );
    setTick((t) => t + 1);
  };

  const handleGenerateBatch = async (e: React.FormEvent) => {
    e.preventDefault();
    if (targetStudents.length === 0 || isSubmitting) return;

    setBatchError(null);
    const { stamp, batchToken, dueDateStr } = createBatchStampAndToken();
    const defaultTermLabel = activeDept
      ? adminService.getDepartmentTermLabels(activeDept.id)[0]
      : undefined;

    const { records, skippedMissingId, skippedZeroCount } =
      buildMonthlyBatchRecords({
        students: targetStudents,
        activeDept,
        billingMonth,
        baseAmt,
        addonAmt,
        fineAmt,
        stamp,
        batchToken,
        dueDateStr,
        defaultTermLabel,
      });

    if (records.length === 0) {
      setBatchError(
        skippedMissingId.length > 0 && skippedZeroCount === 0
          ? "No eligible students have an assigned Student ID. Assign Student IDs before generating monthly bills."
          : "All eligible students had ৳0 net payable amount. Enter a positive tuition or fee amount."
      );
      return;
    }

    setIsSubmitting(true);
    try {
      let totalGenerated = 0;
      let failedCount = 0;

      if (!isDemoMode && supabaseSyncBridge.isLive()) {
        const result = await executeLiveMonthlyBatch(records, {
          upsertInvoice: upsertStudentInvoice,
          createTransaction: (txn) => adminService.createTransaction(txn),
        });
        totalGenerated = result.succeededCount;
        failedCount = result.failedCount;
      } else {
        for (const rec of records) {
          adminService.createTransaction(rec.txnPayload);
        }
        totalGenerated = records.length;
      }

      if (totalGenerated === 0 && failedCount > 0) {
        setBatchError(
          `Failed to save ${failedCount} monthly invoice${failedCount === 1 ? "" : "s"} to Supabase. No ledger transactions were recorded.`
        );
        return;
      }

      const skippedTotal = skippedMissingId.length + skippedZeroCount;
      const parts = [
        `Generated ${totalGenerated} monthly tuition bill${totalGenerated === 1 ? "" : "s"} for ${billingMonth} (${activeDept?.code || "All"})`,
      ];
      if (skippedTotal > 0) {
        parts.push(`${skippedTotal} skipped`);
      }
      if (failedCount > 0) {
        parts.push(`${failedCount} failed`);
      }

      onComplete(`${parts.join(" · ")}.`);
      onClose();
    } finally {
      setIsSubmitting(false);
    }
  };

  return (
    <Modal
      open={open}
      onClose={onClose}
      size="lg"
      title="Generate Monthly Tuition & Apply Waivers"
      description="Issue monthly tuition, session/exam add-ons, and automatically apply Full-Free, Half-Free, Sibling, or Govt. Stipend (উপবৃত্তি) discounts."
    >
      <form onSubmit={handleGenerateBatch} className="space-y-4">
        {batchError && (
          <div className="p-3 rounded-xl bg-danger-light border border-danger/30 text-danger text-xs font-medium flex items-start gap-2">
            <AlertCircle className="w-4 h-4 shrink-0 mt-0.5" />
            <span>{batchError}</span>
          </div>
        )}

        <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
          <div>
            <label className="block text-xs font-medium text-fg-muted mb-1">
              Class Wing / Department
            </label>
            <Select
              value={activeDeptId}
              disabled={isDeptAdmin}
              onChange={(val) => {
                if (isDeptAdmin) return;
                setSelectedDeptId(val);
                const d = departments.find((item) => item.id === val);
                const nextFee = d?.monthly_tuition_fee ?? d?.base_term_fee;
                if (nextFee !== null && nextFee !== undefined) {
                  setBaseTuition(String(nextFee));
                }
              }}
              options={departments.map((d) => ({
                value: d.id,
                label: `${d.code} · ${d.name}`,
              }))}
            />
          </div>
          <div>
            <label className="block text-xs font-medium text-fg-muted mb-1">
              Billing Month
            </label>
            <Select
              value={billingMonth}
              onChange={setBillingMonth}
              options={monthOptions.map((m) => ({ value: m, label: m }))}
            />
          </div>
        </div>

        <div className="grid grid-cols-1 sm:grid-cols-3 gap-3">
          <div>
            <label className="block text-xs font-medium text-fg-muted mb-1">
              Base Monthly Tuition (৳)
            </label>
            <input
              type="number"
              min={0}
              value={baseTuition}
              onChange={(e) => setBaseTuition(e.target.value)}
              className="w-full h-11 px-3 rounded-xl bg-surface border border-line text-sm text-fg tabular-nums focus:border-brand focus:ring-2 focus:ring-brand/15 focus:outline-none"
            />
          </div>
          <div>
            <label className="block text-xs font-medium text-fg-muted mb-1">
              Exam / Session Fee Add-on (৳)
            </label>
            <input
              type="number"
              min={0}
              value={examOrSessionAddon}
              onChange={(e) => setExamOrSessionAddon(e.target.value)}
              className="w-full h-11 px-3 rounded-xl bg-surface border border-line text-sm text-fg tabular-nums focus:border-brand focus:ring-2 focus:ring-brand/15 focus:outline-none"
            />
          </div>
          <div>
            <label className="block text-xs font-medium text-fg-muted mb-1">
              Late Fine (৳)
            </label>
            <input
              type="number"
              min={0}
              value={lateFine}
              onChange={(e) => setLateFine(e.target.value)}
              className="w-full h-11 px-3 rounded-xl bg-surface border border-line text-sm text-fg tabular-nums focus:border-brand focus:ring-2 focus:ring-brand/15 focus:outline-none"
            />
          </div>
        </div>

        {/* Per-Student Waiver Preview */}
        <div className="rounded-xl border border-line bg-surface-2 p-3 space-y-2.5 max-h-[240px] overflow-y-auto">
          <div className="flex items-center justify-between text-xs font-semibold text-fg">
            <span className="inline-flex items-center gap-1.5">
              <Percent className="w-3.5 h-3.5 text-brand" />
              Students &amp; Stipend / Waiver Rules ({targetStudents.length})
            </span>
            <Badge variant="neutral">
              <Calendar className="w-3 h-3 mr-1 inline" />
              {billingMonth}
            </Badge>
          </div>
          {targetStudents.length === 0 ? (
            <p className="text-xs text-fg-muted py-3 text-center">
              No approved students found in this unit.
            </p>
          ) : (
            targetStudents.map((st) => {
              const hasStudentId = Boolean(st.student_id?.trim());
              const waiverType = st.waiver_type || "none";
              const waiverPct = st.waiver_percent ?? 0;
              const net = Math.max(
                0,
                Math.round(baseAmt * (1 - waiverPct / 100)) + addonAmt + fineAmt
              );
              return (
                <div
                  key={st.id}
                  className="p-2.5 rounded-xl bg-surface border border-line flex flex-wrap items-center justify-between gap-2 text-xs"
                >
                  <div className="min-w-0">
                    <div className="font-semibold text-fg truncate flex items-center gap-1.5">
                      <span>{st.full_name}</span>
                      {!hasStudentId && (
                        <Badge variant="warning">Missing Student ID (Skipped)</Badge>
                      )}
                    </div>
                    <div className="font-mono text-fg-muted">
                      {st.student_id?.trim() || "Missing ID"}
                    </div>
                  </div>
                  <div className="flex items-center gap-2">
                    <div className="w-44">
                      <Select
                        value={waiverType}
                        onChange={(v) =>
                          handleQuickWaiver(st.id, v as StudentWaiverType)
                        }
                        options={Object.entries(WAIVER_PRESETS).map(
                          ([key, meta]) => ({
                            value: key,
                            label: meta.label,
                          })
                        )}
                      />
                    </div>
                    <span className="font-semibold text-fg tabular-nums w-20 text-right">
                      ৳{net.toLocaleString()}
                    </span>
                  </div>
                </div>
              );
            })
          )}
        </div>

        <div className="flex justify-end gap-2 pt-2">
          <Button type="button" variant="secondary" onClick={onClose} disabled={isSubmitting}>
            Cancel
          </Button>
          <Button
            type="submit"
            variant="primary"
            loading={isSubmitting}
            disabled={eligibleCount === 0 || isSubmitting}
          >
            <Receipt className="w-4 h-4" />
            <span>Generate {eligibleCount} Bills</span>
          </Button>
        </div>
      </form>
    </Modal>
  );
}
