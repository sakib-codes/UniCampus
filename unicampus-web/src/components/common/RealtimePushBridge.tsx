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
import { adminService } from "@/lib/services/adminService";
import {
  messagesService,
  parseMessageTargetUrl,
  shouldSuppressMessageNotification,
} from "@/lib/services/messagesService";
import { notifySystem } from "@/lib/systemNotifications";

function parseStartTimeMinutes(raw: string | null | undefined): number | null {
  if (!raw) return null;
  const m = raw.trim().toUpperCase().match(/^(\d{1,2}):(\d{2})(?:\s*(AM|PM))?$/);
  if (!m) return null;
  let hours = Number(m[1]);
  const minutes = Number(m[2]);
  const mer = m[3];
  if (!Number.isFinite(hours) || !Number.isFinite(minutes) || minutes < 0 || minutes > 59) {
    return null;
  }
  if (mer === "PM" && hours < 12) hours += 12;
  else if (mer === "AM" && hours === 12) hours = 0;
  else if (!mer && hours >= 1 && hours <= 6) hours += 12;
  if (hours < 0 || hours > 23) return null;
  return hours * 60 + minutes;
}

function getTodayDateKey(): string {
  const now = new Date();
  const y = now.getFullYear();
  const m = String(now.getMonth() + 1).padStart(2, "0");
  const d = String(now.getDate()).padStart(2, "0");
  return `${y}-${m}-${d}`;
}

/**
 * Global Web Push & Supabase Realtime listener.
 * Automatically registers /sw.js, deduplicates foreground/SW notifications,
 * and fires 10-minute pre-class reminder notifications for students/faculty.
 */
