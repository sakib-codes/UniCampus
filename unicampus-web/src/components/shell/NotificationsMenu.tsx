"use client";

import { useCallback, useEffect, useRef, useState, useSyncExternalStore } from "react";
import Link from "next/link";
import { AnimatePresence, motion, useReducedMotion } from "framer-motion";
import { ArrowRight, CheckCheck } from "lucide-react";
import { BellIcon, type BellIconHandle } from "@/components/icons/bell";
import { ACTIVE_TERM } from "@/lib/canonicalCampus";
import { supabaseSyncBridge } from "@/lib/supabase/syncBridge";
import { adminService } from "@/lib/services/adminService";
import { assignmentService } from "@/lib/services/assignmentService";
import { useAdminAuth } from "@/context/AdminAuthContext";
import type { PortalRole } from "@/lib/navigation";

interface NotificationsMenuProps {
  role: PortalRole;
  isSuperAdmin?: boolean;
  activeScopeLabel?: string;
  scopedDeptId?: string | null;
  scopedDeptName?: string | null;
}

interface NotificationItem {
  id: string;
  category: string;
  tone: "brand" | "warning" | "danger";
  time: string;
  title: string;
  href: string;
}

function formatRelativeTime(iso?: string): string {
  if (!iso) return "Live";
  const d = new Date(iso);
  if (Number.isNaN(d.getTime())) return "Recent";
  const diffMin = Math.max(1, Math.round((Date.now() - d.getTime()) / 60000));
  if (diffMin < 60) return `${diffMin}m ago`;
  const diffHr = Math.round(diffMin / 60);
  if (diffHr < 24) return `${diffHr}h ago`;
  return d.toLocaleDateString("en-US", { month: "short", day: "numeric" });
}

const emptySubscribe = () => () => {};

