export type SystemNotificationTone = "neutral" | "success" | "warning" | "danger";

export interface SystemNotificationPayload {
  id?: string;
  title?: string;
  message: string;
  tone?: SystemNotificationTone;
  durationMs?: number;
  actionLabel?: string;
  actionHref?: string;
}

export const SYSTEM_NOTIFY_EVENT = "unicampus:system-notify";

/**
 * Dispatch a global lower-right system notification that persists across route transitions.
 * Safe to call from any client component, context, or service.
 */
export function notifySystem(payload: SystemNotificationPayload): void {
  if (typeof window === "undefined") return;
  window.dispatchEvent(
    new CustomEvent<SystemNotificationPayload>(SYSTEM_NOTIFY_EVENT, {
      detail: {
        tone: "neutral",
        durationMs: 4200,
        ...payload,
      },
    })
  );
}
