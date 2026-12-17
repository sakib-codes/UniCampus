export type PushTargetType =
  | "all"
  | "role"
  | "department"
  | "semester"
  | "user"
  | "users";

export type PushCategory =
  | "general"
  | "notice"
  | "message"
  | "academic"
  | "finance"
  | "attendance"
  | "call"
  | "system";

export interface SendPushRequest {
  title: string;
  body: string;
  category?: PushCategory;
  action_url?: string;
  metadata?: Record<string, unknown>;
  target_type: PushTargetType;
  target_role?: "student" | "teacher" | "admin" | null;
  target_department_id?: string | null;
  target_semester_id?: string | null;
  target_user_id?: string | null;
  target_user_ids?: string[] | null;
}

export interface PushNotificationRecord {
  id: string;
  title: string;
  body: string;
  category: PushCategory;
  action_url?: string | null;
  target_type: PushTargetType;
  target_role?: string | null;
  target_department_id?: string | null;
  target_semester_id?: string | null;
  target_user_id?: string | null;
  target_user_ids?: string[] | null;
  sender_id?: string | null;
  created_at: string;
}

export interface PushMatchProfile {
  id: string;
  role?: string | null;
  department_id?: string | null;
  semester_id?: string | null;
}

export function isWebPushSupported(): boolean {
  return (
    typeof window !== "undefined" &&
    "Notification" in window &&
    "serviceWorker" in navigator
  );
}

function urlBase64ToUint8Array(base64String: string): Uint8Array<ArrayBuffer> {
  const padding = "=".repeat((4 - (base64String.length % 4)) % 4);
  const base64 = (base64String + padding).replace(/-/g, "+").replace(/_/g, "/");
  const rawData = window.atob(base64);
  const buffer = new ArrayBuffer(rawData.length);
  const outputArray = new Uint8Array(buffer);
  for (let i = 0; i < rawData.length; ++i) {
    outputArray[i] = rawData.charCodeAt(i);
  }
  return outputArray;
}

export async function registerPushServiceWorker(): Promise<ServiceWorkerRegistration | null> {
  if (!isWebPushSupported()) return null;
  try {
    const existing = await navigator.serviceWorker.getRegistration("/sw.js");
    if (existing) return existing;
    return await navigator.serviceWorker.register("/sw.js", { scope: "/" });
  } catch {
    return null;
  }
}

export async function subscribeToWebPush(): Promise<{
  ok: boolean;
  permission: NotificationPermission;
  webPushSubscribed: boolean;
  error?: string;
}> {
  if (!isWebPushSupported()) {
    return {
      ok: false,
      permission: "denied",
      webPushSubscribed: false,
      error: "Browser notifications are not supported on this device.",
    };
  }

  const permission = await Notification.requestPermission();
  if (permission !== "granted") {
    return {
      ok: false,
      permission,
      webPushSubscribed: false,
      error: "Notification permission was not granted.",
    };
  }

  const registration = await registerPushServiceWorker();
  const vapidPublicKey = (process.env.NEXT_PUBLIC_VAPID_PUBLIC_KEY || "").trim();

  if (!registration || !("PushManager" in window) || !vapidPublicKey) {
    // Realtime browser notifications still work cleanly when permission is granted
    return {
      ok: true,
      permission,
      webPushSubscribed: false,
    };
  }

  try {
    let subscription = await registration.pushManager.getSubscription();
    if (!subscription) {
      subscription = await registration.pushManager.subscribe({
        userVisibleOnly: true,
        applicationServerKey: urlBase64ToUint8Array(vapidPublicKey),
      });
    }

    const json = subscription.toJSON();
    const res = await fetch("/api/push/subscribe", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        endpoint: json.endpoint,
        keys: json.keys,
        device_label: navigator.userAgent.slice(0, 120),
      }),
    });

    if (!res.ok) {
      const data = (await res.json().catch(() => ({}))) as { error?: string };
      return {
        ok: false,
        permission,
        webPushSubscribed: false,
        error: data.error || "Failed to save push subscription.",
      };
    }

    return { ok: true, permission, webPushSubscribed: true };
  } catch (err) {
    return {
      ok: false,
      permission,
      webPushSubscribed: false,
      error: err instanceof Error ? err.message : "Push subscription failed.",
    };
  }
}

export async function unsubscribeFromWebPush(): Promise<boolean> {
  if (!isWebPushSupported()) return false;
  try {
    const registration = await navigator.serviceWorker.getRegistration("/sw.js");
    const subscription = await registration?.pushManager?.getSubscription();
    if (subscription) {
      const endpoint = subscription.endpoint;
      await subscription.unsubscribe();
      await fetch("/api/push/subscribe", {
        method: "DELETE",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ endpoint }),
      });
    }
    return true;
  } catch {
    return false;
  }
}

export async function sendPushNotification(
  payload: SendPushRequest
): Promise<{ ok: boolean; error?: string; recipients_resolved?: number }> {
  try {
    const res = await fetch("/api/push/send", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(payload),
    });
    const data = (await res.json().catch(() => ({}))) as {
      ok?: boolean;
      error?: string;
      recipients_resolved?: number;
    };
    if (!res.ok) {
      return { ok: false, error: data.error || "Failed to send push notification." };
    }
    return {
      ok: true,
      recipients_resolved: data.recipients_resolved,
    };
  } catch (err) {
    return {
      ok: false,
      error: err instanceof Error ? err.message : "Network error sending push.",
    };
  }
}

/**
 * Matches a realtime push_notifications row against the current user's profile
 * across all 6 audience scopes: all, user, users, role, department, semester.
 */
export function matchesPushTarget(
  row: PushNotificationRecord,
  profile: PushMatchProfile
): boolean {
  if (!profile.id) return false;
  switch (row.target_type) {
    case "all":
      return true;
    case "user":
      return row.target_user_id === profile.id;
    case "users":
      return Array.isArray(row.target_user_ids) && row.target_user_ids.includes(profile.id);
    case "role":
      return Boolean(row.target_role && profile.role === row.target_role);
    case "department":
      return (
        Boolean(row.target_department_id && profile.department_id === row.target_department_id) &&
        (!row.target_role || profile.role === row.target_role)
      );
    case "semester":
      return (
        Boolean(row.target_semester_id && profile.semester_id === row.target_semester_id) &&
        (!row.target_department_id || profile.department_id === row.target_department_id)
      );
    default:
      return false;
  }
}

/**
 * Shows a native browser notification (via Service Worker if available, else Window Notification).
 */
export async function showBrowserNotification(
  title: string,
  body: string,
  url = "/notices",
  tag?: string
): Promise<void> {
  if (!isWebPushSupported() || Notification.permission !== "granted") return;
  try {
    const reg = await navigator.serviceWorker.getRegistration("/sw.js");
    if (reg) {
      await reg.showNotification(title, {
        body,
        icon: "/favicon.ico",
        tag: tag || "unicampus-live",
        data: { url },
      });
      return;
    }
    new Notification(title, { body, icon: "/favicon.ico", tag });
  } catch {
    // Ignore browser notification errors in restricted contexts
  }
}
