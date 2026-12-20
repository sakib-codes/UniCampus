"use client";

import { useEffect, useMemo, useRef, useState, useSyncExternalStore } from "react";
import { usePathname } from "next/navigation";
import { useAdminAuth } from "@/context/AdminAuthContext";
import { adminService } from "@/lib/services/adminService";
import {
  messagesService,
  MESSAGES_UPDATED_EVENT,
} from "@/lib/services/messagesService";
import { getLiveSessionsLocal } from "@/lib/attendanceService";
import { supabaseSyncBridge } from "@/lib/supabase/syncBridge";
import {
  getPortalTitle,
  type LiveNavBadgeCounts,
  type PortalRole,
} from "@/lib/navigation";
import {
  ADMIN_SETTINGS_UPDATED_EVENT,
  syncAdminDensityFromStorage,
} from "@/lib/adminSettings";
import { PageTransition } from "@/components/common/PageTransition";
import { SideNav } from "@/components/shell/SideNav";
import { TopBar } from "@/components/shell/TopBar";
import { BottomTabs } from "@/components/shell/BottomTabs";
import { MoreSheet } from "@/components/shell/MoreSheet";
import { LanguageProvider } from "@/context/LanguageContext";

const emptySubscribe = () => () => {};

const WIDE_WORKSPACE_ROUTES = new Set([
  "/teacher/attendance",
  "/teacher/grades",
  "/teacher/advising",
  "/teacher/assignments",
  "/teacher/dashboard",
  "/teacher/payroll",
  "/routine",
  "/dashboard/progress",
  "/payments",
  "/advising",
  "/assignments",
  "/admin/dashboard",
  "/admin/settings",
  "/admin/finance",
  "/admin/routine",
  "/admin/users",
  "/admin/analytics",
  "/admin/analytics/attendance",
  "/admin/departments",
  "/admin/notices",
]);

function subscribeXlBreakpoint(callback: () => void) {
  const mq = window.matchMedia("(min-width: 1280px)");
  mq.addEventListener("change", callback);
  return () => mq.removeEventListener("change", callback);
}

function getXlSnapshot() {
  return window.matchMedia("(min-width: 1280px)").matches;
}

interface PortalShellProps {
  role: PortalRole;
  children: React.ReactNode;
  onOpenShortcuts: () => void;
  onOpenCommand: () => void;
  isMoreOpen: boolean;
  onOpenMore: () => void;
  onCloseMore: () => void;
  isMessages?: boolean;
  isFullBleed?: boolean;
}

