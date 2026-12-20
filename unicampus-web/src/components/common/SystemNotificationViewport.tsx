"use client";

import React, { useCallback, useEffect, useRef, useState } from "react";
import Link from "next/link";
import { AnimatePresence, motion, useReducedMotion } from "framer-motion";
import {
  AlertCircle,
  ArrowRight,
  CheckCircle2,
  Info,
  TriangleAlert,
  X,
} from "lucide-react";
import {
  SYSTEM_NOTIFY_EVENT,
  type SystemNotificationPayload,
  type SystemNotificationTone,
} from "@/lib/systemNotifications";
import { RealtimePushBridge } from "@/components/common/RealtimePushBridge";
import {
  OPEN_CHAT_PEER_EVENT,
  parseMessageTargetUrl,
} from "@/lib/services/messagesService";

interface ActiveNotification {
  id: string;
  title?: string;
  message: string;
  tone: SystemNotificationTone;
  durationMs: number;
  actionLabel?: string;
  actionHref?: string;
}

const MAX_VISIBLE = 3;

const TONE_STYLES: Record<
  SystemNotificationTone,
  { iconWrap: string; bar: string; Icon: typeof Info }
> = {
  success: {
    iconWrap: "bg-success-light text-success border-success/25",
    bar: "bg-success/75",
    Icon: CheckCircle2,
  },
  warning: {
    iconWrap: "bg-warning-light text-warning border-warning/25",
    bar: "bg-warning/75",
    Icon: TriangleAlert,
  },
  danger: {
    iconWrap: "bg-danger-light text-danger border-danger/25",
    bar: "bg-danger/75",
    Icon: AlertCircle,
  },
  neutral: {
    iconWrap: "bg-brand-soft text-brand border-brand/25",
    bar: "bg-brand/75",
    Icon: Info,
  },
};

function NotificationCard({
  item,
  onDismiss,
}: {
  item: ActiveNotification;
  onDismiss: (id: string) => void;
}) {
  const reduceMotion = useReducedMotion();
  const [paused, setPaused] = useState(false);
  const remainingRef = useRef(item.durationMs);
  const startedAtRef = useRef(0);

  useEffect(() => {
    if (paused || item.durationMs <= 0) return;
    startedAtRef.current = Date.now();
    const timer = window.setTimeout(() => {
      onDismiss(item.id);
    }, Math.max(150, remainingRef.current));

    return () => {
      window.clearTimeout(timer);
      const elapsed = Date.now() - startedAtRef.current;
      remainingRef.current = Math.max(0, remainingRef.current - elapsed);
    };
  }, [item.id, item.durationMs, onDismiss, paused]);

  const { iconWrap, bar, Icon } = TONE_STYLES[item.tone];

  return (
    <motion.div
      layout="position"
      role={item.tone === "danger" ? "alert" : "status"}
      aria-live={item.tone === "danger" ? "assertive" : "polite"}
      initial={reduceMotion ? { opacity: 1 } : { opacity: 0, y: 14, scale: 0.96 }}
      animate={{ opacity: 1, y: 0, scale: 1 }}
      exit={
        reduceMotion
          ? { opacity: 0 }
          : { opacity: 0, y: 8, scale: 0.97, transition: { duration: 0.15, ease: "easeIn" } }
      }
      transition={{
        duration: 0.22,
        ease: [0.22, 1, 0.36, 1],
      }}
      onMouseEnter={() => setPaused(true)}
      onMouseLeave={() => setPaused(false)}
      onFocusCapture={() => setPaused(true)}
      onBlurCapture={() => setPaused(false)}
      className="pointer-events-auto relative w-full sm:w-[368px] overflow-hidden rounded-2xl bg-surface border border-line shadow-lg text-fg"
    >
      <div className="px-3.5 py-3 flex items-start gap-3">
        <div
          className={`w-8 h-8 rounded-xl border flex items-center justify-center shrink-0 mt-0.5 ${iconWrap}`}
          aria-hidden="true"
        >
          <Icon className="w-4 h-4" />
        </div>

        <div className="min-w-0 flex-1 pt-0.5">
          {item.title && (
            <p className="text-sm font-semibold text-fg leading-snug tracking-tight">
              {item.title}
            </p>
          )}
          <p
            className={`text-xs text-fg-muted leading-relaxed ${
              item.title ? "mt-0.5" : "text-sm text-fg font-medium"
            }`}
          >
            {item.message}
          </p>
          {item.actionLabel && item.actionHref && (
            <Link
              href={item.actionHref}
              onClick={() => {
                if (
                  typeof window !== "undefined" &&
                  item.actionHref?.startsWith("/messages")
                ) {
                  const target = parseMessageTargetUrl(item.actionHref);
                  if (target.peerId || target.threadId) {
                    window.dispatchEvent(
                      new CustomEvent(OPEN_CHAT_PEER_EVENT, {
                        detail: target,
                      })
                    );
                  }
                }
                onDismiss(item.id);
              }}
              className="mt-2 inline-flex items-center gap-1 text-xs font-semibold text-brand hover:underline"
            >
              <span>{item.actionLabel}</span>
              <ArrowRight className="w-3 h-3" aria-hidden="true" />
            </Link>
          )}
        </div>

        <button
          type="button"
          onClick={() => onDismiss(item.id)}
          aria-label="Dismiss notification"
          className="min-w-[44px] min-h-[44px] -my-2 -mr-2 rounded-xl inline-flex items-center justify-center text-fg-muted hover:bg-danger-light hover:text-danger transition-colors cursor-pointer shrink-0"
        >
          <X className="w-4 h-4" aria-hidden="true" />
        </button>
      </div>

      {/* Subtle bottom auto-dismiss progress hairline */}
      {item.durationMs > 0 && !reduceMotion && (
        <div className="h-[2px] w-full bg-surface-2 overflow-hidden" aria-hidden="true">
          <motion.div
            initial={{ scaleX: 1 }}
            animate={{ scaleX: paused ? undefined : 0 }}
            transition={{ duration: item.durationMs / 1000, ease: "linear" }}
            style={{ transformOrigin: "left center" }}
            className={`h-full w-full ${bar}`}
          />
        </div>
      )}
    </motion.div>
  );
}

