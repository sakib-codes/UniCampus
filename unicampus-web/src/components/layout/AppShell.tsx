"use client";

import { useState, useEffect, useRef } from "react";
import { usePathname, useRouter } from "next/navigation";
import dynamic from "next/dynamic";
import { useTheme } from "next-themes";
import { AdminRoleGate } from "@/components/admin/AdminRoleGate";
import { TeacherRoleGate } from "@/components/teacher/TeacherRoleGate";
import { StudentRoleGate } from "@/components/layout/StudentRoleGate";
import { PortalShell } from "@/components/shell/PortalShell";
import { PageTransition } from "@/components/common/PageTransition";
import type { PortalRole } from "@/lib/navigation";
import {
  isPublicAuthRoute,
  isSharedPortalRoute,
  normalizePathname,
} from "@/lib/routeAccess";
import { Eye, LogOut } from "lucide-react";
import { Collapse } from "@/components/ui/Collapse";
import { useAdminAuth } from "@/context/AdminAuthContext";
import { executeThemeTransition } from "@/lib/themeTransition";
import {
  ADMIN_SETTINGS_UPDATED_EVENT,
  hydrateAdminSettingsFromSupabase,
  isMaintenanceLockdownActive,
  readAdminSettings,
} from "@/lib/adminSettings";

const CommandPalette = dynamic(
  () =>
    import("@/components/common/CommandPalette").then(
      (mod) => mod.CommandPalette
    ),
  { ssr: false }
);
const KeyboardShortcutsModal = dynamic(
  () =>
    import("@/components/common/KeyboardShortcutsModal").then(
      (mod) => mod.KeyboardShortcutsModal
    ),
  { ssr: false }
);
const MessagingDrawer = dynamic(
  () =>
    import("@/components/common/MessagingDrawer").then(
      (mod) => mod.MessagingDrawer
    ),
  { ssr: false }
);
const GlobalCallOverlay = dynamic(
  () =>
    import("@/components/messages/GlobalCallOverlay").then(
      (mod) => mod.GlobalCallOverlay
    ),
  { ssr: false }
);
const GlobalNoticeToastListener = dynamic(
  () =>
    import("@/components/common/GlobalNoticeToastListener").then(
      (mod) => mod.GlobalNoticeToastListener
    ),
  { ssr: false }
);

