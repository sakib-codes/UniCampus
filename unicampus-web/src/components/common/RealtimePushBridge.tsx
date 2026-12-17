"use client";

import { useEffect, useRef } from "react";
import { getSupabaseClient, isSupabaseConfigured } from "@/lib/supabase/client";
import {
  matchesPushTarget,
  registerPushServiceWorker,
  showBrowserNotification,
  type PushMatchProfile,
  type PushNotificationRecord,
} from "@/lib/pushNotifications";
import { notifySystem } from "@/lib/systemNotifications";

/**
 * Global Web Push & Supabase Realtime listener.
 * Automatically registers /sw.js and listens for targeted, group, and broadcast
 * rows inserted into `public.push_notifications`, delivering both an in-app
 * Calm Campus toast and a native Browser Notification when granted.
 */
export function RealtimePushBridge() {
  const seenIdsRef = useRef<Set<string>>(new Set());

  useEffect(() => {
    registerPushServiceWorker().catch(() => {});

    if (!isSupabaseConfigured()) return;
    const supabase = getSupabaseClient();
    if (!supabase) return;

    let channel: ReturnType<typeof supabase.channel> | null = null;
    let active = true;

    async function init() {
      if (!supabase) return;
      const {
        data: { user },
      } = await supabase.auth.getUser();
      if (!active || !user) return;

      const { data: profileRow } = await supabase
        .from("profiles")
        .select("id, role, department_id, semester_id")
        .eq("id", user.id)
        .maybeSingle();

      if (!active) return;

      const matchProfile: PushMatchProfile = {
        id: user.id,
        role: (profileRow?.role as string | null) ?? null,
        department_id: (profileRow?.department_id as string | null) ?? null,
        semester_id: (profileRow?.semester_id as string | null) ?? null,
      };

      channel = supabase
        .channel(`push-notifications-${user.id}`)
        .on(
          "postgres_changes",
          {
            event: "INSERT",
            schema: "public",
            table: "push_notifications",
          },
          (payload) => {
            const row = payload.new as PushNotificationRecord | undefined;
            if (!row?.id || seenIdsRef.current.has(row.id)) return;
            if (!matchesPushTarget(row, matchProfile)) return;

            seenIdsRef.current.add(row.id);
            if (seenIdsRef.current.size > 100) {
              const first = seenIdsRef.current.values().next().value;
              if (first) seenIdsRef.current.delete(first);
            }

            notifySystem({
              title: row.title,
              message: row.body,
              tone:
                row.category === "finance" || row.category === "call"
                  ? "warning"
                  : row.category === "attendance"
                    ? "success"
                    : "neutral",
              actionLabel: row.action_url ? "Open" : undefined,
              actionHref: row.action_url || undefined,
              durationMs: 6500,
            });

            showBrowserNotification(
              row.title,
              row.body,
              row.action_url || "/notices",
              `unicampus-${row.id}`
            ).catch(() => {});
          }
        )
        .subscribe();
    }

    init().catch(() => {});

    return () => {
      active = false;
      if (channel) {
        supabase.removeChannel(channel);
      }
    };
  }, []);

  return null;
}