export function SystemNotificationViewport() {
  const [items, setItems] = useState<ActiveNotification[]>([]);

  const dismiss = useCallback((id: string) => {
    setItems((prev) => prev.filter((item) => item.id !== id));
  }, []);

  const push = useCallback((payload: SystemNotificationPayload) => {
    const id =
      payload.id || `sys-notif-${Date.now()}-${Math.random().toString(36).slice(2, 7)}`;
    const nextItem: ActiveNotification = {
      id,
      title: payload.title,
      message: payload.message,
      tone: payload.tone || "neutral",
      durationMs: payload.durationMs ?? 4200,
      actionLabel: payload.actionLabel,
      actionHref: payload.actionHref,
    };

    setItems((prev) => {
      // Deduplicate identical consecutive notifications
      const filtered = prev.filter(
        (existing) =>
          !(existing.title === nextItem.title && existing.message === nextItem.message)
      );
      return [...filtered.slice(-(MAX_VISIBLE - 1)), nextItem];
    });
  }, []);

  useEffect(() => {
    const onNotify = (event: Event) => {
      const detail = (event as CustomEvent<SystemNotificationPayload>).detail;
      if (detail?.message) push(detail);
    };

    const onOffline = () => {
      push({
        id: "sys-connectivity",
        title: "Connection lost",
        message: "You're currently offline. Changes will sync automatically once reconnected.",
        tone: "warning",
        durationMs: 6000,
      });
    };

    const onOnline = () => {
      push({
        id: "sys-connectivity",
        title: "Back online",
        message: "Live UniCampus sync has resumed.",
        tone: "success",
        durationMs: 3200,
      });
    };

    window.addEventListener(SYSTEM_NOTIFY_EVENT, onNotify);
    window.addEventListener("offline", onOffline);
    window.addEventListener("online", onOnline);

    return () => {
      window.removeEventListener(SYSTEM_NOTIFY_EVENT, onNotify);
      window.removeEventListener("offline", onOffline);
      window.removeEventListener("online", onOnline);
    };
  }, [push]);

  return (
    <>
      <RealtimePushBridge />
      <div
        aria-label="System notifications"
        className="fixed bottom-20 md:bottom-6 right-4 sm:right-6 left-4 sm:left-auto z-[70] pointer-events-none flex flex-col items-end gap-2.5"
      >
        <AnimatePresence mode="popLayout" initial={false}>
          {items.map((item) => (
            <NotificationCard key={item.id} item={item} onDismiss={dismiss} />
          ))}
        </AnimatePresence>
      </div>
    </>
  );
}
