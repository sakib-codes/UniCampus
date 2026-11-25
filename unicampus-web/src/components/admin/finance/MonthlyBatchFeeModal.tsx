"use client";

import React, { useMemo, useState } from "react";
import { Calendar, Percent, Receipt } from "lucide-react";
import { Badge, Button, Modal, Select } from "@/components/ui";
import { adminService } from "@/lib/services/adminService";
import {
  bdEducationService,
  WAIVER_PRESETS,
} from "@/lib/services/bdEducationService";
import type { StudentWaiverType } from "@/types/admin";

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
    const baseSeq = 1001 + adminService.getTransactions().length;
    for (let idx = 0; idx < targetStudents.length; idx++) {
      const st = targetStudents[idx];
      const waiverPct = st.waiver_percent ?? 0;
      const discountedTuition = Math.round(baseAmt * (1 - waiverPct / 100));
      const netAmount = Math.max(0, discountedTuition + addonAmt + fineAmt);
      if (netAmount <= 0) continue;

      const stamp = new Date().toISOString().slice(0, 10).replace(/-/g, "");
      const seq4 = String((baseSeq + idx) % 10000).padStart(4, "0");
      adminService.createTransaction({
        transaction_id: `TXN-${stamp}-${seq4}`,
        receipt_number: `REC-${stamp.slice(2)}${seq4.slice(0, 2)}`,
        user_name: st.full_name,
        student_id: st.student_id || "STU-0001",
        user_id: st.id,
        department_name: activeDept?.name || st.department_name || "Primary Wing",
        semester_name: st.semester_name || "Class 1",
        billing_period: billingMonth,
        type: "student_fee",
        amount: netAmount,
        payment_method: "bKash",
        status: "Pending",
      });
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