export function AppShell({ children }: { children: React.ReactNode }) {
  const pathname = usePathname();
  const router = useRouter();
  const { setTheme, resolvedTheme } = useTheme();
  const {
    currentUser,
    isAdmin: userIsAdmin,
    isPreviewing,
    previewProfile,
    exitPreview,
  } = useAdminAuth();

  const [isCommandOpen, setIsCommandOpen] = useState(false);
  const [isShortcutsOpen, setIsShortcutsOpen] = useState(false);
  const [isMessagingOpen, setIsMessagingOpen] = useState(false);
  const [messagingPeerName, setMessagingPeerName] = useState<string | null>(null);
  const [isMoreOpen, setIsMoreOpen] = useState(false);
  const [adminSettings, setAdminSettings] = useState<{
    maintenanceMode: boolean;
    maintenanceReason: string;
  }>(() => ({
    maintenanceMode: false,
    maintenanceReason: "",
  }));
  const pendingKeyRef = useRef<string | null>(null);
  const pendingTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);

  useEffect(() => {
    const handleSettingsUpdate = () => {
      setAdminSettings(readAdminSettings());
    };
    queueMicrotask(handleSettingsUpdate);
    void hydrateAdminSettingsFromSupabase().then(handleSettingsUpdate);
    window.addEventListener(ADMIN_SETTINGS_UPDATED_EVENT, handleSettingsUpdate);
    window.addEventListener("storage", handleSettingsUpdate);
    return () => {
      window.removeEventListener(ADMIN_SETTINGS_UPDATED_EVENT, handleSettingsUpdate);
      window.removeEventListener("storage", handleSettingsUpdate);
    };
  }, []);

  const normalizedPath = normalizePathname(pathname);
  const isSplash = isPublicAuthRoute(normalizedPath);
  const isAdminPath =
    normalizedPath === "/admin" || normalizedPath.startsWith("/admin/");
  const isTeacherPath =
    normalizedPath === "/teacher" || normalizedPath.startsWith("/teacher/");
  const isAdminUser = currentUser?.role === "admin" && !isPreviewing;
  const isTeacherUser = currentUser?.role === "teacher";
  const isSharedRoute = isSharedPortalRoute(normalizedPath);

  const isAdmin = isAdminPath || (isAdminUser && isSharedRoute);
  const isTeacher = !isAdmin && (isTeacherPath || (isTeacherUser && isSharedRoute));
  const isMessages = normalizedPath === "/messages";
  const isFullBleed =
    normalizedPath === "/messages" ||
    normalizedPath === "/notices" ||
    normalizedPath.startsWith("/notices/");

  const role: PortalRole = isAdmin ? "admin" : isTeacher ? "teacher" : "student";

  // Global keyboard shortcuts & custom shell events
  useEffect(() => {
    function clearPendingChord() {
      pendingKeyRef.current = null;
      if (pendingTimerRef.current) {
        clearTimeout(pendingTimerRef.current);
        pendingTimerRef.current = null;
      }
    }

    function handleKeyDown(e: KeyboardEvent) {
      const target = e.target as HTMLElement | null;
      const isInput =
        target instanceof HTMLInputElement ||
        target instanceof HTMLTextAreaElement ||
        target instanceof HTMLSelectElement ||
        Boolean(target?.isContentEditable);

      if ((e.metaKey || e.ctrlKey) && e.key.toLowerCase() === "k") {
        e.preventDefault();
        clearPendingChord();
        setIsCommandOpen((prev) => !prev);
        return;
      }

      if (isInput) return;

      if (pendingKeyRef.current === "g") {
        if (["Shift", "Control", "Alt", "Meta"].includes(e.key)) {
          return;
        }
        clearPendingChord();
        if (e.ctrlKey || e.metaKey || e.altKey) {
          return;
        }
        const key = e.key.toLowerCase();
        if (key === "d") {
          const home =
            currentUser?.role === "admin"
              ? "/admin/dashboard"
              : currentUser?.role === "teacher"
              ? "/teacher/dashboard"
              : "/dashboard";
          router.push(home);
        } else if (
          key === "f" &&
          (currentUser?.role === "teacher" || userIsAdmin)
        ) {
          router.push("/teacher/dashboard");
        } else if (key === "a" && userIsAdmin) {
          router.push("/admin/dashboard");
        } else if (key === "r" && currentUser?.role === "student") {
          router.push("/routine");
        } else if (key === "n" && currentUser?.role === "student") {
          router.push("/notices");
        } else if (key === "t") {
          router.push("/teachers");
        } else if (key === "s" && currentUser?.role === "student") {
          router.push("/students");
        } else if (key === "m" && currentUser?.role === "student") {
          router.push("/dashboard/progress");
        } else if (key === "c") {
          router.push("/messages");
        } else if (key === "p" && currentUser?.role === "student") {
          router.push("/profile");
        }
        return;
      }

      if (e.key === "?") {
        e.preventDefault();
        setIsShortcutsOpen((prev) => !prev);
        return;
      }

      if (
        e.key.toLowerCase() === "t" &&
        !e.ctrlKey &&
        !e.metaKey &&
        !e.altKey
      ) {
        e.preventDefault();
        executeThemeTransition({
          theme: resolvedTheme === "dark" ? "light" : "dark",
          event: null,
          setTheme,
          currentTheme: resolvedTheme,
        });
        return;
      }

      if (
        e.key.toLowerCase() === "g" &&
        !e.ctrlKey &&
        !e.metaKey &&
        !e.altKey
      ) {
        clearPendingChord();
        pendingKeyRef.current = "g";
        pendingTimerRef.current = setTimeout(() => {
          pendingKeyRef.current = null;
          pendingTimerRef.current = null;
        }, 1000);
      }
    }

    function handleOpenCommand() {
      setIsCommandOpen(true);
    }

    function handleOpenMessaging(e: Event) {
      const detail = (e as CustomEvent<{ peerName?: string }>).detail;
      setMessagingPeerName(detail?.peerName ?? null);
      setIsMessagingOpen(true);
    }

    function handleOpenMobileNav() {
      setIsMoreOpen(true);
    }

    window.addEventListener("keydown", handleKeyDown);
    window.addEventListener("open-command-palette", handleOpenCommand);
    window.addEventListener("open-messaging", handleOpenMessaging);
    window.addEventListener("open-mobile-nav", handleOpenMobileNav);

    return () => {
      clearPendingChord();
      window.removeEventListener("keydown", handleKeyDown);
      window.removeEventListener("open-command-palette", handleOpenCommand);
      window.removeEventListener("open-messaging", handleOpenMessaging);
      window.removeEventListener("open-mobile-nav", handleOpenMobileNav);
    };
  }, [
    resolvedTheme,
    setTheme,
    router,
    currentUser?.role,
    userIsAdmin,
  ]);

  let mainLayout: React.ReactNode;

  if (isSplash) {
    mainLayout = (
      <div className="min-h-dvh w-full bg-canvas text-fg selection:bg-brand selection:text-on-brand">
        <PageTransition key={pathname} className="min-h-dvh">
          {children}
        </PageTransition>
      </div>
    );
  } else {
    const shell = (
      <PortalShell
        role={role}
        isMessages={isMessages}
        isFullBleed={isFullBleed}
        onOpenShortcuts={() => setIsShortcutsOpen(true)}
        onOpenCommand={() => setIsCommandOpen(true)}
        isMoreOpen={isMoreOpen}
        onOpenMore={() => setIsMoreOpen(true)}
        onCloseMore={() => setIsMoreOpen(false)}
      >
        {children}
      </PortalShell>
    );

    if (isAdmin) {
      mainLayout = <AdminRoleGate>{shell}</AdminRoleGate>;
    } else if (isTeacher) {
      mainLayout = <TeacherRoleGate>{shell}</TeacherRoleGate>;
    } else {
      mainLayout = <StudentRoleGate>{shell}</StudentRoleGate>;
    }
  }

  return (
    <>
      <Collapse open={isPreviewing && Boolean(previewProfile) && !isSplash}>
        {previewProfile && (
          <div className="bg-brand text-on-brand px-4 py-2 text-xs font-medium flex items-center justify-between gap-3 sticky top-0 z-50 border-b border-white/15">
            <div className="flex items-center gap-2 min-w-0">
              <Eye className="w-3.5 h-3.5 shrink-0" aria-hidden="true" />
              <span className="truncate">
                <strong>Role Preview:</strong> Viewing portal as{" "}
                <strong className="font-semibold">{previewProfile.full_name}</strong>{" "}
                <span className="opacity-85">
                  ({previewProfile.role === "teacher" ? "Faculty" : previewProfile.role === "admin" ? "Admin" : "Student"}
                  {previewProfile.student_id || previewProfile.teacher_code
                    ? ` · ${previewProfile.student_id || previewProfile.teacher_code}`
                    : ""})
                </span>
              </span>
            </div>
            <button
              type="button"
              onClick={() => {
                exitPreview();
                router.push("/admin/users");
              }}
              className="min-h-[44px] px-3 py-1 rounded-lg bg-white/15 hover:bg-white/25 text-on-brand text-xs font-semibold inline-flex items-center gap-1.5 shrink-0 transition-colors cursor-pointer"
            >
              <LogOut className="w-3.5 h-3.5" aria-hidden="true" />
              <span>Exit Preview</span>
            </button>
          </div>
        )}
      </Collapse>
      {adminSettings.maintenanceMode && isMaintenanceLockdownActive(role) && !isSplash && (
        <div className="bg-danger text-on-brand px-4 py-2 text-xs font-semibold flex items-center justify-between gap-3 shadow-md z-50 sticky top-0">
          <div className="flex items-center gap-2 min-w-0">
            <span className="w-2 h-2 rounded-full bg-on-brand animate-pulse shrink-0" />
            <span className="truncate">
              <strong>Campus Maintenance Lockdown:</strong>{" "}
              {adminSettings.maintenanceReason ||
                "Scheduled term-end grade synchronization & maintenance. Features are operating in read-only mode."}
            </span>
          </div>
          <span className="font-mono text-[10px] bg-black/25 px-2 py-0.5 rounded text-on-brand shrink-0">
            Read-Only
          </span>
        </div>
      )}
      {mainLayout}
      {isCommandOpen ? (
        <CommandPalette
          isOpen={isCommandOpen}
          onClose={() => setIsCommandOpen(false)}
        />
      ) : null}
      {isShortcutsOpen ? (
        <KeyboardShortcutsModal
          isOpen={isShortcutsOpen}
          onClose={() => setIsShortcutsOpen(false)}
        />
      ) : null}
      {isMessagingOpen ? (
        <MessagingDrawer
          key={`${currentUser?.role ?? "student"}-${messagingPeerName ?? "default"}`}
          isOpen={isMessagingOpen}
          initialPeerName={messagingPeerName}
          onClose={() => {
            setIsMessagingOpen(false);
            setMessagingPeerName(null);
          }}
        />
      ) : null}
      <GlobalCallOverlay />
      <GlobalNoticeToastListener />
    </>
  );
}
