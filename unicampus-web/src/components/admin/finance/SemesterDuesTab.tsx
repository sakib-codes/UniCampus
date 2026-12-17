"use client";

import { Select } from "@/components/ui/Select";

import React, { useState, useMemo } from "react";
import {
  AlertCircle,
  Download,
  Send,
  ChevronDown,
  Users,
  Receipt,
  Bell,
  PlusCircle,
  CheckCircle2,
} from "lucide-react";
import { Collapse } from "@/components/ui/Collapse";
import { Modal } from "@/components/ui/Modal";
import { adminService } from "@/lib/services/adminService";
import { studentPaymentService } from "@/lib/services/studentPaymentService";
import { supabaseSyncBridge } from "@/lib/supabase/syncBridge";
import type {
  Department,
  FeeCategory,
  PaymentTransaction,
} from "@/types/admin";
import type { DeptProgressItem } from "./FinanceOverviewTab";

interface SemesterRowData {
  semName: string;
  semTxns: PaymentTransaction[];
  enrolledStudentsCount: number;
  expectedTuition: number;
  collectedAmount: number;
  outstandingDue: number;
  collectionRate: number;
  overdueCount: number;
}

interface SemesterDuesAccordionProps {
  data: SemesterRowData;
  deptName: string;
  isExpanded: boolean;
  onToggle: (sem: string) => void;
  onOpenReminder: (sem: string) => void;
  onViewReceipt: (t: PaymentTransaction) => void;
}