export function PortalShell({
  role,
  children,
  onOpenShortcuts,
  onOpenCommand,
  isMoreOpen,
  onOpenMore,
  onCloseMore,
  isMessages = false,
  isFullBleed = false,
}: PortalShellProps) {
  const pathname = usePathname();
  const { currentUser, isDeptAdmin, effectiveDeptId, isDemoMode } = useAdminAuth();

  const mounted = useSyncExternalStore(
    emptySubscribe,
    () => true,
    () => false
  );
  const isXl = useSyncExternalStore(
    subscribeXlBreakpoint,
    getXlSnapshot,
    () => true
  );

  const [collapsedOverride, setCollapsedOverride] = useState<boolean | null>(null);
  const [storageVersion, setStorageVersion] = useState(0);
  const [liveRemoteAttendance, setLiveRemoteAttendance] = useState(false);
  const hydratedUserRef = useRef<string | null>(null);
  const scrollContainerRef = useRef<HTMLDivElement | null>(null);

  const collapsed = collapsedOverride ?? !isXl;

  // Unified `[` sidebar collapse shortcut
  useEffect(() => {
    function handleKeyDown(e: KeyboardEvent) {
      if (e.key !== "[" || e.ctrlKey || e.metaKey || e.altKey) return;
      const target = e.target as HTMLElement | null;
      const isEditable =
        target instanceof HTMLInputElement ||
        target instanceof HTMLTextAreaElement ||
        target instanceof HTMLSelectElement ||
        Boolean(target?.isContentEditable);
      if (isEditable) return;

      e.preventDefault();
      setCollapsedOverride((prev) => !(prev ?? !getXlSnapshot()));
    }

    window.addEventListener("keydown", handleKeyDown);
    return () => window.removeEventListener("keydown", handleKeyDown);
  }, []);

  // Refresh pending count, badge counts, and density on cross-tab storage, window focus, visibility change, or updates
  useEffect(() => {
    function refreshStorage() {
      setStorageVersion((v) => v + 1);
      syncAdminDensityFromStorage();
    }
    function handleVisibilityChange() {
      if (document.visibilityState === "visible") {
        refreshStorage();
      }
    }
    window.addEventListener("storage", refreshStorage);
    window.addEventListener("focus", refreshStorage);
    window.addEventListener("unicampus:profiles-updated", refreshStorage);
    window.addEventListener("unicampus:notices-updated", refreshStorage);
    window.addEventListener(MESSAGES_UPDATED_EVENT, refreshStorage);
    window.addEventListener("unicampus:attendance", refreshStorage);
    window.addEventListener(ADMIN_SETTINGS_UPDATED_EVENT, syncAdminDensityFromStorage);
    document.addEventListener("visibilitychange", handleVisibilityChange);
    return () => {
      window.removeEventListener("storage", refreshStorage);
      window.removeEventListener("focus", refreshStorage);
      window.removeEventListener("unicampus:profiles-updated", refreshStorage);
      window.removeEventListener("unicampus:notices-updated", refreshStorage);
      window.removeEventListener(MESSAGES_UPDATED_EVENT, refreshStorage);
      window.removeEventListener("unicampus:attendance", refreshStorage);
      window.removeEventListener(ADMIN_SETTINGS_UPDATED_EVENT, syncAdminDensityFromStorage);
      document.removeEventListener("visibilitychange", handleVisibilityChange);
    };
  }, []);

  // Hydrate messages & remote attendance once per live session without spamming Supabase
  useEffect(() => {
    if (!mounted || isDemoMode || !supabaseSyncBridge.isLive() || !currentUser?.id) {
      return;
    }
    let cancelled = false;
    const key = `${currentUser.id}:${role}`;
    if (hydratedUserRef.current !== key) {
      hydratedUserRef.current = key;
      void messagesService
        .hydrateFromSupabase(currentUser)
        .then(() => {
          if (!cancelled) setStorageVersion((v) => v + 1);
        })
        .catch(() => {});
    }

    if (role === "teacher") {
      void supabaseSyncBridge
        .fetchLiveAttendanceSessions()
        .then((sessions) => {
          if (cancelled) return;
          const activeForTeacher = sessions.some(
            (entry) =>
              entry.session?.isLive &&
              (!entry.session.instructorId ||
                entry.session.instructorId === currentUser.id)
          );
          setLiveRemoteAttendance(activeForTeacher);
        })
        .catch(() => {});
    }

    return () => {
      cancelled = true;
    };
  }, [mounted, isDemoMode, currentUser, role]);

  // Compute pending approvals count for Admin scoped by effectiveDeptId (excluding rejected/suspended)
  const pendingCount = useMemo(() => {
    if (!mounted || role !== "admin") return 0;
    void storageVersion;
    try {
      const profiles = adminService.getProfiles();
      const scopedDept =
        effectiveDeptId && effectiveDeptId !== "all"
          ? effectiveDeptId
          : isDeptAdmin
          ? currentUser?.department_id
          : null;
      if (isDeptAdmin && !scopedDept) return 0;
      const relevant = scopedDept
        ? profiles.filter((p) => p.department_id === scopedDept)
        : profiles;
      return relevant.filter(
        (p) =>
          (!isDeptAdmin || p.role !== "admin") &&
          !p.is_approved &&
          p.account_status !== "rejected" &&
          p.account_status !== "suspended"
      ).length;
    } catch {
      return 0;
    }
  }, [mounted, role, storageVersion, currentUser, isDeptAdmin, effectiveDeptId]);

  const visibleNoticesForRole = useMemo(() => {
    if (!mounted) return [];
    void storageVersion;
    try {
      return adminService.getNotices().filter((n) => {
        if (n.status === "Draft" || n.status === "Archived") return false;
        const roleMatch =
          !n.target_role || n.target_role === "all" || n.target_role === role;
        if (!roleMatch) return false;
        if (
          n.department_id &&
          currentUser?.department_id &&
          n.department_id !== currentUser.department_id
        ) {
          return false;
        }
        return true;
      });
    } catch {
      return [];
    }
  }, [mounted, storageVersion, role, currentUser?.department_id]);

  // Mark visible notices as seen when user navigates to a notices page
  useEffect(() => {
    if (!mounted || typeof window === "undefined") return;
    if (
      pathname &&
      (pathname === "/notices" ||
        pathname.startsWith("/notices/") ||
        pathname === "/teacher/notices" ||
        pathname.startsWith("/teacher/notices/") ||
        pathname === "/admin/notices" ||
        pathname.startsWith("/admin/notices/"))
    ) {
      const seenKey = `unicampus:seen-notices:${currentUser?.id || role}`;
      try {
        const raw = localStorage.getItem(seenKey);
        const existing: string[] = raw ? JSON.parse(raw) : [];
        const seenSet = new Set(Array.isArray(existing) ? existing : []);
        let added = false;
        for (const n of visibleNoticesForRole) {
          if (n.id && !seenSet.has(n.id)) {
            seenSet.add(n.id);
            added = true;
          }
        }
        if (added) {
          localStorage.setItem(seenKey, JSON.stringify(Array.from(seenSet)));
          queueMicrotask(() => setStorageVersion((v) => v + 1));
        }
      } catch {
        // ignore storage errors
      }
    }
  }, [mounted, pathname, currentUser?.id, role, visibleNoticesForRole]);

  const unreadNotices = useMemo(() => {
    if (!mounted || typeof window === "undefined") return 0;
    void storageVersion;
    try {
      const seenKey = `unicampus:seen-notices:${currentUser?.id || role}`;
      const raw = localStorage.getItem(seenKey);
      const existing: string[] = raw ? JSON.parse(raw) : [];
      const seenSet = new Set(Array.isArray(existing) ? existing : []);
      return visibleNoticesForRole.filter((n) => n.id && !seenSet.has(n.id)).length;
    } catch {
      return 0;
    }
  }, [mounted, storageVersion, currentUser?.id, role, visibleNoticesForRole]);

  const unreadMessages = useMemo(() => {
    if (!mounted) return 0;
    void storageVersion;
    try {
      const effectiveDemo = isDemoMode || !supabaseSyncBridge.isLive();
      const convs = messagesService.getConversations(currentUser, effectiveDemo);
      return convs.reduce((sum, c) => sum + Math.max(0, c.unreadCount || 0), 0);
    } catch {
      return 0;
    }
  }, [mounted, storageVersion, currentUser, isDemoMode]);

  const hasLiveAttendance = useMemo(() => {
    if (!mounted || role !== "teacher") return false;
    void storageVersion;
    try {
      const localActive = getLiveSessionsLocal().some(
        (s) =>
          s.isLive &&
          (!s.instructorId || !currentUser?.id || s.instructorId === currentUser.id)
      );
      return localActive || liveRemoteAttendance;
    } catch {
      return liveRemoteAttendance;
    }
  }, [mounted, role, storageVersion, currentUser?.id, liveRemoteAttendance]);

  const liveCounts: LiveNavBadgeCounts = useMemo(
    () => ({
      pendingApprovals: pendingCount,
      unreadMessages,
      unreadNotices,
      hasLiveAttendance,
    }),
    [pendingCount, unreadMessages, unreadNotices, hasLiveAttendance]
  );

  // Close MoreSheet and sync persisted data-density when route changes
  useEffect(() => {
    syncAdminDensityFromStorage();
    onCloseMore();
    if (scrollContainerRef.current) {
      scrollContainerRef.current.scrollTop = 0;
    }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [pathname]);

  const { section, title, homeHref } = getPortalTitle(role, pathname);
  const isWideWorkspace = Boolean(
    pathname && (
      pathname.startsWith("/admin") ||
      WIDE_WORKSPACE_ROUTES.has(pathname.replace(/\/$/, ""))
    )
  );

  return (
    <LanguageProvider>
      <div className="h-dvh w-full overflow-hidden flex bg-canvas text-fg">
        <SideNav
          role={role}
          collapsed={collapsed}
          onToggleCollapse={() =>
            setCollapsedOverride((prev) => !(prev ?? !isXl))
          }
          pendingCount={pendingCount}
          liveCounts={liveCounts}
        />

        <main className="flex-1 flex flex-col min-w-0 min-h-0 overflow-hidden">
          <TopBar
            role={role}
            section={section}
            title={title}
            homeHref={homeHref}
            onOpenCommand={onOpenCommand}
            onOpenShortcuts={onOpenShortcuts}
          />

          {isFullBleed || isMessages ? (
            <div className="flex-1 w-full min-h-0 overflow-hidden p-0 pb-16 md:pb-0">
              <PageTransition key={pathname} className="h-full">
                {children}
              </PageTransition>
            </div>
          ) : (
            <div
              ref={scrollContainerRef}
              className={`flex-1 min-h-0 overflow-y-auto overflow-x-hidden px-4 sm:px-6 ${
                isWideWorkspace ? "xl:px-8" : "xl:px-10"
              } py-6 pb-24 md:pb-10`}
            >
              <div
                className={`${
                  isWideWorkspace ? "max-w-[1600px]" : "max-w-[1240px]"
                } mx-auto w-full`}
              >
                <PageTransition key={pathname}>{children}</PageTransition>
              </div>
            </div>
          )}
        </main>

        <BottomTabs
          role={role}
          pendingCount={pendingCount}
          liveCounts={liveCounts}
          isMoreOpen={isMoreOpen}
          onOpenMore={onOpenMore}
        />

        <MoreSheet
          role={role}
          isOpen={isMoreOpen}
          onClose={onCloseMore}
          onOpenShortcuts={onOpenShortcuts}
        />
      </div>
    </LanguageProvider>
  );
}
