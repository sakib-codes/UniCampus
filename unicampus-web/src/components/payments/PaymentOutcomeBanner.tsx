"use client";

import React from "react";
import { AnimatePresence, motion, useReducedMotion } from "framer-motion";
import {
  AlertCircle,
  AlertTriangle,
  CheckCircle2,
  Receipt,
  RotateCcw,
  X,
} from "lucide-react";
import { Badge } from "@/components/ui/Badge";
import { Button } from "@/components/ui/Button";

export interface PaymentOutcomeState {
  status: "VALID" | "CANCELLED" | "FAILED";
  tranId?: string;
  orderId?: string;
  amount?: number;
}

export interface PaymentOutcomeBannerProps {
  outcome: PaymentOutcomeState | null;
  canRetry: boolean;
  hasMatchingReceipt: boolean;
  onRetry: () => void;
  onViewReceipt: () => void;
  onDismiss: () => void;
}

export function PaymentOutcomeBanner({
  outcome,
  canRetry,
  hasMatchingReceipt,
  onRetry,
  onViewReceipt,
  onDismiss,
}: PaymentOutcomeBannerProps) {
  const prefersReducedMotion = useReducedMotion();

  const config =
    outcome?.status === "VALID"
      ? {
          wrapperClass: "bg-success-light border-success/30",
          iconWrapClass: "bg-surface border-success/25 text-success",
          titleClass: "text-success",
          icon: <CheckCircle2 className="w-5 h-5" />,
          badgeVariant: "success" as const,
          badgeLabel: "Verified",
          title: "Payment Verified & Settled",
          description:
            "Moneybag confirmed your payment server-side and updated your UniCampus ledger.",
        }
      : outcome?.status === "CANCELLED"
      ? {
          wrapperClass: "bg-warning-light border-warning/30",
          iconWrapClass: "bg-surface border-warning/25 text-warning",
          titleClass: "text-warning",
          icon: <AlertTriangle className="w-5 h-5" />,
          badgeVariant: "warning" as const,
          badgeLabel: "Cancelled",
          title: "Checkout Cancelled (No Charge Made)",
          description:
            "You returned from Moneybag before completing the payment. Your pending due remains unchanged.",
        }
      : {
          wrapperClass: "bg-danger-light border-danger/30",
          iconWrapClass: "bg-surface border-danger/25 text-danger",
          titleClass: "text-danger",
          icon: <AlertCircle className="w-5 h-5" />,
          badgeVariant: "danger" as const,
          badgeLabel: "Failed",
          title: "Payment Verification Failed",
          description:
            "Moneybag could not complete or verify this transaction. No amount was deducted from your ledger.",
        };

  return (
    <AnimatePresence initial={false}>
      {outcome && (
        <motion.div
          key={`${outcome.status}-${outcome.tranId || outcome.orderId || "outcome"}`}
          initial={prefersReducedMotion ? { opacity: 1 } : { opacity: 0, y: -6 }}
          animate={{ opacity: 1, y: 0 }}
          exit={prefersReducedMotion ? { opacity: 0 } : { opacity: 0, y: -6 }}
          transition={{ duration: 0.16, ease: "easeOut" }}
          role="status"
          aria-live="polite"
          className={`w-full rounded-2xl border p-4 sm:p-5 flex flex-col sm:flex-row sm:items-center justify-between gap-4 ${config.wrapperClass}`}
        >
          <div className="flex items-start gap-3 min-w-0 flex-1">
            <div
              className={`w-9 h-9 rounded-xl border flex items-center justify-center shrink-0 mt-0.5 ${config.iconWrapClass}`}
            >
              {config.icon}
            </div>

            <div className="min-w-0 flex-1 space-y-1">
              <div className="flex flex-wrap items-center gap-2">
                <h2
                  className={`text-sm sm:text-base font-semibold tracking-tight ${config.titleClass}`}
                >
                  {config.title}
                </h2>
                <Badge variant={config.badgeVariant} appearance="soft">
                  {config.badgeLabel}
                </Badge>
              </div>

              <p className="text-xs text-fg-muted leading-relaxed">
                {config.description}
              </p>

              {(outcome.tranId || outcome.orderId || (outcome.amount && outcome.amount > 0)) && (
                <div className="flex flex-wrap items-center gap-2 pt-1 text-xs">
                  {outcome.amount && outcome.amount > 0 ? (
                    <span className="inline-flex items-center px-2 py-0.5 rounded-lg bg-surface border border-line font-semibold text-fg tabular-nums">
                      ৳{outcome.amount.toLocaleString()} BDT
                    </span>
                  ) : null}
                  {outcome.tranId ? (
                    <span className="inline-flex items-center px-2 py-0.5 rounded-lg bg-surface border border-line font-mono text-fg">
                      TrxID: {outcome.tranId}
                    </span>
                  ) : outcome.orderId ? (
                    <span className="inline-flex items-center px-2 py-0.5 rounded-lg bg-surface border border-line font-mono text-fg">
                      Ref: {outcome.orderId}
                    </span>
                  ) : null}
                </div>
              )}
            </div>
          </div>

          <div className="flex items-center gap-2 shrink-0 flex-wrap">
            {outcome.status === "VALID" && hasMatchingReceipt && (
              <Button
                type="button"
                variant="primary"
                size="sm"
                leftIcon={<Receipt className="w-4 h-4" />}
                onClick={onViewReceipt}
                className="min-h-[44px] rounded-xl px-3.5"
              >
                View Receipt
              </Button>
            )}

            {(outcome.status === "CANCELLED" || outcome.status === "FAILED") &&
              canRetry && (
                <Button
                  type="button"
                  variant="primary"
                  size="sm"
                  leftIcon={<RotateCcw className="w-4 h-4" />}
                  onClick={onRetry}
                  className="min-h-[44px] rounded-xl px-3.5"
                >
                  Retry Payment
                </Button>
              )}

            <button
              type="button"
              onClick={onDismiss}
              aria-label="Dismiss payment status notice"
              className="min-h-[44px] min-w-[44px] inline-flex items-center justify-center rounded-xl bg-surface border border-line text-fg-muted hover:text-fg hover:bg-surface-2 transition-colors cursor-pointer"
            >
              <X className="w-4 h-4" />
            </button>
          </div>
        </motion.div>
      )}
    </AnimatePresence>
  );
}
