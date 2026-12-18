"use client";

import React, { useEffect, useState } from "react";
import { AlertCircle, ArrowUpRight, Lock, ShieldCheck } from "lucide-react";
import { Modal } from "@/components/ui/Modal";
import { Button } from "@/components/ui/Button";
import { Badge } from "@/components/ui/Badge";
import { PaymentTransaction, SemesterInvoice } from "@/types/admin";
import { adminService } from "@/lib/services/adminService";
import {
  studentPaymentService,
  type StudentInvoiceQueryContext,
} from "@/lib/services/studentPaymentService";
import { isUuid, supabaseSyncBridge } from "@/lib/supabase/syncBridge";

export interface PaymentGatewayModalProps {
  open: boolean;
  onClose: () => void;
  invoice: SemesterInvoice;
  payableAmount: number;
  initialGateway?: "moneybag";
  payer?: {
    id: string;
    studentId: string;
    name: string;
    email?: string;
    departmentName: string;
    departmentId?: string;
    semesterName?: string;
  };
  onSuccess: (transaction: PaymentTransaction, invoice: SemesterInvoice) => void;
}

export function PaymentGatewayModal({
  open,
  onClose,
  invoice,
  payableAmount,
  payer,
  onSuccess,
}: PaymentGatewayModalProps) {
  const payerName = payer?.name || invoice.student_name || "Student";
  const payerEmail = payer?.email || "";

  const [loading, setLoading] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const resolvedStudentProfileId =
    payer?.id || invoice.student_profile_id || undefined;
  const resolvedStudentId = payer?.studentId || invoice.student_id;
  const resolvedSemesterName = payer?.semesterName || invoice.semester_name;
  const resolvedInvoiceUuid =
    isUuid(invoice.id) && !invoice.payment_id ? invoice.id : undefined;
  const resolvedExistingPaymentId = invoice.payment_id
    ? invoice.payment_id
    : undefined;

  const studentCtx: StudentInvoiceQueryContext = {
    id: resolvedStudentProfileId,
    studentId: resolvedStudentId,
    name: payerName,
    departmentName: payer?.departmentName || invoice.department_name,
    semesterName: resolvedSemesterName,
    billingModel: invoice.billing_model,
    enrolledCredits: invoice.enrolled_credits,
    perCreditRate: invoice.per_credit_rate,
    baseTermFee: invoice.base_term_fee,
  };

  const buildSettlementInvoicePayload = () => ({
    invoiceNo: invoice.invoice_no,
    studentId: resolvedStudentId,
    studentName: payerName,
    departmentId: payer?.departmentId || invoice.department_id || null,
    departmentName: payer?.departmentName || invoice.department_name,
    semesterName: resolvedSemesterName,
    termLabel: invoice.term_label,
    invoiceType:
      invoice.invoice_type ||
      (invoice.billing_model === "monthly"
        ? "monthly"
        : invoice.billing_model === "per_credit"
          ? "per_credit"
          : "tuition"),
    billingModel: invoice.billing_model || "fixed_term",
    billingPeriod: invoice.billing_period ?? null,
    enrolledCredits: invoice.enrolled_credits ?? null,
    perCreditRate: invoice.per_credit_rate ?? null,
    baseTermFee: invoice.base_term_fee ?? null,
    dueDate: invoice.due_date,
    lineItems: invoice.line_items,
    totalAmount: invoice.total_amount,
  });

  useEffect(() => {
    if (open) {
      queueMicrotask(() => {
        setError(null);
        setLoading(false);
      });
    }
  }, [open]);

  const handleMoneybagStart = async () => {
    setError(null);
    setLoading(true);

    try {
      const res = await fetch("/api/payments/moneybag/init", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          amount: payableAmount,
          invoiceId: invoice.invoice_no,
          invoiceUuid: resolvedInvoiceUuid,
          existingPaymentId: resolvedExistingPaymentId,
          studentProfileId: resolvedStudentProfileId,
          studentId: resolvedStudentId,
          semesterName: resolvedSemesterName,
          departmentName: payer?.departmentName || invoice.department_name,
          studentName: payerName,
          studentEmail: payerEmail,
        }),
      });

      const data = await res.json().catch(() => ({}));
      if (!res.ok) {
        setLoading(false);
        setError(
          data.error ||
            data.message ||
            "Unable to initialize Moneybag checkout session."
        );
        return;
      }

      if (data.mode === "live_sandbox" && data.redirectUrl) {
        window.location.href = data.redirectUrl;
        return;
      }

      if (data.mode !== "interactive_demo") {
        setLoading(false);
        setError("Moneybag gateway did not return a valid checkout session.");
        return;
      }

      if (supabaseSyncBridge.isLive()) {
        const completeRes = await fetch("/api/payments/sandbox/complete", {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({
            gateway: "moneybag",
            amount: payableAmount,
            trxId: data.tran_id,
            invoiceUuid: resolvedInvoiceUuid,
            invoiceNo: invoice.invoice_no,
            existingPaymentId: resolvedExistingPaymentId,
            studentProfileId: resolvedStudentProfileId,
            studentId: resolvedStudentId,
            studentName: payerName,
            departmentName: payer?.departmentName || invoice.department_name,
            semesterName: resolvedSemesterName,
            billingPeriod: invoice.billing_period ?? null,
            enrolledCredits: invoice.enrolled_credits ?? null,
            perCreditRate: invoice.per_credit_rate ?? null,
            invoicePayload: buildSettlementInvoicePayload(),
          }),
        });
        const completeData = await completeRes.json().catch(() => ({}));
        if (!completeRes.ok || !completeData.ok || !completeData.transaction) {
          setLoading(false);
          setError(
            completeData.error ||
              "Failed to settle verified Moneybag payment in institutional ledger."
          );
          return;
        }
        await Promise.all([
          adminService.hydrateFromSupabase(true),
          studentPaymentService.hydrateFromSupabase(studentCtx, true),
        ]);
        setLoading(false);
        onSuccess(completeData.transaction, completeData.invoice || invoice);
        onClose();
        return;
      }

      setLoading(false);
      const recorded = studentPaymentService.recordGatewayPayment({
        invoiceId: invoice.id,
        amount: payableAmount,
        gateway: "moneybag",
        trxId: data.tran_id,
        payer,
      });
      if (!recorded) {
        setError(
          "Unable to locate an active invoice for this payment. Please refresh and try again."
        );
        return;
      }

      onSuccess(recorded.transaction, recorded.invoice);
      onClose();
    } catch {
      setLoading(false);
      setError(
        "Network error while connecting to Moneybag gateway. No charge was recorded."
      );
    }
  };

  return (
    <Modal
      open={open}
      onClose={onClose}
      size="sm"
      icon={<Lock className="w-4 h-4 text-brand" />}
      title="Confirm Payment"
      description={`${invoice.semester_name} • ${invoice.invoice_no}`}
    >
      <div className="space-y-4">
        {error && (
          <div className="p-3 rounded-xl bg-danger-light border border-danger/25 text-danger text-xs flex items-start gap-2">
            <AlertCircle className="w-4 h-4 shrink-0 mt-0.5" />
            <span>{error}</span>
          </div>
        )}

        {/* Calm Summary Card */}
        <div className="rounded-2xl border border-line bg-surface-2/70 p-4 space-y-3.5">
          <div className="flex items-start justify-between gap-3">
            <div>
              <p className="text-xs font-medium text-fg-muted">Total Payable</p>
              <p className="text-2xl sm:text-[28px] font-semibold tracking-tight text-fg tabular-nums mt-0.5">
                ৳{payableAmount.toLocaleString()}
                <span className="text-xs font-medium text-fg-muted ml-1.5">
                  BDT
                </span>
              </p>
            </div>
            <Badge variant="brand" appearance="soft">
              Moneybag
            </Badge>
          </div>

          <div className="border-t border-line pt-3 space-y-2 text-xs">
            <div className="flex items-center justify-between gap-3">
              <span className="text-fg-muted">Student</span>
              <span className="font-medium text-fg text-right truncate">
                {payerName}
              </span>
            </div>
            <div className="flex items-center justify-between gap-3">
              <span className="text-fg-muted">Invoice</span>
              <span className="font-mono text-fg">{invoice.invoice_no}</span>
            </div>
          </div>
        </div>

        {/* Supported Channels */}
        <div className="space-y-2">
          <div className="flex flex-wrap items-center gap-1.5">
            {["Cards", "bKash", "Nagad", "Net Banking"].map((channel) => (
              <span
                key={channel}
                className="px-2.5 py-1 rounded-lg bg-surface-2 border border-line text-[11px] font-medium text-fg-muted"
              >
                {channel}
              </span>
            ))}
          </div>
          <div className="flex items-center gap-2 text-xs text-fg-muted pt-0.5">
            <ShieldCheck className="w-4 h-4 text-success shrink-0" />
            <span>
              Verified server-side before your official receipt is issued.
            </span>
          </div>
        </div>

        {/* Actions */}
        <div className="pt-1 flex flex-col gap-2">
          <Button
            type="button"
            variant="primary"
            size="md"
            loading={loading}
            rightIcon={<ArrowUpRight className="w-4 h-4" />}
            onClick={handleMoneybagStart}
            className="w-full min-h-[44px] rounded-xl font-semibold"
          >
            Pay ৳{payableAmount.toLocaleString()} via Moneybag
          </Button>
          <Button
            type="button"
            variant="ghost"
            size="md"
            disabled={loading}
            onClick={onClose}
            className="w-full min-h-[44px] rounded-xl text-fg-muted"
          >
            Cancel
          </Button>
        </div>
      </div>
    </Modal>
  );
}