export function NotificationsMenu({
  role,
  isSuperAdmin = false,
  activeScopeLabel = "All Departments",
  scopedDeptId = null,
  scopedDeptName = null,
}: NotificationsMenuProps) {
  const { currentUser } = useAdminAuth();
  const isLive = supabaseSyncBridge.isLive();
  const isMounted = useSyncExternalStore(
    emptySubscribe,
    () => true,
    () => false
  );
  const [open, setOpen] = useState(false);
  const [liveItems, setLiveItems] = useState<NotificationItem[]>([]);
  const [demoTick, setDemoTick] = useState(0);
  const [hasUnread, setHasUnread] = useState(!isLive);
  const containerRef = useRef<HTMLDivElement>(null);
  const bellRef = useRef<BellIconHandle>(null);
  const reduceMotion = useReducedMotion();

  const buildLiveNotifications = useCallback(() => {
    if (!isLive) return;
    const next: NotificationItem[] = [];

    const matchesScopedDept = (deptId?: string | null, deptName?: string | null) => {
      if (!scopedDeptId || scopedDeptId === "all") return true;
      if (deptId) return deptId === scopedDeptId;
      const cleanName = (deptName || "").trim().toLowerCase();
      if (!cleanName || cleanName === "campus wide" || cleanName === "all departments" || cleanName === "general") {
        return true;
      }
      return Boolean(scopedDeptName && cleanName === scopedDeptName.trim().toLowerCase());
    };

    if (role === "admin") {
      const pending = adminService
        .getProfiles()
        .filter(
          (p) =>
            !p.is_approved &&
            p.account_status !== "rejected" &&
            p.account_status !== "suspended" &&
            (!scopedDeptId || scopedDeptId === "all" || p.department_id === scopedDeptId)
        ).length;
      if (pending > 0) {
        next.push({
          id: "adm-live-pending",
          category: "Registration",
          tone: "warning",
          time: "Live",
          title: `${pending} pending ${pending === 1 ? "registration" : "registrations"} awaiting review.`,
          href: "/admin/users",
        });
      }
      const notices = adminService
        .getNotices()
        .filter((n) => matchesScopedDept(n.department_id, n.department_name))
        .slice(0, 3);
      notices.forEach((n) => {
        next.push({
          id: `adm-notice-${n.id}`,
          category: n.category || "Notice",
          tone: n.pinned ? "danger" : "brand",
          time: formatRelativeTime(n.created_at),
          title: n.title,
          href: "/admin/notices",
        });
      });
    } else if (role === "teacher") {
      const ungraded = assignmentService
        .getSubmissions()
        .filter((s) => s.status !== "Graded").length;
      if (ungraded > 0) {
        next.push({
          id: "tch-live-ungraded",
          category: "Assignments",
          tone: "warning",
          time: "Live",
          title: `${ungraded} student ${ungraded === 1 ? "submission" : "submissions"} awaiting grading.`,
          href: "/teacher/assignments",
        });
      }
      const notices = adminService
        .getNotices()
        .filter(
          (n) =>
            n.target_role === "all" ||
            n.target_role === "teacher" ||
            !n.target_role
        )
        .slice(0, 4);
      notices.forEach((n) => {
        next.push({
          id: `tch-notice-${n.id}`,
          category: n.category || "Circular",
          tone: n.pinned ? "danger" : "brand",
          time: formatRelativeTime(n.created_at),
          title: n.title,
          href: "/teacher/notices",
        });
      });
    } else {
      const notices = adminService
        .getNotices()
        .filter(
          (n) =>
            n.target_role === "all" ||
            n.target_role === "student" ||
            !n.target_role
        )
        .slice(0, 4);
      notices.forEach((n) => {
        next.push({
          id: `stu-notice-${n.id}`,
          category: n.category || "Campus Notice",
          tone: n.pinned ? "danger" : n.category === "Exam" ? "warning" : "brand",
          time: formatRelativeTime(n.created_at),
          title: n.title,
          href: `/notices/${n.id}`,
        });
      });
      const upcomingAssignments = assignmentService.getAssignments().slice(0, 2);
      upcomingAssignments.forEach((a) => {
        next.push({
          id: `stu-asg-${a.id}`,
          category: "Assignment",
          tone: "warning",
          time: `Due ${a.dueDate}`,
          title: `${a.courseCode}: ${a.title}`,
          href: "/assignments",
        });
      });
    }

    setLiveItems(next);
    setHasUnread(next.length > 0);
  }, [isLive, role, scopedDeptId, scopedDeptName]);

  useEffect(() => {
    const handleSync = () => {
      if (isLive) {
        buildLiveNotifications();
      } else {
        setDemoTick((t) => t + 1);
      }
    };
    if (isLive) {
      queueMicrotask(buildLiveNotifications);
    }
    window.addEventListener("unicampus:profiles-updated", handleSync);
    window.addEventListener("unicampus:notices-updated", handleSync);
    window.addEventListener("unicampus:assignments-updated", handleSync);
    window.addEventListener("unicampus:departments-updated", handleSync);
    return () => {
      window.removeEventListener("unicampus:profiles-updated", handleSync);
      window.removeEventListener("unicampus:notices-updated", handleSync);
      window.removeEventListener("unicampus:assignments-updated", handleSync);
      window.removeEventListener("unicampus:departments-updated", handleSync);
    };
  }, [isLive, buildLiveNotifications]);

  useEffect(() => {
    function handleClickOutside(event: MouseEvent) {
      if (
        containerRef.current &&
        !containerRef.current.contains(event.target as Node)
      ) {
        setOpen(false);
      }
    }
    function handleKeyDown(event: KeyboardEvent) {
      if (event.key === "Escape") setOpen(false);
    }
    document.addEventListener("mousedown", handleClickOutside);
    document.addEventListener("keydown", handleKeyDown);
    return () => {
      document.removeEventListener("mousedown", handleClickOutside);
      document.removeEventListener("keydown", handleKeyDown);
    };
  }, []);

  const headerTitle =
    role === "admin"
      ? isSuperAdmin
        ? "Governance Alerts"
        : `${activeScopeLabel} Alerts`
      : role === "teacher"
      ? "Faculty Alerts"
      : "Notifications";

  const demoAdminItems: NotificationItem[] = (() => {
    if (isLive || role !== "admin" || !isMounted) return [];
    void demoTick;
    const deptCount = adminService.getDepartments().length;
    const pendingCount = adminService
      .getProfiles()
      .filter(
        (p) =>
          !p.is_approved &&
          p.account_status !== "rejected" &&
          p.account_status !== "suspended" &&
          (!scopedDeptId || scopedDeptId === "all" || p.department_id === scopedDeptId)
      ).length;

    const list: NotificationItem[] = [];
    if (pendingCount > 0) {
      list.push({
        id: "adm-1",
        category: "Registration",
        tone: "danger",
        time: "Live",
        title: `${pendingCount} pending ${pendingCount === 1 ? "registration" : "registrations"} awaiting approval.`,
        href: "/admin/users",
      });
    }
    list.push({
      id: "adm-2",
      category: "Timetable",
      tone: "brand",
      time: "Active",
      title:
        deptCount > 0
          ? `${ACTIVE_TERM} timetable and room allocations active across ${deptCount} ${deptCount === 1 ? "department" : "departments"}.`
          : "No academic departments configured yet. Create or seed departments to begin.",
      href: deptCount > 0 ? "/admin/routine" : "/admin/departments",
    });
    return list;
  })();

  const baseItems: NotificationItem[] = isLive
    ? liveItems
    : role === "admin"
    ? demoAdminItems
    : [];

  const needsBloodGroupProof = Boolean(
    currentUser?.verification_documents?.blood_group_proof_requested &&
      !currentUser?.verification_documents?.blood_group_proof_doc
  );

  const items: NotificationItem[] = needsBloodGroupProof
    ? [
        {
          id: "blood-group-proof-request",
          category: "Verification",
          tone: "warning",
          time: formatRelativeTime(
            currentUser?.verification_documents?.blood_group_proof_requested_at
          ),
          title: `Action Required: Upload Blood Group (${currentUser?.blood_group || "Medical"}) Proof`,
          href: "/profile?upload=blood-group",
        },
        ...baseItems,
      ]
    : baseItems;

  const unreadLabel = `${items.length} New`;

  const footerLink =
    role === "admin"
      ? { href: "/admin/analytics", label: "View analytics" }
      : role === "teacher"
      ? { href: "/teacher/notices", label: "View faculty notices" }
      : { href: "/notices", label: "View all notices" };

  return (
    <div className="relative" ref={containerRef}>
      <button
        type="button"
        onClick={() => setOpen((prev) => !prev)}
        onMouseEnter={() => bellRef.current?.startAnimation()}
        onMouseLeave={() => bellRef.current?.stopAnimation()}
        aria-label="Notifications"
        aria-expanded={open}
        aria-haspopup="dialog"
        className="relative w-11 h-11 min-w-[44px] min-h-[44px] sm:w-9 sm:h-9 sm:min-w-0 sm:min-h-0 rounded-lg bg-transparent border border-transparent text-fg-muted hover:text-fg hover:bg-surface-2 flex items-center justify-center transition-colors cursor-pointer"
      >
        <BellIcon ref={bellRef} size={18} aria-hidden="true" />
        {hasUnread && items.length > 0 && (
          <span
            aria-hidden="true"
            className="absolute top-2.5 right-2.5 sm:top-1 sm:right-1 w-2 h-2 rounded-full bg-brand ring-2 ring-surface"
          />
        )}
      </button>

      <AnimatePresence>
        {open && (
          <motion.div
            role="dialog"
            aria-label={headerTitle}
            initial={reduceMotion ? { opacity: 1 } : { opacity: 0, y: -10, scale: 0.92 }}
            animate={{ opacity: 1, y: 0, scale: 1 }}
            exit={
              reduceMotion
                ? { opacity: 0 }
                : { opacity: 0, y: -6, scale: 0.95, transition: { duration: 0.14, ease: "easeIn" } }
            }
            transition={{
              type: "spring",
              stiffness: 420,
              damping: 26,
              mass: 0.8,
            }}
            className="fixed inset-x-4 top-[4.5rem] sm:inset-x-auto sm:absolute sm:right-0 sm:top-full sm:mt-2 w-auto sm:w-96 sm:max-w-[384px] origin-top sm:origin-top-right rounded-2xl border border-line bg-surface shadow-lg p-4 text-fg z-50"
          >
            <div className="flex items-center justify-between pb-3 border-b border-line">
              <div className="flex items-center gap-2 min-w-0">
                <h3 className="text-sm font-semibold text-fg truncate">
                  {headerTitle}
                </h3>
                {hasUnread && items.length > 0 && (
                  <span className="px-2 py-0.5 rounded-full bg-brand-soft text-brand text-[12px] font-medium shrink-0">
                    {unreadLabel}
                  </span>
                )}
              </div>
              {hasUnread && items.length > 0 && (
                <button
                  type="button"
                  onClick={() => setHasUnread(false)}
                  className="text-xs font-medium text-brand hover:underline inline-flex items-center gap-1 cursor-pointer shrink-0"
                >
                  <CheckCheck className="w-3.5 h-3.5" />
                  <span>Mark read</span>
                </button>
              )}
            </div>

            <div className="py-2 divide-y divide-line max-h-80 overflow-y-auto">
              {items.length === 0 ? (
                <p className="py-6 text-center text-xs text-fg-muted">
                  You&apos;re all caught up. No new alerts right now.
                </p>
              ) : (
                items.map((item) => {
                  const catClass =
                    item.tone === "danger"
                      ? "text-danger"
                      : item.tone === "warning"
                      ? "text-warning"
                      : "text-brand";
                  return (
                    <Link
                      key={item.id}
                      href={item.href}
                      onClick={() => setOpen(false)}
                      className="block py-3 px-2 rounded-xl hover:bg-surface-2 transition-colors"
                    >
                      <div className="flex items-center justify-between text-xs text-fg-muted mb-1">
                        <span className={`font-medium ${catClass}`}>{item.category}</span>
                        <span>{item.time}</span>
                      </div>
                      <p className="text-sm font-medium text-fg leading-snug line-clamp-2">
                        {item.title}
                      </p>
                    </Link>
                  );
                })
              )}
            </div>

            <div className="pt-2.5 border-t border-line text-center">
              <Link
                href={footerLink.href}
                onClick={() => setOpen(false)}
                className="inline-flex items-center gap-1.5 text-sm font-medium text-brand hover:underline"
              >
                <span>{footerLink.label}</span>
                <ArrowRight className="w-3.5 h-3.5" />
              </Link>
            </div>
          </motion.div>
        )}
      </AnimatePresence>
    </div>
  );
}
