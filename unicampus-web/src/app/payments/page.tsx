"use client";

import React, { useState, useEffect, useCallback, useMemo } from "react";
import { CheckCircle2, CreditCard, AlertCircle } from "lucide-react";
import { ACTIVE_TERM, CANONICAL_STUDENT } from "@/lib/canonicalCampus";
import { resolveStudentIdentity } from "@/lib/activeIdentity";
import { useMaintenanceLockdown } from "@/lib/adminSettings";
import { resolveProgramTerminology } from "@/lib/programTerminology";
import { buildLiveAdvisingOfferings } from "@/components/advising/advisingData";
import { useAdminAuth } from "@/context/AdminAuthContext";
import {
  studentPaymentService,
  type StudentInvoiceQueryContext,
} from "@/lib/services/studentPaymentService";
import { adminService, PROGRAMS_UPDATED_EVENT } from "@/lib/services/adminService";
import {
  advisingService,
  calculateSubmissionCredits,
} from "@/lib/services/advisingService";
import { PaymentTransaction, Profile, SemesterInvoice } from "@/types/admin";
import { Tabs, TabPanel, TabOption } from "@/components/ui/Tabs";
import { Collapse } from "@/components/ui/Collapse";
import { Button } from "@/components/ui/Button";
import { PaymentKpiStrip } from "@/components/payments/PaymentKpiStrip";
import { SemesterFeesTab } from "@/components/payments/SemesterFeesTab";
import { PaymentHistoryTab } from "@/components/payments/PaymentHistoryTab";
import { PaymentMethodsGuideTab } from "@/components/payments/PaymentMethodsGuideTab";
import { PaymentGatewayModal } from "@/components/payments/PaymentGatewayModal";
import { OfficialReceiptModal } from "@/components/payments/OfficialReceiptModal";
import {
  PaymentOutcomeBanner,
  type PaymentOutcomeState,
} from "@/components/payments/PaymentOutcomeBanner";

type PaymentTabKey = "semesters" | "history" | "guide";

