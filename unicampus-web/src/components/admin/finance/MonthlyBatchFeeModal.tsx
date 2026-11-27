"use client";

import React, { useMemo, useState } from "react";
import { Calendar, Percent, Receipt } from "lucide-react";
import { Badge, Button, Modal, Select } from "@/components/ui";
import { adminService } from "@/lib/services/adminService";
import {
  bdEducationService,
  WAIVER_PRESETS,
} from "@/lib/services/bdEducationService";
import { upsertStudentInvoice } from "@/lib/supabase/invoiceSync";
import { supabaseSyncBridge } from "@/lib/supabase/syncBridge";
import type { FeeLineItem, SemesterInvoice, StudentWaiverType } from "@/types/admin";

interface MonthlyBatchFeeModalProps {
  open: boolean;
  onClose: () => void;
  onComplete: (summary: string) => void;
}

const MONTHS = [
  "January 2026",
  "February 2026",
  "March 2026",
  "April 2026",
  "May 2026",
  "June 2026",
  "July 2026",
  "August 2026",
  "September 2026",
  "October 2026",
  "November 2026",
  "December 2026",
];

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
  const departments = adminService.getDepartments();
  const [selectedDeptId, setSelectedDeptId] = useState(departments[0]?.id || "");
  const [billingMonth, setBillingMonth] = useState("November 2026");
  const [baseTuition, setBaseTuition] = useState("3500");
  const [examOrSessionAddon, setExamOrSessionAddon] = useState("0");
  const [lateFine, setLateFine] = useState("0");
  const [tick, setTick] = useState(0);

  const activeDeptId = selectedDeptId || departments[0]?.id || "";
  const activeDept = departments.find((d) => d.id === activeDeptId);

  const targetStudents = useMemo(() => {
    void tick;
    return adminService
      .getProfiles()
      .filter(
        (p) =>
          p.role === "student" &&
          p.is_approved &&
          (!activeDeptId || p.department_id === activeDeptId)
      );
  }, [activeDeptId, tick]);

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

  const handleGenerateBatch = (e: React.FormEvent) => {
    e.preventDefault();
    if (targetStudents.length === 0) return;

    let totalGenerated = 0;
    const { stamp, batchToken, dueDateStr } = createBatchStampAndToken();

    for (let idx = 0; idx < targetStudents.length; idx++) {
      const st = targetStudents[idx];
      const waiverPct = st.waiver_percent ?? 0;
      const discountedTuition = Math.round(baseAmt * (1 - waiverPct / 100));
      const netAmount = Math.max(0, discountedTuition + addonAmt + fineAmt);
      if (netAmount <= 0) continue;

      const rowSuffix = String(idx + 1).padStart(2, "0");
      const txnId = `TXN-${stamp}-${batchToken}-${rowSuffix}`;
      const receiptNo = `REC-${stamp.slice(2)}-${batchToken}-${rowSuffix}`;
      const deptName = activeDept?.name || st.department_name || "Primary Wing";
      const semName = st.semester_name || "Class 1";
      const studentIdStr = st.student_id || "STU-0001";

      const lineItems: FeeLineItem[] = [
        ...(discountedTuition > 0
          ? [
              {
                id: `fee-monthly-tuition-${receiptNo}`,
                label:
                  waiverPct > 0
                    ? `Monthly Tuition (${billingMonth}, ${waiverPct}% Waiver)`
                    : `Monthly Tuition (${billingMonth})`,
                category: "Tuition" as const,
                amount: discountedTuition,
              },
            ]
          : []),
        ...(addonAmt > 0
          ? [
              {
                id: `fee-monthly-addon-${receiptNo}`,
                label: `Exam / Session Fee Add-on (${billingMonth})`,
                category: "Exam" as const,
                amount: addonAmt,
              },
            ]
          : []),
        ...(fineAmt > 0
          ? [
              {
                id: `fee-monthly-fine-${receiptNo}`,
                label: `Late Fine (${billingMonth})`,
                category: "Late Fine" as const,
                amount: fineAmt,
              },
            ]
          : []),
      ];

      const monthlyInvoice: SemesterInvoice = {
        id: `inv-monthly-${st.id}-${stamp}-${batchToken}-${rowSuffix}`,
        invoice_no: receiptNo,
        student_profile_id: st.id,
        student_id: studentIdStr,
        student_name: st.full_name,
        department_id: activeDept?.id || st.department_id || null,
        department_name: deptName,
        semester_name: semName,
        term_label: `${billingMonth} · ${semName}`,
        invoice_type: "monthly",
        billing_model: "monthly",
        billing_period: billingMonth,
        due_date: dueDateStr,
        line_items: lineItems,
        total_amount: netAmount,
        paid_amount: 0,
        due_amount: netAmount,
        status: "Pending",
        last_paid_at: null,
      };

      const txnPayload = {
        transaction_id: txnId,
        receipt_number: receiptNo,
        user_name: st.full_name,
        student_id: studentIdStr,
        user_id: st.id,
        department_name: deptName,
        semester_name: semName,
        billing_period: billingMonth,
        type: "student_fee" as const,
        amount: netAmount,
        payment_method: "bKash" as const,
        status: "Pending" as const,
      };

      if (supabaseSyncBridge.isLive()) {
        void upsertStudentInvoice(monthlyInvoice, {
          studentProfileId: st.id,
          departmentId: activeDept?.id || st.department_id || null,
          invoiceType: "monthly",
        }).then((savedInv) => {
          adminService.createTransaction({
            ...txnPayload,
            invoice_id: savedInv?.id || null,
          });
        });
      } else {
        adminService.createTransaction(txnPayload);
      }
      totalGenerated += 1;
    }

    onComplete(
      `Generated ${totalGenerated} monthly tuition bills for ${billingMonth} (${
        activeDept?.code || "All"
      }) with automatic student waivers applied.`
    );
    onClose();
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
        <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
          <div>
            <label className="block text-xs font-medium text-fg-muted mb-1">
              Class Wing / Department
            </label>
            <Select
              value={activeDeptId}
              onChange={(val) => {
                setSelectedDeptId(val);
                const d = departments.find((item) => item.id === val);
                if (d?.monthly_tuition_fee) {
                  setBaseTuition(String(d.monthly_tuition_fee));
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
              options={MONTHS.map((m) => ({ value: m, label: m }))}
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
                    <div className="font-semibold text-fg truncate">
                      {st.full_name}
                    </div>
                    <div className="font-mono text-fg-muted">
                      {st.student_id || "Pending ID"}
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
          <Button type="button" variant="secondary" onClick={onClose}>
            Cancel
          </Button>
          <Button
            type="submit"
            variant="primary"
            disabled={targetStudents.length === 0}
          >
            <Receipt className="w-4 h-4" />
            <span>Generate {targetStudents.length} Bills</span>
          </Button>
        </div>
      </form>
    </Modal>
  );
}
