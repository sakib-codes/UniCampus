"use client";

import React, { useEffect, useRef } from "react";
import { AnimatePresence, motion, useReducedMotion } from "framer-motion";
import { AlertCircle, Info, X } from "lucide-react";
import { CheckIcon, type CheckIconHandle } from "@/components/icons/check";
import {
  TriangleAlertIcon,
  type TriangleAlertIconHandle,
} from "@/components/icons/triangle-alert";
import { cn } from "./cn";

export type ToastTone = "neutral" | "success" | "warning" | "danger";

export interface ToastProps {
  open: boolean;
  onClose?: () => void;
  title?: React.ReactNode;
  message: React.ReactNode;
  tone?: ToastTone;
  action?: React.ReactNode;
  durationMs?: number;
  className?: string;
}

function ToastToneIcon({ tone }: { tone: ToastTone }) {
  const checkRef = useRef<CheckIconHandle>(null);
  const alertRef = useRef<TriangleAlertIconHandle>(null);

  useEffect(() => {
    if (tone === "success") {
      checkRef.current?.startAnimation();
    } else if (tone === "warning") {
      alertRef.current?.startAnimation();
    }
  }, [tone]);

  if (tone === "success") {
    return <CheckIcon ref={checkRef} size={16} className="text-success shrink-0" aria-hidden="true" />;
  }
  if (tone === "warning") {
    return <TriangleAlertIcon ref={alertRef} size={16} className="text-warning shrink-0" aria-hidden="true" />;
  }
  if (tone === "danger") {
    return <AlertCircle className="w-4 h-4 text-danger shrink-0" aria-hidden="true" />;
  }
  return <Info className="w-4 h-4 text-brand shrink-0" aria-hidden="true" />;
}

const TONE_WRAP: Record<ToastTone, string> = {
  success: "bg-success-light text-success border-success/25",
  warning: "bg-warning-light text-warning border-warning/25",
  danger: "bg-danger-light text-danger border-danger/25",
  neutral: "bg-brand-soft text-brand border-brand/25",
};

const TONE_BAR: Record<ToastTone, string> = {
  success: "bg-success/75",
  warning: "bg-warning/75",
  danger: "bg-danger/75",
  neutral: "bg-brand/75",
};

export function Toast({
  open,
  onClose,
  title,
  message,
  tone = "neutral",
  action,
  durationMs = 3500,
  className,
}: ToastProps) {
  const shouldReduceMotion = useReducedMotion();
  const onCloseRef = useRef(onClose);
  const hasOnClose = Boolean(onClose);

  useEffect(() => {
    onCloseRef.current = onClose;
  }, [onClose]);

  useEffect(() => {
    if (!open || !durationMs || durationMs <= 0 || !hasOnClose) return;
    const timer = window.setTimeout(() => {
      onCloseRef.current?.();
    }, durationMs);
    return () => window.clearTimeout(timer);
  }, [open, durationMs, hasOnClose]);

  const transition = shouldReduceMotion
    ? { duration: 0 }
    : { duration: 0.22, ease: [0.22, 1, 0.36, 1] as const };

  return (
    <AnimatePresence>
      {open && (
        <motion.div
          key="ui-toast"
          role={tone === "danger" ? "alert" : "status"}
          aria-live={tone === "danger" ? "assertive" : "polite"}
          initial={shouldReduceMotion ? false : { opacity: 0, y: 14, scale: 0.96 }}
          animate={{ opacity: 1, y: 0, scale: 1 }}
          exit={shouldReduceMotion ? { opacity: 0 } : { opacity: 0, y: 8, scale: 0.97 }}
          transition={transition}
          className={cn(
            "fixed bottom-20 md:bottom-6 right-4 sm:right-6 left-4 sm:left-auto z-[80] sm:w-[368px] max-w-sm overflow-hidden bg-surface border border-line rounded-2xl shadow-lg text-fg",
            className
          )}
        >
          <div className="px-3.5 py-3 flex items-start gap-3">
            <div
              className={cn(
                "w-8 h-8 rounded-xl border flex items-center justify-center shrink-0 mt-0.5",
                TONE_WRAP[tone]
              )}
            >
              <ToastToneIcon tone={tone} />
            </div>

            <div className="min-w-0 flex-1 pt-0.5">
              {title && (
                <p className="text-sm font-semibold text-fg leading-snug tracking-tight">
                  {title}
                </p>
              )}
              <div
                className={cn(
                  "leading-relaxed",
                  title ? "text-xs text-fg-muted mt-0.5" : "text-sm text-fg font-medium"
                )}
              >
                {message}
              </div>
              {action && <div className="mt-2">{action}</div>}
            </div>

            {onClose && (
              <button
                type="button"
                onClick={onClose}
                aria-label="Dismiss notification"
                className="min-w-[44px] min-h-[44px] -my-2 -mr-2 rounded-xl inline-flex items-center justify-center text-fg-muted hover:bg-danger-light hover:text-danger transition-colors cursor-pointer shrink-0"
              >
                <X className="w-4 h-4" aria-hidden="true" />
              </button>
            )}
          </div>

          {durationMs && durationMs > 0 && !shouldReduceMotion && (
            <div className="h-[2px] w-full bg-surface-2 overflow-hidden" aria-hidden="true">
              <motion.div
                initial={{ scaleX: 1 }}
                animate={{ scaleX: 0 }}
                transition={{ duration: durationMs / 1000, ease: "linear" }}
                style={{ transformOrigin: "left center" }}
                className={cn("h-full w-full", TONE_BAR[tone])}
              />
            </div>
          )}
        </motion.div>
      )}
    </AnimatePresence>
  );
}