export default function PaymentsPage() {
  const { currentUser, isDemoMode } = useAdminAuth();
  const { isLocked: isMaintenanceLocked, reason: maintenanceReason } =
    useMaintenanceLockdown(currentUser?.role);
  const [activeTab, setActiveTab] = useState<PaymentTabKey>("semesters");
  const [invoices, setInvoices] = useState<SemesterInvoice[]>([]);
  const [transactions, setTransactions] = useState<PaymentTransaction[]>([]);
  const [toastMessage, setToastMessage] = useState<string | null>(null);
  const [gatewayOutcome, setGatewayOutcome] =
    useState<PaymentOutcomeState | null>(null);
  const [profileTick, setProfileTick] = useState(0);

  const departments = useMemo(() => {
    void profileTick;
    return adminService.getDepartments();
  }, [profileTick]);

  const programs = useMemo(() => {
    void profileTick;
    return adminService.getPrograms();
  }, [profileTick]);

  const subjects = useMemo(() => {
    void profileTick;
    return adminService.getSubjects();
  }, [profileTick]);

  const student = useMemo(
    () => resolveStudentIdentity(currentUser, isDemoMode, departments, programs, subjects),
    [currentUser, isDemoMode, departments, programs, subjects]
  );

  const activeDepartment = useMemo(
    () => departments.find((d) => d.id === student.departmentId),
    [departments, student.departmentId]
  );

  const activeProgram = useMemo(
    () =>
      programs.find(
        (p) => p.id === student.programId || p.slug === student.programSlug
      ) || null,
    [programs, student.programId, student.programSlug]
  );

  const terminology = useMemo(
    () => resolveProgramTerminology(activeProgram),
    [activeProgram]
  );

  const billingModel = student.billingModel;

  const paymentTabs = useMemo<readonly TabOption<PaymentTabKey>[]>(() => {
    const primaryLabel =
      billingModel === "monthly"
        ? "Monthly Tuition & Fees"
        : billingModel === "per_credit"
          ? "Per-Credit Tuition & Dues"
          : "Semester-Wise Fees & Dues";
    return [
      { id: "semesters", label: primaryLabel },
      { id: "history", label: "Payment History & Receipts" },
      { id: "guide", label: "Payment Methods & Sandbox Guide" },
    ];
  }, [billingModel]);

  const billingModelBadge =
    billingModel === "monthly"
      ? "Monthly Tuition Model"
      : billingModel === "per_credit"
        ? "Per-Credit Billing"
        : "Fixed Term Billing";

  const studentProfile = useMemo<Profile | null>(() => {
    void profileTick;
    const profiles = adminService.getProfiles();
    return (
      profiles.find(
        (p) =>
          (currentUser?.id && p.id === currentUser.id) ||
          (student.studentId && p.student_id === student.studentId) ||
          (isDemoMode &&
            ((Boolean(CANONICAL_STUDENT.studentId) &&
              p.student_id === CANONICAL_STUDENT.studentId) ||
              p.id === "user-stud-1"))
      ) || currentUser || null
    );
  }, [profileTick, currentUser, student.studentId, isDemoMode]);

  // Gateway Modal State
  const [isGatewayOpen, setIsGatewayOpen] = useState(false);
  const [gatewayInvoice, setGatewayInvoice] = useState<SemesterInvoice | null>(null);
  const [gatewayAmount, setGatewayAmount] = useState<number>(0);
  const [gatewayInitialChannel, setGatewayInitialChannel] = useState<"moneybag">(
    "moneybag"
  );

  // Receipt Modal State
  const [isReceiptOpen, setIsReceiptOpen] = useState(false);
  const [activeReceiptTransaction, setActiveReceiptTransaction] =
    useState<PaymentTransaction | null>(null);
  const [activeReceiptInvoice, setActiveReceiptInvoice] =
    useState<SemesterInvoice | null>(null);

  const enrolledCredits = useMemo(() => {
    void profileTick;
    if (!student.studentId) return null;
    const submission = advisingService.getStudentSubmission(student.studentId);
    if (!submission || submission.status !== "approved" || submission.items.length === 0) {
      return null;
    }
    const offerings = buildLiveAdvisingOfferings({
      subjects,
      routines: adminService.getRoutines(),
      departments,
      semesters: adminService.getSemesters(),
      departmentId: student.departmentId,
      departmentCode: student.departmentCode,
    });
    return calculateSubmissionCredits(submission.items, offerings, subjects);
  }, [departments, profileTick, student.departmentCode, student.departmentId, student.studentId, subjects]);

  const queryStudent = useMemo<StudentInvoiceQueryContext>(
    () => ({
      id: student.id,
      studentId: student.studentId,
      name: student.name,
      departmentName: student.departmentName,
      semesterName: student.semester,
      billingModel: student.billingModel,
      monthlyTuitionFee:
        activeDepartment?.monthly_tuition_fee ??
        activeProgram?.default_tuition_amount ??
        null,
      perCreditRate:
        activeDepartment?.per_credit_rate ??
        activeProgram?.per_credit_rate ??
        null,
      baseTermFee:
        activeDepartment?.base_term_fee ??
        activeProgram?.base_term_fee ??
        null,
      enrolledCredits,
    }),
    [
      activeDepartment?.base_term_fee,
      activeDepartment?.monthly_tuition_fee,
      activeDepartment?.per_credit_rate,
      activeProgram?.base_term_fee,
      activeProgram?.default_tuition_amount,
      activeProgram?.per_credit_rate,
      enrolledCredits,
      student.billingModel,
      student.departmentName,
      student.id,
      student.name,
      student.semester,
      student.studentId,
    ]
  );

  const loadPaymentData = useCallback(() => {
    const invs = studentPaymentService.getInvoices(queryStudent);
    const txns = studentPaymentService.getStudentTransactions(queryStudent);
    setInvoices(invs);
    setTransactions(txns);
  }, [queryStudent]);

  useEffect(() => {
    let isReturningValid = false;
    if (typeof window !== "undefined") {
      const params = new URLSearchParams(window.location.search);
      const status = (params.get("status") || "").toUpperCase();
      const tranId = params.get("tran_id")?.trim() || undefined;
      const orderId = params.get("order_id")?.trim() || undefined;
      const rawAmount = Number(params.get("amount") || 0);
      const amount = Number.isFinite(rawAmount) && rawAmount > 0 ? rawAmount : undefined;

      if (status === "VALID" || status === "FAILED" || status === "CANCELLED") {
        if (status === "VALID") {
          isReturningValid = true;
        }
        queueMicrotask(() => {
          setGatewayOutcome({
            status,
            tranId,
            orderId,
            amount,
          });
        });
        window.history.replaceState(null, "", window.location.pathname);
      }
    }

    void Promise.all([
      adminService.hydrateFromSupabase(isReturningValid),
      advisingService.hydrateFromSupabase(isReturningValid),
    ]).then(() =>
      studentPaymentService.hydrateFromSupabase(queryStudent, isReturningValid)
    ).then(() => {
      loadPaymentData();
    });

    queueMicrotask(() => {
      loadPaymentData();
    });

    const handleFinanceUpdated = () => {
      loadPaymentData();
    };
    const handleProfilesUpdated = () => {
      setProfileTick((t) => t + 1);
    };
    window.addEventListener("unicampus:finance-updated", handleFinanceUpdated);
    window.addEventListener("unicampus:advising-updated", handleProfilesUpdated);
    window.addEventListener("unicampus:profiles-updated", handleProfilesUpdated);
    window.addEventListener("unicampus:departments-updated", handleProfilesUpdated);
    window.addEventListener(PROGRAMS_UPDATED_EVENT, handleProfilesUpdated);
    window.addEventListener("storage", handleProfilesUpdated);
    return () => {
      window.removeEventListener("unicampus:finance-updated", handleFinanceUpdated);
      window.removeEventListener("unicampus:advising-updated", handleProfilesUpdated);
      window.removeEventListener("unicampus:profiles-updated", handleProfilesUpdated);
      window.removeEventListener("unicampus:departments-updated", handleProfilesUpdated);
      window.removeEventListener(PROGRAMS_UPDATED_EVENT, handleProfilesUpdated);
      window.removeEventListener("storage", handleProfilesUpdated);
    };
  }, [loadPaymentData, queryStudent]);

  const showToast = useCallback((msg: string) => {
    setToastMessage(msg);
    setTimeout(() => setToastMessage(null), 3500);
  }, []);

  const currentSemesterInvoice = invoices[0] || null;
  const currentSemesterDue = currentSemesterInvoice?.due_amount || 0;

  // Open Gateway Handler
  const handleOpenGateway = useCallback(
    (
      invoice: SemesterInvoice,
      amount: number,
      gateway: "moneybag" = "moneybag"
    ) => {
      if (isMaintenanceLocked) {
        showToast(maintenanceReason);
        return;
      }
      setGatewayInvoice(invoice);
      setGatewayAmount(amount);
      setGatewayInitialChannel(gateway);
      setIsGatewayOpen(true);
    },
    [isMaintenanceLocked, maintenanceReason, showToast]
  );

  // Top CTA Click: pay current semester due
  const handleTopCtaPay = () => {
    if (isMaintenanceLocked) {
      showToast(maintenanceReason);
      return;
    }
    if (currentSemesterInvoice && currentSemesterDue > 0) {
      handleOpenGateway(currentSemesterInvoice, currentSemesterDue, "moneybag");
    }
  };

  // Payment Completed Handler
  const handlePaymentSuccess = useCallback(
    (newTxn: PaymentTransaction, updatedInvoice: SemesterInvoice) => {
      loadPaymentData();
      showToast(
        `Payment of ৳${newTxn.amount.toLocaleString()} confirmed! Receipt ${newTxn.receipt_number} generated.`
      );
      // Automatically open receipt
      setActiveReceiptTransaction(newTxn);
      setActiveReceiptInvoice(updatedInvoice);
      setIsReceiptOpen(true);
    },
    [loadPaymentData, showToast]
  );

  // View Receipt for a semester invoice
  const handleViewSemesterReceipt = useCallback(
    (invoice: SemesterInvoice) => {
      // Find matching transaction
      const match = transactions.find(
        (t) =>
          (t.invoice_id && t.invoice_id === invoice.id) ||
          t.receipt_number === invoice.invoice_no ||
          (invoice.receipt_number && t.receipt_number === invoice.receipt_number) ||
          t.semester_name === invoice.semester_name
      );
      if (match) {
        setActiveReceiptTransaction(match);
        setActiveReceiptInvoice(invoice);
        setIsReceiptOpen(true);
      } else {
        // Fallback synthetic transaction
        const fallbackTxn: PaymentTransaction = {
          id: `txn-${invoice.id}`,
          transaction_id: `TXN-${invoice.last_paid_at?.slice(0, 10).replace(/-/g, "") || new Date().toISOString().slice(0, 10).replace(/-/g, "")}-1042`,
          receipt_number: `REC-${invoice.invoice_no.slice(-6)}`,
          user_name: invoice.student_name,
          student_id: invoice.student_id,
          user_id: student.id,
          department_name: invoice.department_name,
          semester_name: invoice.semester_name,
          type: "student_fee",
          amount: invoice.paid_amount,
          payment_method: "bKash",
          status: "Paid",
          created_at: invoice.last_paid_at || new Date().toISOString(),
        };
        setActiveReceiptTransaction(fallbackTxn);
        setActiveReceiptInvoice(invoice);
        setIsReceiptOpen(true);
      }
    },
        [transactions, student.id]
  );

  // View Receipt directly from transaction row
  const handleViewTransactionReceipt = useCallback(
    (transaction: PaymentTransaction) => {
      const matchInv = invoices.find(
        (inv) =>
          (transaction.invoice_id && inv.id === transaction.invoice_id) ||
          inv.invoice_no === transaction.receipt_number ||
          inv.semester_name === transaction.semester_name
      );
      setActiveReceiptTransaction(transaction);
      setActiveReceiptInvoice(matchInv || null);
      setIsReceiptOpen(true);
    },
    [invoices]
  );

  return (
    <div className="space-y-6 pb-12">
      {/* Toast Feedback */}
      {toastMessage && (
        <div
          role="status"
          aria-live="polite"
          className="fixed bottom-6 right-6 z-50 p-4 rounded-2xl bg-surface border border-line shadow-md text-sm text-fg flex items-center gap-3 max-w-md"
        >
          <CheckCircle2 className="w-5 h-5 text-success shrink-0" />
          <span>{toastMessage}</span>
        </div>
      )}

      {/* Financial Hold Notice */}
      <Collapse open={Boolean(studentProfile?.financial_hold)} suppressStackMargin spacingClassName="pb-2">
        {studentProfile && (
          <div className="p-4 rounded-2xl bg-danger-light border border-danger/30 flex items-start gap-3.5 text-xs">
            <div className="w-8 h-8 rounded-xl bg-danger text-on-brand flex items-center justify-center shrink-0 mt-0.5">
              <AlertCircle className="w-4 h-4" />
            </div>
            <div>
              <div className="flex items-center gap-2">
                <span className="font-semibold text-danger text-sm">
                  Active Financial Hold on Student Ledger
                </span>
                <span className="px-2 py-0.5 rounded text-[10px] font-bold bg-danger/10 text-danger border border-danger/25 uppercase">
                  Restriction Enforced
                </span>
              </div>
              <p className="text-fg-muted font-sans mt-1 leading-relaxed">
                {studentProfile.hold_reason ||
                  "Your account is under financial hold due to outstanding semester tuition dues. Completing payment for the current term will automatically clear this hold immediately."}
              </p>
            </div>
          </div>
        )}
      </Collapse>

      {/* 1. Page Header */}
      <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-4">
        <div>
          <div className="flex items-center gap-2.5 flex-wrap">
            <h1 className="text-2xl sm:text-[28px] font-semibold text-fg tracking-tight">
              {billingModel === "monthly"
                ? "Monthly Tuition & Fee Payments"
                : "Tuition & Fee Payments"}
            </h1>
            <span className="px-2.5 py-0.5 rounded-full bg-brand-soft text-brand border border-brand/25 text-xs font-semibold">
              {billingModelBadge}
            </span>
          </div>
          <p className="text-xs sm:text-sm text-fg-muted mt-1">
            {student.name} • {terminology.studentIdLabel}:{" "}
            <span className="font-mono text-fg">{student.studentId}</span> •{" "}
            {student.departmentName} • {student.semester || ACTIVE_TERM}
          </p>
        </div>

        {/* Primary CTA */}
        <div>
          {currentSemesterDue > 0 ? (
            <Button
              type="button"
              variant="primary"
              size="md"
              disabled={isMaintenanceLocked}
              leftIcon={<CreditCard className="w-4 h-4 text-on-brand" />}
              onClick={handleTopCtaPay}
              className="bg-brand hover:bg-brand-hover text-on-brand rounded-xl min-h-[44px] px-4 font-semibold shadow-xs"
            >
              Pay Current Due (৳{currentSemesterDue.toLocaleString()})
            </Button>
          ) : (
            <div className="inline-flex items-center gap-2 px-4 py-2.5 rounded-xl bg-success-light border border-success/20 text-success text-sm font-semibold">
              <CheckCircle2 className="w-4 h-4" />
              <span>All Dues Cleared</span>
            </div>
          )}
        </div>
      </div>

      {/* Gateway Return Outcome Banner */}
      <PaymentOutcomeBanner
        outcome={gatewayOutcome}
        canRetry={currentSemesterDue > 0 && !isMaintenanceLocked}
        hasMatchingReceipt={Boolean(
          gatewayOutcome?.tranId &&
            transactions.some((t) => t.transaction_id === gatewayOutcome.tranId)
        )}
        onRetry={() => {
          setGatewayOutcome(null);
          handleTopCtaPay();
        }}
        onViewReceipt={() => {
          const match = gatewayOutcome?.tranId
            ? transactions.find((t) => t.transaction_id === gatewayOutcome.tranId)
            : undefined;
          if (match) {
            handleViewTransactionReceipt(match);
          }
        }}
        onDismiss={() => setGatewayOutcome(null)}
      />

      {/* 2. Top KPI Summary Strip */}
      <PaymentKpiStrip invoices={invoices} transactions={transactions} />

      {/* 3. Segmented Navigation Tabs */}
      <div className="pt-2">
        <Tabs
          tabs={paymentTabs}
          value={activeTab}
          onChange={(tab) => setActiveTab(tab)}
          variant="segmented"
          size="md"
          ariaLabel="Tuition payment sections"
        />
      </div>

      {/* Tab Panels */}
      <TabPanel tabKey={activeTab}>
        {activeTab === "semesters" && (
          <SemesterFeesTab
            invoices={invoices}
            isMaintenanceLocked={isMaintenanceLocked}
            onOpenGateway={handleOpenGateway}
            onViewReceipt={handleViewSemesterReceipt}
          />
        )}

        {activeTab === "history" && (
          <PaymentHistoryTab
            transactions={transactions}
            departmentIdOrName={student.departmentId || student.departmentName}
            onViewReceipt={handleViewTransactionReceipt}
          />
        )}

        {activeTab === "guide" && <PaymentMethodsGuideTab />}
      </TabPanel>

      {/* Modals */}
      {gatewayInvoice && (
        <PaymentGatewayModal
          open={isGatewayOpen}
          onClose={() => setIsGatewayOpen(false)}
          invoice={gatewayInvoice}
          payableAmount={gatewayAmount}
          initialGateway={gatewayInitialChannel}
          payer={{
            id: student.id,
            studentId: student.studentId,
            name: student.name,
            email: student.email,
            departmentName: student.departmentName,
            departmentId: student.departmentId,
            semesterName: student.semester,
          }}
          onSuccess={handlePaymentSuccess}
        />
      )}

      {activeReceiptTransaction && (
        <OfficialReceiptModal
          open={isReceiptOpen}
          onClose={() => setIsReceiptOpen(false)}
          transaction={activeReceiptTransaction}
          invoice={activeReceiptInvoice}
          studentIdLabel={terminology.studentIdLabel}
          termLabel={terminology.termLabel}
          unitLabel={terminology.unitLabel}
        />
      )}
    </div>
  );
}