const SemesterDuesAccordion = React.memo(function SemesterDuesAccordion({
  data,
  deptName,
  isExpanded,
  onToggle,
  onOpenReminder,
  onViewReceipt,
}: SemesterDuesAccordionProps) {
  const {
    semName,
    semTxns,
    enrolledStudentsCount,
    expectedTuition,
    collectedAmount,
    outstandingDue,
    collectionRate,
    overdueCount,
  } = data;

  return (
    <div className="overflow-hidden rounded-2xl bg-surface border border-line">
      <div className="p-4 flex flex-col md:flex-row md:items-center justify-between gap-3.5 hover:bg-surface-2/40 transition-colors">
        <button
          type="button"
          aria-expanded={isExpanded}
          onClick={() => onToggle(semName)}
          className="flex-1 flex items-start sm:items-center justify-between gap-3 text-left cursor-pointer focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand rounded-lg min-w-0"
        >
          <div className="flex items-center gap-3 min-w-0">
            <span className="w-8 h-8 rounded-xl bg-brand-soft border border-brand/20 text-brand font-semibold text-xs flex items-center justify-center shrink-0">
              {semName.split(" ")[0]}
            </span>
            <div className="min-w-0">
              <h4 className="font-semibold text-xs text-fg truncate">
                {semName}
              </h4>
              <p className="text-xs text-fg-muted flex items-center gap-2 mt-0.5 tabular-nums">
                <span className="flex items-center gap-1">
                  <Users className="w-3 h-3 text-fg-muted" />
                  {enrolledStudentsCount} Enrolled
                </span>
                <span>•</span>
                <span>Expected: ৳{expectedTuition.toLocaleString()}</span>
              </p>
            </div>
          </div>

          <div className="flex items-center gap-3">
            <div className="hidden sm:block text-right">
              <div className="text-xs font-semibold text-fg tabular-nums">
                Collected: ৳{collectedAmount.toLocaleString()}
              </div>
              <div className="text-xs text-fg-muted tabular-nums">
                Due:{" "}
                <span className={outstandingDue > 0 ? "text-danger font-semibold" : "text-fg-muted"}>
                  ৳{outstandingDue.toLocaleString()}
                </span>
              </div>
            </div>

            <ChevronDown
              className={`w-4 h-4 text-fg-muted shrink-0 transition-transform duration-200 ${
                isExpanded ? "rotate-180 text-brand" : ""
              }`}
            />
          </div>
        </button>

        {/* Progress & Reminder Action */}
        <div className="flex items-center justify-between sm:justify-end gap-3 pt-2 md:pt-0 border-t md:border-t-0 border-line">
          <div className="w-32 flex items-center gap-2">
            <div className="flex-1 h-2 bg-surface-2 rounded-full overflow-hidden">
              <div
                className="h-full bg-brand rounded-full transition-colors"
                style={{ width: `${collectionRate}%` }}
              />
            </div>
            <span className="text-xs font-semibold tabular-nums text-brand shrink-0">
              {collectionRate}%
            </span>
          </div>

          {overdueCount > 0 && (
            <button
              type="button"
              onClick={() => onOpenReminder(semName)}
              className="min-h-[36px] px-2.5 py-1 bg-danger-light border border-danger/30 text-danger hover:bg-danger-light/80 rounded-xl text-xs font-semibold transition-colors flex items-center gap-1.5 cursor-pointer shrink-0 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
            >
              <Send className="w-3 h-3" />
              Remind ({overdueCount})
            </button>
          )}
        </div>
      </div>

      {/* Expanded Student Ledger */}
      <Collapse open={isExpanded}>
        <div className="border-t border-line p-3 sm:p-4 bg-canvas/60">
          {semTxns.length === 0 ? (
            <p className="text-xs text-center py-3 font-medium text-fg-muted">
              No fee transactions currently logged for {semName} in {deptName}. All enrolled students are clear or on payment schedules.
            </p>
          ) : (
            <div className="overflow-x-auto">
              <table className="w-full text-left border-collapse">
                <thead>
                  <tr className="border-b border-line text-fg-muted text-xs font-semibold">
                    <th className="pb-2.5">Student Name</th>
                    <th className="pb-2.5">Student ID</th>
                    <th className="pb-2.5">Classification</th>
                    <th className="pb-2.5">Amount</th>
                    <th className="pb-2.5">Gateway</th>
                    <th className="pb-2.5">Payment Status</th>
                    <th className="pb-2.5 text-right">Receipt Voucher</th>
                  </tr>
                </thead>
                <tbody className="divide-y divide-line text-xs">
                  {semTxns.map((t) => (
                    <tr
                      key={t.id}
                      className="hover:bg-surface-2/60 border-b border-line transition-colors"
                    >
                      <td className="py-2.5 font-semibold text-fg">
                        {t.user_name}
                      </td>
                      <td className="py-2.5 font-mono text-xs text-fg-muted">
                        {t.student_id || "N/A"}
                      </td>
                      <td className="py-2.5">
                        <span className="px-2 py-0.5 rounded-lg bg-surface border border-line text-fg-muted font-medium text-xs">
                          {t.type === "late_fine" ? "Late Fine" : "Tuition Fee"}
                        </span>
                      </td>
                      <td className="py-2.5 font-semibold tabular-nums text-fg">
                        ৳{t.amount.toLocaleString()}
                      </td>
                      <td className="py-2.5 font-medium text-fg-muted">
                        {t.payment_method}
                      </td>
                      <td className="py-2.5">
                        <span
                          className={`px-2 py-0.5 rounded-md text-xs font-semibold border ${
                            t.status === "Paid"
                              ? "bg-success-light text-success border-success/20"
                              : t.status === "Pending"
                              ? "bg-warning-light text-warning border-warning/20"
                              : "bg-danger-light text-danger border-danger/20"
                          }`}
                        >
                          {t.status}
                        </span>
                      </td>
                      <td className="py-2.5 text-right font-mono text-brand">
                        <button
                          type="button"
                          onClick={() => onViewReceipt(t)}
                          className="hover:underline font-semibold text-xs cursor-pointer focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand rounded px-1 inline-flex items-center gap-1"
                          aria-label={`View receipt ${t.receipt_number}`}
                        >
                          <Receipt className="w-3 h-3 text-brand" />
                          {t.receipt_number}
                        </button>
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}
        </div>
      </Collapse>
    </div>
  );
});

interface SemesterDuesTabProps {
  departments: Department[];
  activeDeptTab: string;
  onSelectDeptTab: (deptId: string) => void;
  currentDeptObj: Department;
  currentDeptProgress: DeptProgressItem;
  departmentTransactions: PaymentTransaction[];
  expandedSemester: string | null;
  onToggleSemester: (sem: string) => void;
  onOpenReminder: (sem: string) => void;
  onExportDeptCsv: () => void;
  onViewReceipt: (t: PaymentTransaction) => void;
  reminderModalSemester: string | null;
  onCloseReminderModal: () => void;
  overdueStudentsInSelectedSemester: PaymentTransaction[];
  onSendDueReminders: (channel: string) => void;
}

export function SemesterDuesTab({
  departments,
  activeDeptTab,
  onSelectDeptTab,
  currentDeptObj,
  currentDeptProgress,
  departmentTransactions,
  expandedSemester,
  onToggleSemester,
  onOpenReminder,
  onExportDeptCsv,
  onViewReceipt,
  reminderModalSemester,
  onCloseReminderModal,
  overdueStudentsInSelectedSemester,
  onSendDueReminders,
}: SemesterDuesTabProps) {
  const [reminderChannel, setReminderChannel] = useState<"portal_standard" | "portal_urgent">("portal_standard");
  const [isAdjustmentModalOpen, setIsAdjustmentModalOpen] = useState(false);
  const [adjType, setAdjType] = useState<"custom_fee" | "waiver">("custom_fee");
  const [adjStudentId, setAdjStudentId] = useState<string>("");
  const [adjCategory, setAdjCategory] = useState<FeeCategory>("Late Fine");
  const [adjLabel, setAdjLabel] = useState("");
  const [adjAmount, setAdjAmount] = useState("");
  const [adjStatusMessage, setAdjStatusMessage] = useState<string | null>(null);
  const [adjErrorMessage, setAdjErrorMessage] = useState<string | null>(null);

  const liveStudentsForAdjust = isAdjustmentModalOpen
    ? adminService
        .getProfiles()
        .filter(
          (p) =>
            p.role === "student" &&
            p.account_status !== "rejected" &&
            p.department_id === currentDeptObj.id
        )
    : [];
  const studentSelectOptions = liveStudentsForAdjust.map((st) => ({
    value: st.student_id || st.id,
    label: `${st.full_name} (${st.student_id || "Pending ID"}) • ${st.department_name || "Department"}`,
  }));

  const effectiveStudentId = studentSelectOptions.some((o) => o.value === adjStudentId)
    ? adjStudentId
    : studentSelectOptions[0]?.value || "";

  const handleApplyAdjustment = (e: React.FormEvent) => {
    e.preventDefault();
    setAdjErrorMessage(null);
    setAdjStatusMessage(null);
    const amountNum = parseFloat(adjAmount);
    if (isNaN(amountNum) || amountNum <= 0 || !effectiveStudentId) {
      setAdjErrorMessage("Please select a valid student and enter a positive adjustment amount.");
      return;
    }

    const updatedInvoice =
      adjType === "custom_fee"
        ? studentPaymentService.issueCustomFee(
            effectiveStudentId,
            adjLabel,
            adjCategory,
            amountNum
          )
        : studentPaymentService.applyTuitionWaiver(
            effectiveStudentId,
            amountNum,
            adjLabel || "Merit Tuition Waiver"
          );

    if (!updatedInvoice) {
      setAdjErrorMessage(
        "Unable to locate or create an invoice for the selected student. Please verify their profile and try again."
      );
      return;
    }

    setAdjStatusMessage(
      adjType === "custom_fee"
        ? `Successfully issued ৳${amountNum.toLocaleString()} custom fee.`
        : `Successfully applied ৳${amountNum.toLocaleString()} tuition waiver.`
    );

    setTimeout(() => {
      setAdjStatusMessage(null);
      setIsAdjustmentModalOpen(false);
    }, 1200);
  };

  const deptSemesters = useMemo(
    () => adminService.getDepartmentTermLabels(currentDeptObj.id || activeDeptTab),
    [currentDeptObj.id, activeDeptTab]
  );

  const isLive = supabaseSyncBridge.isLive();

  // Compute dynamic 1st to Nth Semester metrics for this department
  const semesterBreakdown = useMemo(() => {
    const deptStudents = adminService
      .getProfiles()
      .filter(
        (p) =>
          p.role === "student" &&
          p.is_approved &&
          p.account_status !== "suspended" &&
          p.account_status !== "rejected" &&
          p.department_id === currentDeptObj.id
      );

    return deptSemesters.map((semName) => {
      const semTxns = departmentTransactions.filter(
        (t) => t.semester_name === semName && (t.type === "student_fee" || t.type === "late_fine")
      );

      const paidTxns = semTxns.filter((t) => t.status === "Paid");
      const dueTxns = semTxns.filter((t) => t.status === "Pending" || t.status === "Overdue");

      const collectedAmount = paidTxns.reduce((sum, t) => sum + t.amount, 0);
      const outstandingDue = dueTxns.reduce((sum, t) => sum + t.amount, 0);

      const liveSemStudentCount = deptStudents.filter(
        (p) => (p.semester_name || "").trim().toLowerCase() === semName.trim().toLowerCase()
      ).length;

      // Unique student count from transactions
      const uniqueStudents = new Set(
        semTxns.map((t) => t.student_id || t.user_name).filter(Boolean)
      );
      const enrolledStudentsCount = isLive
        ? Math.max(uniqueStudents.size, liveSemStudentCount)
        : Math.max(uniqueStudents.size, semTxns.length > 0 ? semTxns.length : 18);

      // Expected tuition: truthful billed total in Live Mode; demo baseline in Demo Mode
      const expectedTuition =
        collectedAmount + outstandingDue > 0
          ? isLive
            ? collectedAmount + outstandingDue
            : Math.round((collectedAmount + outstandingDue) * 1.15)
          : isLive
          ? enrolledStudentsCount *
            (currentDeptObj.base_term_fee ??
              currentDeptObj.monthly_tuition_fee ??
              0)
          : 45000;

      const collectionRate = expectedTuition > 0
        ? Math.min(100, Math.round((collectedAmount / expectedTuition) * 100))
        : 100;

      return {
        semName,
        semTxns,
        enrolledStudentsCount,
        expectedTuition,
        collectedAmount,
        outstandingDue,
        collectionRate,
        overdueCount: dueTxns.length,
      };
    });
  }, [
    currentDeptObj.base_term_fee,
    currentDeptObj.id,
    currentDeptObj.monthly_tuition_fee,
    departmentTransactions,
    deptSemesters,
    isLive,
  ]);

  const totalOverdueInDept = useMemo(() => {
    return semesterBreakdown.reduce((sum, s) => sum + s.overdueCount, 0);
  }, [semesterBreakdown]);

  return (
    <div className="space-y-5">
      {/* Department Selector Tabs (hidden when scoped to a single department) */}
      {departments.length > 1 && (
        <div className="flex items-center gap-1.5 overflow-x-auto p-1.5 scrollbar-none rounded-2xl bg-surface border border-line">
          {departments.map((dept) => {
            const isSelected = activeDeptTab === dept.id;
            return (
              <button
                key={dept.id}
                type="button"
                onClick={() => onSelectDeptTab(dept.id)}
                className={`px-3.5 py-2 rounded-xl text-xs transition-colors shrink-0 flex items-center gap-2 cursor-pointer focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand ${
                  isSelected
                    ? "bg-surface-2 text-fg font-semibold border border-line"
                    : "text-fg-muted hover:text-fg font-medium"
                }`}
              >
                <span className="font-semibold font-mono text-brand">{dept.code}</span>
                <span>{dept.name}</span>
              </button>
            );
          })}
        </div>
      )}

      {/* Department Fiscal Efficiency Banner */}
      <div className="p-5 rounded-2xl bg-surface border border-line">
        <div className="flex flex-col md:flex-row md:items-center justify-between gap-4 pb-4 border-b border-line">
          <div>
            <div className="flex items-center gap-2">
              <span className="px-2 py-0.5 rounded-md text-xs font-semibold bg-brand-soft text-brand border border-brand/20 font-mono">
                {currentDeptObj.code}
              </span>
              <span className="text-xs font-semibold text-fg-muted">
                Fiscal Clearance &amp; Due Reconciliation
              </span>
            </div>
            <h2 className="text-xl font-semibold mt-1 text-fg">
              {currentDeptObj.name}
            </h2>
          </div>

          <div className="flex items-center gap-2.5">
            <button
              type="button"
              onClick={() => {
                setAdjErrorMessage(null);
                setAdjStatusMessage(null);
                setIsAdjustmentModalOpen(true);
              }}
              className="min-h-[40px] bg-brand text-on-brand hover:bg-brand/90 rounded-xl font-semibold px-3.5 py-1.5 text-xs flex items-center gap-1.5 cursor-pointer focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand shadow-xs transition-colors"
            >
              <PlusCircle className="w-3.5 h-3.5" />
              Issue Fee / Waiver
            </button>
            <button
              type="button"
              onClick={onExportDeptCsv}
              className="min-h-[40px] bg-canvas hover:bg-surface-2 text-fg border border-line rounded-xl font-semibold px-3.5 py-1.5 text-xs flex items-center gap-1.5 cursor-pointer focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
            >
              <Download className="w-3.5 h-3.5" /> Export Department Summary (CSV)
            </button>
          </div>
        </div>

        <div className="grid grid-cols-1 sm:grid-cols-4 gap-3.5 pt-4">
          <div className="p-3.5 rounded-xl bg-canvas border border-line">
            <p className="text-xs font-semibold mb-1 text-fg-muted">Total Fee Target</p>
            <h3 className="text-lg font-semibold text-fg tabular-nums">
              ৳{currentDeptProgress.target.toLocaleString()}
            </h3>
          </div>
          <div className="p-3.5 rounded-xl bg-canvas border border-line">
            <p className="text-xs font-semibold mb-1 text-fg-muted">Tuition Collected</p>
            <h3 className="text-lg font-semibold text-success tabular-nums">
              ৳{currentDeptProgress.collected.toLocaleString()}
            </h3>
          </div>
          <div className="p-3.5 rounded-xl bg-canvas border border-line">
            <p className="text-xs font-semibold mb-1 text-fg-muted">Outstanding Due</p>
            <h3 className="text-lg font-semibold text-danger tabular-nums">
              ৳{currentDeptProgress.pending.toLocaleString()}
            </h3>
          </div>
          <div className="p-3.5 rounded-xl bg-canvas border border-line">
            <p className="text-xs font-semibold mb-1 text-fg-muted">Collection Efficiency</p>
            <div className="flex items-center gap-2">
              <h3 className="text-lg font-semibold text-brand tabular-nums">
                {currentDeptProgress.percentage}%
              </h3>
              <div className="flex-1 h-2 bg-surface-2 rounded-full overflow-hidden">
                <div
                  className="h-full bg-brand rounded-full transition-colors"
                  style={{ width: `${currentDeptProgress.percentage}%` }}
                />
              </div>
            </div>
          </div>
        </div>
      </div>

      {/* Accordion by Ordinal Semester (1st to Nth Semester) */}
      <div className="space-y-3">
        <div className="flex items-center justify-between">
          <h3 className="text-xs font-semibold text-fg-muted">
            Term-Wise Due vs. Collected Ledger ({deptSemesters[0]} to {deptSemesters[deptSemesters.length - 1]})
          </h3>
          <span className="text-xs text-fg-muted">
            {totalOverdueInDept} pending / overdue balance{totalOverdueInDept !== 1 ? "s" : ""} in {currentDeptObj.code}
          </span>
        </div>

        {semesterBreakdown.map((semData) => (
          <SemesterDuesAccordion
            key={semData.semName}
            data={semData}
            deptName={currentDeptObj.name}
            isExpanded={expandedSemester === semData.semName}
            onToggle={onToggleSemester}
            onOpenReminder={onOpenReminder}
            onViewReceipt={onViewReceipt}
          />
        ))}
      </div>

      {/* Send Due Reminder Modal */}
      <Modal
        open={Boolean(reminderModalSemester)}
        onClose={onCloseReminderModal}
        size="md"
        title={
          <div className="flex items-center gap-2">
            <div className="w-8 h-8 rounded-xl bg-warning-light border border-warning/20 text-warning flex items-center justify-center">
              <Send className="w-4 h-4" />
            </div>
            <div>
              <h3 className="text-sm font-semibold text-fg">
                Publish Portal Dues Notice
              </h3>
              <p className="text-xs font-medium text-fg-muted">
                {currentDeptObj.name} • {reminderModalSemester}
              </p>
            </div>
          </div>
        }
        description="Publish an official in-app dues notice to the Student Portal Noticeboard for pending accounts."
        footer={
          <div className="flex items-center justify-end gap-2.5 w-full">
            <button
              type="button"
              onClick={onCloseReminderModal}
              className="min-h-[40px] px-4 py-2 rounded-xl bg-canvas hover:bg-surface-2 text-fg border border-line text-xs font-semibold cursor-pointer focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
            >
              Cancel
            </button>
            <button
              type="button"
              onClick={() => onSendDueReminders(reminderChannel)}
              className="min-h-[40px] px-4 py-2 rounded-xl bg-brand text-on-brand hover:bg-brand-hover text-xs font-semibold cursor-pointer focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand flex items-center gap-1.5"
            >
              <Send className="w-3.5 h-3.5" />
              Publish In-App Notice ({overdueStudentsInSelectedSemester.length})
            </button>
          </div>
        }
      >
        <div className="space-y-4">
          {/* Notice Delivery Options */}
          <div>
            <label
              htmlFor="reminder-channel-select"
              className="block text-xs font-semibold text-fg-muted mb-1.5"
            >
              Delivery Channel
            </label>
            <Select
              id="reminder-channel-select"
              ariaLabel="Delivery Channel"
              value={reminderChannel}
              onChange={(val) =>
                setReminderChannel(val as "portal_standard" | "portal_urgent")
              }
              options={[
                {
                  value: "portal_standard",
                  label: "Portal Noticeboard / In-App Dues Notice",
                },
                {
                  value: "portal_urgent",
                  label: "Portal Noticeboard — Pinned Urgent Dues Notice",
                },
              ]}
              size="md"
              variant="surface2"
            />
          </div>

          {/* Student Recipient List */}
          <div className="p-3 rounded-xl bg-canvas border border-line max-h-48 overflow-y-auto space-y-2">
            <div className="flex items-center justify-between text-xs font-semibold text-fg-muted pb-1 border-b border-line">
              <span>Recipients ({overdueStudentsInSelectedSemester.length} students)</span>
              <span>Amount Due</span>
            </div>
            {overdueStudentsInSelectedSemester.map((s) => (
              <div
                key={s.id}
                className="flex justify-between items-center text-xs gap-2 py-1"
              >
                <div className="min-w-0">
                  <span className="font-semibold text-fg truncate block">
                    {s.user_name}
                  </span>
                  <span className="font-mono text-xs text-fg-muted">
                    {s.student_id || "N/A"} • {s.payment_method}
                  </span>
                </div>
                <span className="tabular-nums text-danger font-semibold shrink-0">
                  ৳{s.amount.toLocaleString()}
                </span>
              </div>
            ))}
          </div>

          {/* Notice Preview */}
          <div className="p-3 rounded-xl bg-surface border border-line text-xs space-y-1">
            <div className="flex items-center gap-1.5 text-fg-muted font-semibold">
              <Bell className="w-3.5 h-3.5 text-brand" />
              Portal Noticeboard Preview
            </div>
            <p className="text-fg leading-relaxed">
              &quot;Dear Student, your semester fee payment for <strong>{reminderModalSemester}</strong> is currently pending. Please settle through bKash, SSLCommerz, or university bank counters to avoid academic holds.&quot;
            </p>
          </div>
        </div>
      </Modal>

      {/* Fee & Waiver Adjustment Modal */}
      <Modal
        open={isAdjustmentModalOpen}
        onClose={() => setIsAdjustmentModalOpen(false)}
        title="Institutional Fiscal Adjustment"
        description="Issue custom administrative fee, late fine, or apply scholarship tuition waiver directly to the student ledger."
      >
        <form onSubmit={handleApplyAdjustment} className="space-y-4">
          {adjErrorMessage && (
            <div className="p-3 rounded-xl bg-danger-light border border-danger/30 text-danger text-xs font-semibold flex items-center gap-2">
              <AlertCircle className="w-4 h-4 shrink-0" />
              <span>{adjErrorMessage}</span>
            </div>
          )}

          {adjStatusMessage && (
            <div className="p-3 rounded-xl bg-success-light border border-success/30 text-success text-xs font-semibold flex items-center gap-2">
              <CheckCircle2 className="w-4 h-4 shrink-0" />
              <span>{adjStatusMessage}</span>
            </div>
          )}

          {/* Action Type Toggle */}
          <div>
            <label className="block text-xs font-semibold text-fg-muted mb-1.5">
              Adjustment Operation
            </label>
            <div className="grid grid-cols-2 gap-1 p-1 rounded-xl bg-surface-2 border border-line">
              <button
                type="button"
                onClick={() => {
                  setAdjType("custom_fee");
                  setAdjLabel("");
                  setAdjCategory("Late Fine");
                }}
                className={`py-2 px-3 rounded-lg text-xs font-medium transition-colors cursor-pointer ${
                  adjType === "custom_fee"
                    ? "bg-surface text-fg font-semibold border border-line/80 shadow-2xs"
                    : "text-fg-muted hover:text-fg"
                }`}
              >
                Issue Fee / Fine (+)
              </button>
              <button
                type="button"
                onClick={() => {
                  setAdjType("waiver");
                  setAdjLabel("Merit-Based Tuition Waiver (20%)");
                  setAdjCategory("Tuition");
                }}
                className={`py-2 px-3 rounded-lg text-xs font-medium transition-colors cursor-pointer ${
                  adjType === "waiver"
                    ? "bg-surface text-fg font-semibold border border-line/80 shadow-2xs"
                    : "text-fg-muted hover:text-fg"
                }`}
              >
                Apply Tuition Waiver (-)
              </button>
            </div>
          </div>

          {/* Student Selector */}
          <div>
            <label htmlFor="adj-student-select" className="block text-xs font-semibold text-fg-muted mb-1">
              Beneficiary / Student
            </label>
            {studentSelectOptions.length === 0 ? (
              <div className="p-3 rounded-xl bg-surface-2 border border-line text-xs text-fg-muted">
                No approved students are registered in this unit yet. Approve or enroll a student before issuing fees or waivers.
              </div>
            ) : (
              <Select
                id="adj-student-select"
                ariaLabel="Beneficiary Student"
                value={effectiveStudentId}
                onChange={setAdjStudentId}
                options={studentSelectOptions}
                size="md"
                variant="surface2"
              />
            )}
          </div>

          {/* Category */}
          {adjType === "custom_fee" && (
            <div>
              <label htmlFor="adj-category-select" className="block text-xs font-semibold text-fg-muted mb-1">
                Classification Category
              </label>
              <Select
                id="adj-category-select"
                ariaLabel="Classification Category"
                value={adjCategory}
                onChange={(val) => setAdjCategory(val as FeeCategory)}
                options={[
                  { value: "Late Fine", label: "Late Fine / Penalty" },
                  { value: "Lab", label: "Lab & Sessional Equipment Fee" },
                  { value: "Library", label: "Library & Resource Access" },
                  { value: "Exam", label: "Exam / Retake Fee" },
                  { value: "Tuition", label: "Special Tuition Adjustment" },
                  { value: "Transport", label: "Campus Shuttle / Transport" },
                ]}
                size="md"
                variant="surface2"
              />
            </div>
          )}

          {/* Label / Description */}
          <div>
            <label htmlFor="adj-label-input" className="block text-xs font-semibold text-fg-muted mb-1">
              {adjType === "custom_fee" ? "Fee Description" : "Waiver Justification / Scheme"}
            </label>
            <input
              id="adj-label-input"
              type="text"
              required
              value={adjLabel}
              onChange={(e) => setAdjLabel(e.target.value)}
              placeholder="e.g. Late Registration Surcharge"
              className="w-full min-h-[40px] px-3 py-2 rounded-xl bg-canvas border border-line text-xs font-medium text-fg focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
            />
          </div>

          {/* Amount */}
          <div>
            <label htmlFor="adj-amount-input" className="block text-xs font-semibold text-fg-muted mb-1">
              Adjustment Amount (BDT ৳)
            </label>
            <input
              id="adj-amount-input"
              type="number"
              min="100"
              step="100"
              required
              value={adjAmount}
              onChange={(e) => setAdjAmount(e.target.value)}
              placeholder="1500"
              className="w-full min-h-[40px] px-3 py-2 rounded-xl bg-canvas border border-line text-xs font-medium text-fg tabular-nums focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
            />
          </div>

          <div className="pt-2 flex items-center justify-end gap-2 border-t border-line">
            <button
              type="button"
              onClick={() => setIsAdjustmentModalOpen(false)}
              className="px-4 py-2 rounded-xl bg-surface-2 hover:bg-canvas text-xs font-semibold text-fg border border-line cursor-pointer"
            >
              Cancel
            </button>
            <button
              type="submit"
              disabled={!effectiveStudentId || studentSelectOptions.length === 0}
              className="px-4 py-2 rounded-xl bg-brand text-on-brand hover:bg-brand/90 text-xs font-semibold cursor-pointer shadow-xs disabled:opacity-40 disabled:cursor-not-allowed"
            >
              Confirm &amp; Apply
            </button>
          </div>
        </form>
      </Modal>
    </div>
  );
}
