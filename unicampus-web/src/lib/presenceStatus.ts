"use client";

import { useEffect, useState } from "react";
import { supabaseSyncBridge } from "@/lib/supabase/syncBridge";

export type PresenceStatus =
  | "Active"
  | "In Office"
  | "In Classroom"
  | "Away"
  | "Do Not Disturb"
  | "Offline";

export interface PresenceStatusOption {
  value: PresenceStatus;
  label: string;
  description: string;
  tone: "success" | "brand" | "info" | "warning" | "danger" | "neutral";
}

export const PRESENCE_STATUS_OPTIONS: readonly PresenceStatusOption[] = [
  {
    value: "Active",
    label: "Active",
    description: "Available for messages and calls",
    tone: "success",
  },
  {
    value: "In Office",
    label: "In Office",
    description: "Working on campus and reachable",
    tone: "brand",
  },
  {
    value: "In Classroom",
    label: "In Classroom",
    description: "Currently in a lecture or lab session",
    tone: "info",
  },
  {
    value: "Away",
    label: "Away",
    description: "Temporarily stepped away from desk",
    tone: "warning",
  },
  {
    value: "Do Not Disturb",
    label: "Do Not Disturb",
    description: "Silences notifications and incoming calls",
    tone: "danger",
  },
  {
    value: "Offline",
    label: "Offline",
    description: "Appear offline to campus members",
    tone: "neutral",
  },
] as const;

export const PRESENCE_UPDATED_EVENT = "unicampus:presence-updated";
const PRESENCE_STORAGE_KEY = "unicampus_presence_status_v1";

export function getPresenceOptionsForRole(
  role?: string | null
): PresenceStatusOption[] {
  const normalizedRole = (role ?? "").trim().toLowerCase();
  if (normalizedRole === "student") {
    return PRESENCE_STATUS_OPTIONS.filter((opt) => opt.value !== "In Office");
  }
  if (normalizedRole === "admin") {
    return PRESENCE_STATUS_OPTIONS.filter(
      (opt) => opt.value !== "In Classroom"
    );
  }
  return [...PRESENCE_STATUS_OPTIONS];
}

export function normalizePresenceStatus(
  raw?: string | null,
  role?: string | null
): PresenceStatus {
  const normalized = (raw ?? "").trim().toLowerCase();
  const normalizedRole = (role ?? "").trim().toLowerCase();

  let status: PresenceStatus = "Active";
  if (
    !normalized ||
    normalized === "active" ||
    normalized === "online" ||
    normalized === "available"
  ) {
    status = "Active";
  } else if (
    normalized === "in office" ||
    normalized === "in_office" ||
    normalized === "office"
  ) {
    status = "In Office";
  } else if (
    normalized === "in classroom" ||
    normalized === "in_classroom" ||
    normalized === "in class" ||
    normalized === "classroom"
  ) {
    status = "In Classroom";
  } else if (
    normalized === "away" ||
    normalized === "advising" ||
    normalized === "busy"
  ) {
    status = "Away";
  } else if (
    normalized === "do not disturb" ||
    normalized === "do_not_disturb" ||
    normalized === "dnd"
  ) {
    status = "Do Not Disturb";
  } else if (normalized === "offline" || normalized === "invisible") {
    status = "Offline";
  }

  // Legacy DB column defaults to 'In Office'; keep student & admin statuses logical.
  if (normalizedRole === "student" && status === "In Office") {
    return "Active";
  }
  if (normalizedRole === "admin" && status === "In Classroom") {
    return "In Office";
  }
  return status;
}

export const PRESENCE_STATUS_CHANGED_EVENT = "unicampus:presence-status-changed";

export function resolveEffectivePresenceStatus(
  raw?: string | null,
  role?: string | null,
  isRealtimeOnline = false
): PresenceStatus {
  if (!isRealtimeOnline) return "Offline";
  return normalizePresenceStatus(raw, role);
}

export function isPresenceActiveOnline(
  raw?: string | null,
  role?: string | null,
  isRealtimeOnline = false
): boolean {
  return isRealtimeOnline && normalizePresenceStatus(raw, role) !== "Offline";
}

export function isDoNotDisturbStatus(raw?: string | null): boolean {
  return normalizePresenceStatus(raw) === "Do Not Disturb";
}

export function getPresenceOption(
  status: PresenceStatus
): PresenceStatusOption {
  return (
    PRESENCE_STATUS_OPTIONS.find((opt) => opt.value === status) ??
    PRESENCE_STATUS_OPTIONS[0]
  );
}

export function readCachedPresenceStatus(role?: string | null): PresenceStatus {
  if (typeof window === "undefined") return "Active";
  try {
    const raw = window.localStorage.getItem(PRESENCE_STORAGE_KEY);
    return raw ? normalizePresenceStatus(raw, role) : "Active";
  } catch {
    return "Active";
  }
}

export function writeCachedPresenceStatus(status: PresenceStatus): void {
  if (typeof window === "undefined") return;
  try {
    window.localStorage.setItem(PRESENCE_STORAGE_KEY, status);
  } catch {
    // ignore storage errors
  }
}

export async function persistPresenceStatus(
  status: PresenceStatus,
  userId?: string | null,
  isDemoMode = false
): Promise<boolean> {
  writeCachedPresenceStatus(status);
  if (typeof window !== "undefined") {
    window.dispatchEvent(
      new CustomEvent<PresenceStatus>(PRESENCE_UPDATED_EVENT, { detail: status })
    );
    window.dispatchEvent(
      new CustomEvent<{ userId?: string | null; status: PresenceStatus }>(
        PRESENCE_STATUS_CHANGED_EVENT,
        { detail: { userId, status } }
      )
    );
  }
  if (isDemoMode || !userId || !supabaseSyncBridge.isLive()) {
    return true;
  }
  return supabaseSyncBridge.updateExtendedProfile(userId, {
    availability_status: status,
  });
}

export function usePresenceStatus(
  profileStatus?: string | null,
  role?: string | null
): PresenceStatus {
  const [status, setStatus] = useState<PresenceStatus>(() => {
    if (profileStatus) return normalizePresenceStatus(profileStatus, role);
    return readCachedPresenceStatus(role);
  });

  useEffect(() => {
    if (profileStatus) {
      const normalized = normalizePresenceStatus(profileStatus, role);
      writeCachedPresenceStatus(normalized);
      queueMicrotask(() => setStatus(normalized));
    }
  }, [profileStatus, role]);

  useEffect(() => {
    const handlePresence = (event: Event) => {
      const custom = event as CustomEvent<PresenceStatus>;
      if (custom.detail) {
        setStatus(normalizePresenceStatus(custom.detail, role));
      } else {
        setStatus(readCachedPresenceStatus(role));
      }
    };
    const handleStorage = (event: StorageEvent) => {
      if (event.key === PRESENCE_STORAGE_KEY) {
        setStatus(readCachedPresenceStatus(role));
      }
    };
    window.addEventListener(PRESENCE_UPDATED_EVENT, handlePresence);
    window.addEventListener("storage", handleStorage);
    return () => {
      window.removeEventListener(PRESENCE_UPDATED_EVENT, handlePresence);
      window.removeEventListener("storage", handleStorage);
    };
  }, [role]);

  return status;
}
