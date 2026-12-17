"use client";

import React, { useEffect, useRef, useState } from "react";
import { useRouter } from "next/navigation";
import { useAdminAuth } from "@/context/AdminAuthContext";
import { getSupabaseClient } from "@/lib/supabase/client";
import { Toast } from "@/components/ui/Toast";
import type { Profile } from "@/types/admin";

interface RealtimeNoticeRow {
  id: string;
  title?: string;
  category?: string;
  target_role?: string | null;
  department_id?: string | null;
  department_name?: string | null;
  author_id?: string | null;
  author_name?: string | null;
}

const CAMPUS_WIDE_DEPT_LABELS = new Set([
  "",
  "all",
  "all departments",
  "all depts",
  "campus-wide",
  "university-wide",
  "central",
  "central administration",
  "general",
]);

function isNoticeTargetedToUser(
  notice: RealtimeNoticeRow,
  user: Profile
): boolean {
  // Never toast the author who just published it
  if (notice.author_id && notice.author_id === user.id) return false;

  // 1. Role targeting check
  const targetRole = (notice.target_role || "all").trim().toLowerCase();
  if (targetRole !== "all" && targetRole !== "") {
    if (targetRole === "student" && user.role !== "student") return false;
    if (targetRole === "teacher" && user.role !== "teacher") return false;
    if (targetRole === "admin" && user.role !== "admin") return false;
  }

  // 2. Department targeting check (Super Admin campus-wide vs Department Admin scoped)
  const deptId = (notice.department_id || "").trim();
  const deptName = (notice.department_name || "").trim().toLowerCase();
  const isCampusWide = !deptId && CAMPUS_WIDE_DEPT_LABELS.has(deptName);
  if (isCampusWide) return true;

  if (deptId && user.department_id) {
    return deptId === user.department_id;
  }
  if (deptName && user.department_name) {
    return deptName === user.department_name.trim().toLowerCase();
  }
  return false;
}

/**
 * Listens globally to `INSERT` events on `public.notices` and immediately shows
 * a live Toast to the targeted audience (all campus users or specific role/department).
 */
export function GlobalNoticeToastListener() {
  const router = useRouter();
  const { currentUser, isDemoMode } = useAdminAuth();
  const seenIdsRef = useRef<Set<string>>(new Set());
  const [noticeToast, setNoticeToast] = useState<{
    open: boolean;
    title: string;
    message: string;
    category?: string;
  }>({
    open: false,
    title: "",
    message: "",
  });

  useEffect(() => {
    if (isDemoMode || !currentUser?.id) return;
    const client = getSupabaseClient();
    if (!client) return;

    const channel = client
      .channel(`unicampus-live-notices-${currentUser.id}`)
      .on(
        "postgres_changes",
        { event: "INSERT", schema: "public", table: "notices" },
        (payload) => {
          const row = payload.new as RealtimeNoticeRow | undefined;
          if (!row?.id || seenIdsRef.current.has(row.id)) return;
          seenIdsRef.current.add(row.id);

          if (!isNoticeTargetedToUser(row, currentUser)) return;

          const author = row.author_name ? ` • ${row.author_name}` : "";
          setNoticeToast({
            open: true,
            title: `New Notice${author}`,
            message: row.title || "A new campus notice has been published.",
            category: row.category,
          });
        }
      )
      .subscribe();

    return () => {
      void client.removeChannel(channel);
    };
  }, [currentUser, isDemoMode]);

  const targetHref =
    currentUser?.role === "teacher"
      ? "/teacher/notices"
      : currentUser?.role === "admin"
      ? "/admin/notices"
      : "/notices";

  return (
    <Toast
      open={noticeToast.open}
      tone={noticeToast.category === "Urgent" ? "warning" : "neutral"}
      title={noticeToast.title}
      message={noticeToast.message}
      durationMs={6000}
      action={
        <button
          type="button"
          onClick={() => {
            setNoticeToast((prev) => ({ ...prev, open: false }));
            router.push(targetHref);
          }}
          className="text-xs font-semibold text-brand hover:underline cursor-pointer"
        >
          View
        </button>
      }
      onClose={() => setNoticeToast((prev) => ({ ...prev, open: false }))}
    />
  );
}