export function RealtimePushBridge() {
  const seenIdsRef = useRef<Set<string>>(new Set());

  useEffect(() => {
    registerPushServiceWorker().catch(() => {});

    if (!isSupabaseConfigured()) return;
    const supabase = getSupabaseClient();
    if (!supabase) return;

    let channel: ReturnType<typeof supabase.channel> | null = null;
    let reminderTimer: ReturnType<typeof setInterval> | null = null;
    let active = true;

    const teardown = () => {
      if (reminderTimer) {
        clearInterval(reminderTimer);
        reminderTimer = null;
      }
      if (channel) {
        try {
          void supabase.removeChannel(channel);
        } catch {
          // ignore
        }
        channel = null;
      }
      seenIdsRef.current.clear();
    };

    async function hasActiveWebPushSubscription(): Promise<boolean> {
      if (typeof window === "undefined" || !("serviceWorker" in navigator)) {
        return false;
      }
      try {
        const reg = await navigator.serviceWorker.getRegistration("/sw.js");
        if (!reg?.pushManager) return false;
        const sub = await reg.pushManager.getSubscription();
        return Boolean(sub);
      } catch {
        return false;
      }
    }

    async function init() {
      if (!supabase) return;
      teardown();
      const {
        data: { user },
      } = await supabase.auth.getUser();
      if (!active || !user) return;

      const { data: profileRow } = await supabase
        .from("profiles")
        .select(
          "id, full_name, role, department_id, semester_id, section_name, departments:department_id(name, code), semesters:semester_id(name)"
        )
        .eq("id", user.id)
        .maybeSingle();

      if (!active) return;

      const matchProfile: PushMatchProfile = {
        id: user.id,
        role: (profileRow?.role as string | null) ?? null,
        department_id: (profileRow?.department_id as string | null) ?? null,
        semester_id: (profileRow?.semester_id as string | null) ?? null,
      };

      const deptRel = profileRow?.departments as
        | { name?: string | null; code?: string | null }
        | null
        | undefined;
      const semRel = profileRow?.semesters as { name?: string | null } | null | undefined;
      const userRole = (matchProfile.role || "").toLowerCase();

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
            const row = payload.new as (PushNotificationRecord & {
              sender_id?: string | null;
            }) | undefined;
            if (!row?.id || seenIdsRef.current.has(row.id)) return;
            if (!matchesPushTarget(row, matchProfile)) return;

            // Skip self-sent broadcast echoes back to the publisher
            if (
              row.sender_id &&
              row.sender_id === user.id &&
              !(row.target_type === "user" && row.target_user_id === user.id)
            ) {
              seenIdsRef.current.add(row.id);
              return;
            }

            seenIdsRef.current.add(row.id);
            if (seenIdsRef.current.size > 100) {
              const first = seenIdsRef.current.values().next().value;
              if (first) seenIdsRef.current.delete(first);
            }

            if (row.category === "message" && typeof window !== "undefined") {
              const parsed = parseMessageTargetUrl(row.action_url);
              const targetPeerId =
                parsed.peerId || (row.sender_id ? String(row.sender_id) : null);
              if (
                shouldSuppressMessageNotification({
                  pathname: window.location.pathname,
                  visibilityState: document.visibilityState,
                  activeChatPeerId: messagesService.getActiveChatPeerId(),
                  targetPeerId,
                })
              ) {
                return;
              }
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

            // Avoid duplicate OS notification when page is hidden and SW Web Push handles background delivery
            void (async () => {
              const hidden =
                typeof document !== "undefined" &&
                document.visibilityState === "hidden";
              if (hidden && (await hasActiveWebPushSubscription())) {
                return;
              }
              await showBrowserNotification(
                row.title,
                row.body,
                row.action_url || "/notices",
                `unicampus-${row.id}`
              );
            })().catch(() => {});
          }
        )
        .subscribe();

      // 10-minute pre-class reminder loop for authenticated students and faculty
      if (userRole === "student" || userRole === "teacher") {
        const checkUpcomingClasses = () => {
          if (!active || typeof window === "undefined") return;
          const routines = adminService.getRoutines();
          if (!routines.length) return;
          const now = new Date();
          const todayIdx = now.getDay();
          const nowMinutes = now.getHours() * 60 + now.getMinutes();
          const dateKey = getTodayDateKey();
          const myDeptName = (deptRel?.name || "").trim().toLowerCase();
          const myDeptCode = (deptRel?.code || "").trim().toLowerCase();
          const mySemName = (semRel?.name || "").trim().toLowerCase();
          const myName = ((profileRow?.full_name as string | null) || "")
            .trim()
            .toLowerCase();

          for (const r of routines) {
            if (r.day_of_week !== todayIdx) continue;
            const startMin = parseStartTimeMinutes(r.start_time);
            if (startMin === null) continue;
            const delta = startMin - nowMinutes;
            if (delta < 9 || delta > 10) continue;

            if (userRole === "teacher") {
              const matchesTeacher =
                (r.teacher_id && r.teacher_id === user.id) ||
                (myName &&
                  (r.teacher_name || "").trim().toLowerCase() === myName);
              if (!matchesTeacher) continue;
            } else {
              const rDept = (r.department_name || "").trim().toLowerCase();
              const deptOk =
                !rDept ||
                !myDeptName ||
                rDept === myDeptName ||
                (myDeptCode && rDept === myDeptCode) ||
                (myDeptCode && rDept.includes(myDeptCode));
              const rSem = (r.semester_name || "").trim().toLowerCase();
              const semOk =
                !rSem ||
                !mySemName ||
                rSem === mySemName ||
                rSem.split(" ")[0] === mySemName.split(" ")[0];
              if (!deptOk || !semOk) continue;
            }

            const dedupKey = `unicampus:class-reminder-sent:${dateKey}:${r.id}`;
            try {
              if (localStorage.getItem(dedupKey)) continue;
              localStorage.setItem(dedupKey, "1");
            } catch {
              continue;
            }

            const title = `Class in 10 min · ${r.subject_code}`;
            const body = `${r.subject_title} starts at ${r.start_time} in ${r.room}${
              r.section ? ` (${r.section})` : ""
            }`;
            const targetHref =
              userRole === "teacher" ? "/teacher/routine" : "/routine";

            notifySystem({
              title,
              message: body,
              tone: "neutral",
              actionLabel: "View Routine",
              actionHref: targetHref,
              durationMs: 8000,
            });
            showBrowserNotification(
              title,
              body,
              targetHref,
              `unicampus-class-reminder-${r.id}-${dateKey}`
            ).catch(() => {});
          }
        };

        checkUpcomingClasses();
        reminderTimer = setInterval(checkUpcomingClasses, 60_000);
      }
    }

    init().catch(() => {});

    const { data: authListener } = supabase.auth.onAuthStateChange((event) => {
      if (!active) return;
      if (event === "SIGNED_OUT") {
        teardown();
      } else if (event === "SIGNED_IN" || event === "USER_UPDATED") {
        void init().catch(() => {});
      }
    });

    return () => {
      active = false;
      authListener.subscription.unsubscribe();
      teardown();
    };
  }, []);

  return null;
}
