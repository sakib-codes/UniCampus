"use client";

import React, { useRef } from "react";
import { CheckCircle2, Download, Printer } from "lucide-react";
import { Modal } from "@/components/ui/Modal";
import { Button } from "@/components/ui/Button";
import { Badge } from "@/components/ui/Badge";
import { useInstitutionBranding } from "@/hooks/useInstitutionBranding";
import { resolveInstitutionTerminology } from "@/lib/programTerminology";
import { adminService } from "@/lib/services/adminService";
import { PaymentTransaction, SemesterInvoice } from "@/types/admin";

export interface OfficialReceiptModalProps {
  open: boolean;
  onClose: () => void;
  transaction: PaymentTransaction | null;
  invoice?: SemesterInvoice | null;
  studentIdLabel?: string;
  termLabel?: string;
  unitLabel?: string;
}

export function OfficialReceiptModal({
  open,
  onClose,
  transaction,
  invoice,
  studentIdLabel,
  termLabel,
  unitLabel,
}: OfficialReceiptModalProps) {
  const receiptRef = useRef<HTMLDivElement>(null);
  const branding = useInstitutionBranding();

  if (!transaction) {
    return (
      <Modal
        open={false}
        onClose={onClose}
        size="md"
        title="Payment Receipt"
      >
        {null}
      </Modal>
    );
  }

  const fallbackTerms = resolveInstitutionTerminology(adminService.getPrograms());
  const resolvedIdLabel = studentIdLabel || fallbackTerms.studentIdLabel;
  const resolvedTermLabel = termLabel || fallbackTerms.termLabel;
  const resolvedUnitLabel = unitLabel || fallbackTerms.unitLabel;

  const formattedDate = new Date(transaction.created_at).toLocaleDateString(
    "en-US",
    {
      year: "numeric",
      month: "short",
      day: "numeric",
    }
  );

  const handlePrint = () => {
    if (typeof window !== "undefined") {
      window.print();
    }
  };

  const handleDownload = () => {
    if (typeof window === "undefined") return;
    const content = [
      `${branding.name.toUpperCase()} — PAYMENT RECEIPT`,
      `Receipt No      : ${transaction.receipt_number}`,
      `Transaction ID  : ${transaction.transaction_id}`,
      `Date            : ${new Date(transaction.created_at).toLocaleString()}`,
      `Payment Method  : ${transaction.payment_method}`,
      `Status          : ${transaction.status}`,
      ``,
      `Student         : ${transaction.user_name || invoice?.student_name || "Student"}`,
      `${resolvedIdLabel.padEnd(15, " ")} : ${transaction.student_id || invoice?.student_id || "Pending ID"}`,
      `${resolvedUnitLabel.padEnd(15, " ")} : ${transaction.department_name || invoice?.department_name || "Academic Unit"}`,
      `${resolvedTermLabel.padEnd(15, " ")} : ${transaction.semester_name || invoice?.semester_name || "Active Term"}`,
      ``,
      `Amount Paid     : BDT ৳${transaction.amount.toLocaleString()}`,
    ].join("\n");

    const blob = new Blob([content], { type: "text/plain;charset=utf-8" });
    const url = URL.createObjectURL(blob);
    const a = document.createElement("a");
    a.href = url;
    a.download = `${transaction.receipt_number}_Receipt.txt`;
    document.body.appendChild(a);
    a.click();
    document.body.removeChild(a);
    URL.revokeObjectURL(url);
  };

  const lineItems = invoice?.line_items || [
    {
      id: "1",
      label: transaction.semester_name
        ? `Tuition & Fees (${transaction.semester_name})`
        : "Institutional Fee Payment",
      category: "Tuition",
      amount: transaction.amount,
    },
  ];

  const studentName = transaction.user_name || invoice?.student_name || "Student";
  const studentId = transaction.student_id || invoice?.student_id || "Pending ID";
  const departmentName =
    transaction.department_name || invoice?.department_name || "Academic Unit";
  const semesterName =
    transaction.semester_name || invoice?.semester_name || "Active Term";

  return (
    <Modal
      open={open}
      onClose={onClose}
      size="md"
      icon={<CheckCircle2 className="w-4 h-4 text-success" />}
      title="Payment Receipt"
      description={`${branding.name} • Office of Accounts & Finance`}
      footer={
        <div className="flex flex-col-reverse sm:flex-row items-stretch sm:items-center justify-end gap-2 w-full print:hidden">
          <Button
            type="button"
            variant="secondary"
            size="md"
            leftIcon={<Download className="w-4 h-4" />}
            onClick={handleDownload}
            className="min-h-[44px] rounded-xl"
          >
            Download
          </Button>
          <Button
            type="button"
            variant="primary"
            size="md"
            leftIcon={<Printer className="w-4 h-4" />}
            onClick={handlePrint}
            className="min-h-[44px] rounded-xl"
          >
            Print Receipt
          </Button>
        </div>
      }
    >
      <div ref={receiptRef} id="printable-receipt" className="space-y-4 text-fg">
        {/* Hero Amount Summary */}
        <div className="rounded-2xl border border-line bg-surface-2/70 p-4 flex items-center justify-between gap-3">
          <div>
            <p className="text-xs font-medium text-fg-muted">Amount Paid</p>
            <p className="text-2xl sm:text-[28px] font-semibold tracking-tight text-fg tabular-nums mt-0.5">
              ৳{transaction.amount.toLocaleString()}
              <span className="text-xs font-medium text-fg-muted ml-1.5">
                BDT
              </span>
            </p>
            <p className="text-xs text-fg-muted mt-1">
              Paid via{" "}
              <span className="font-medium text-fg">
                {transaction.payment_method}
              </span>{" "}
              • <span className="tabular-nums">{formattedDate}</span>
            </p>
          </div>
          <Badge variant="success" appearance="soft">
            {transaction.status}
          </Badge>
        </div>

        {/* Key-Value Details */}
        <div className="rounded-2xl border border-line bg-surface divide-y divide-line text-xs">
          <div className="px-4 py-2.5 flex items-center justify-between gap-3">
            <span className="text-fg-muted shrink-0">Receipt No</span>
            <span className="font-mono font-medium text-fg text-right">
              {transaction.receipt_number}
            </span>
          </div>
          <div className="px-4 py-2.5 flex items-center justify-between gap-3">
            <span className="text-fg-muted shrink-0">Transaction ID</span>
            <span className="font-mono text-fg text-right break-all">
              {transaction.transaction_id}
            </span>
          </div>
          <div className="px-4 py-2.5 flex items-center justify-between gap-3">
            <span className="text-fg-muted shrink-0">Student</span>
            <span className="font-medium text-fg text-right">
              {studentName}{" "}
              <span className="font-mono text-fg-muted">({studentId})</span>
            </span>
          </div>
          <div className="px-4 py-2.5 flex items-center justify-between gap-3">
            <span className="text-fg-muted shrink-0">{resolvedUnitLabel}</span>
            <span className="font-medium text-fg text-right">
              {departmentName} • {semesterName}
            </span>
          </div>
        </div>

        {/* Itemized Breakdown */}
        <div className="rounded-2xl border border-line bg-surface overflow-hidden">
          <div className="bg-surface-2/70 px-4 py-2.5 border-b border-line flex items-center justify-between text-xs font-semibold text-fg">
            <span>Fee Breakdown</span>
            <span>Amount</span>
          </div>
          <div className="divide-y divide-line text-xs">
            {lineItems.map((item) => (
              <div
                key={item.id}
                className="px-4 py-2.5 flex items-center justify-between gap-3"
              >
                <div className="min-w-0">
                  <p className="font-medium text-fg truncate">{item.label}</p>
                  <p className="text-[11px] text-fg-muted">{item.category}</p>
                </div>
                <span className="tabular-nums font-medium text-fg shrink-0">
                  ৳{item.amount.toLocaleString()}
                </span>
              </div>
            ))}
          </div>
        </div>
      </div>
    </Modal>
  );
}
