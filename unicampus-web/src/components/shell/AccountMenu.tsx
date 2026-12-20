"use client";

import { useEffect, useMemo, useRef, useState } from "react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { AnimatePresence, motion, useReducedMotion } from "framer-motion";
import {
  BarChart3,
  Check,
  ChevronDown,
  Keyboard,
  Lock,
  LogOut,
  MessageSquare,
  Settings,
  TrendingUp,
  User as UserIcon,
  Users,
} from "lucide-react";
import { useAdminAuth } from "@/context/AdminAuthContext";
import {
  adminService,
  PROGRAMS_UPDATED_EVENT,
} from "@/lib/services/adminService";
import {
  getPresenceOptionsForRole,
  persistPresenceStatus,
  usePresenceStatus,
} from "@/lib/presenceStatus";
import { PresenceDot } from "@/components/ui/PresenceDot";
import { isSchoolOrCollegeTier } from "@/lib/programTerminology";
import type { PortalRole } from "@/lib/navigation";
import ProfileAvatar from "@/components/common/ProfileAvatar";

interface AccountMenuProps {
  role: PortalRole;
  onOpenShortcuts: () => void;
}

export function AccountMenu({ role, onOpenShortcuts }: AccountMenuProps) {
  const router = useRouter();
  const { currentUser, isSuperAdmin, isDeptAdmin, isDemoMode, logout } = useAdminAuth();
  const presenceStatus = usePresenceStatus(
    currentUser?.availability_status,
    role
  );
  const rolePresenceOptions = useMemo(
    () => getPresenceOptionsForRole(role),
    [role]
  );
  const [open, setOpen] = useState(false);
  const [statusMenuOpen, setStatusMenuOpen] = useState(false);
  const [syncTick, setSyncTick] = useState(0);
  const containerRef = useRef<HTMLDivElement>(null);
  const reduceMotion = useReducedMotion();

  useEffect(() => {
    const bump = () => setSyncTick((t) => t + 1);
    window.addEventListener(PROGRAMS_UPDATED_EVENT, bump);
    return () => window.removeEventListener(PROGRAMS_UPDATED_EVENT, bump);
  }, []);

  const isSchoolOnlyMode = useMemo(() => {
    void syncTick;
    try {
      const enabled = adminService.getEnabledPrograms();
      return (
        enabled.length > 0 &&
        enabled.every((p) => isSchoolOrCollegeTier(p.tier_category))
      );
    } catch {
      return false;
    }
  }, [syncTick]);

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

  const defaultName =
    role === "admin"
      ? "Administrator"
      : role === "teacher"
      ? "Faculty Member"
      : "Student";

  const defaultEmail = isDemoMode
    ? role === "admin"
      ? "admin@institution.edu"
      : role === "teacher"
      ? "faculty@institution.edu"
      : "student@institution.edu"
    : "";

  const rawDisplayName = currentUser?.full_name || defaultName;
  const displayName =
    role === "admin" &&
    isSchoolOnlyMode &&
    rawDisplayName.toLowerCase() === "university admin"
      ? "School Admin"
      : rawDisplayName;
  const displayEmail = currentUser?.email || defaultEmail;

  const roleBadge =
    role === "admin"
      ? isSuperAdmin
        ? "Admin"
        : "Department Admin"
      : role === "teacher"
      ? `${currentUser?.department_name || "Academic"} Faculty`
      : `${currentUser?.semester_name || "Enrolled"} • ${
          currentUser?.department_name || "Department"
        }`;

  const links =
    role === "admin"
      ? [
          {
            href: "/messages",
            label: "Messages",
            icon: MessageSquare,
            locked: false,
          },
          {
            href: "/settings",
            label: "Account Settings",
            icon: UserIcon,
            locked: false,
          },
          {
            href: "/admin/analytics",
            label: "Analytics",
            icon: BarChart3,
            locked: false,
          },
          {
            href: "/admin/settings",
            label: "Global Settings",
            icon: Settings,
            locked: isDeptAdmin,
          },
        ]
      : role === "teacher"
      ? [
          {
            href: "/teacher/profile",
            label: "Faculty Profile",
            icon: UserIcon,
            locked: false,
          },
          {
            href: "/teachers",
            label: "Faculty Directory",
            icon: Users,
            locked: false,
          },
          {
            href: "/settings",
            label: "Account Settings",
            icon: Settings,
            locked: false,
          },
        ]
      : [
          {
            href: "/profile",
            label: "My Profile",
            icon: UserIcon,
            locked: false,
          },
          {
            href: "/dashboard/progress",
            label: "Academic Progress",
            icon: TrendingUp,
            locked: false,
          },
          {
            href: "/settings",
            label: "Account Settings",
            icon: Settings,
            locked: false,
          },
        ];

  return (
    <div className="relative" ref={containerRef}>
      <button
        type="button"
        onClick={() => setOpen((prev) => !prev)}
        aria-label="Account menu"
        aria-expanded={open}
        aria-haspopup="menu"
        className="w-11 h-11 min-w-[44px] min-h-[44px] sm:w-9 sm:h-9 sm:min-w-0 sm:min-h-0 rounded-lg flex items-center justify-center hover:bg-surface-2 transition-colors cursor-pointer"
      >
        <span className="relative inline-flex">
          <ProfileAvatar
            alt={displayName}
            size="sm"
            className="border border-line"
          />
          <PresenceDot
            status={presenceStatus}
            size="sm"
            className="absolute -bottom-0.5 -right-0.5"
          />
        </span>
      </button>

      <AnimatePresence>
        {open && (
          <motion.div
            role="menu"
            aria-label="Account options"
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
            className="absolute right-0 top-full mt-2 w-[calc(100vw-2rem)] sm:w-72 max-w-[320px] origin-top-right rounded-2xl border border-line bg-surface shadow-lg p-4 text-fg z-50"
          >
            {/* User Header */}
            <div className="flex items-center gap-3 pb-3.5 border-b border-line">
              <div className="relative shrink-0">
                <ProfileAvatar size="md" alt={displayName} />
                <PresenceDot
                  status={presenceStatus}
                  size="md"
                  className="absolute -bottom-0.5 -right-0.5"
                />
              </div>
              <div className="min-w-0">
                <p className="text-sm font-semibold text-fg truncate">
                  {displayName}
                </p>
                {displayEmail ? (
                  <p className="text-xs text-fg-muted truncate">{displayEmail}</p>
                ) : null}
                <span className="inline-block max-w-full truncate mt-1 px-2 py-0.5 rounded-full bg-brand-soft text-brand text-[12px] font-medium">
                  {roleBadge}
                </span>
              </div>
            </div>

            {/* Teams-style Presence Status Picker */}
            <div className="py-2 border-b border-line">
              <button
                type="button"
                onClick={() => setStatusMenuOpen((prev) => !prev)}
                aria-expanded={statusMenuOpen}
                className="w-full flex items-center justify-between gap-2 px-3 py-2 rounded-xl text-sm font-medium text-fg hover:bg-surface-2 transition-colors min-h-[44px] cursor-pointer"
              >
                <span className="flex items-center gap-2.5 min-w-0">
                  <PresenceDot status={presenceStatus} size="md" />
                  <span className="truncate">{presenceStatus}</span>
                </span>
                <ChevronDown
                  className={`w-4 h-4 text-fg-muted shrink-0 transition-transform duration-150 ${
                    statusMenuOpen ? "rotate-180" : ""
                  }`}
                />
              </button>

              {statusMenuOpen && (
                <div className="mt-1 space-y-0.5 pl-1">
                  {rolePresenceOptions.map((opt) => {
                    const isSelected = opt.value === presenceStatus;
                    return (
                      <button
                        key={opt.value}
                        type="button"
                        role="menuitemradio"
                        aria-checked={isSelected}
                        onClick={() => {
                          void persistPresenceStatus(
                            opt.value,
                            currentUser?.id,
                            isDemoMode
                          );
                          setStatusMenuOpen(false);
                        }}
                        className={`w-full flex items-start justify-between gap-2 px-3 py-2 rounded-xl text-left transition-colors cursor-pointer ${
                          isSelected
                            ? "bg-surface-2 text-fg"
                            : "text-fg-muted hover:text-fg hover:bg-surface-2/60"
                        }`}
                      >
                        <span className="flex items-start gap-2.5 min-w-0">
                          <PresenceDot
                            status={opt.value}
                            size="sm"
                            className="mt-1"
                          />
                          <span className="min-w-0">
                            <span className="block text-xs font-semibold text-fg leading-snug">
                              {opt.label}
                            </span>
                            <span className="block text-[11px] text-fg-muted leading-snug">
                              {opt.description}
                            </span>
                          </span>
                        </span>
                        {isSelected && (
                          <Check className="w-3.5 h-3.5 text-brand shrink-0 mt-1" />
                        )}
                      </button>
                    );
                  })}
                </div>
              )}
            </div>

            {/* Links */}
            <div className="py-2 space-y-0.5">
              {links.map((item) => {
                const Icon = item.icon;
                return (
                  <Link
                    key={item.href}
                    href={item.href}
                    role="menuitem"
                    onClick={() => setOpen(false)}
                    className="flex items-center justify-between gap-2 px-3 py-2.5 rounded-xl text-sm font-medium text-fg-muted hover:text-fg hover:bg-surface-2 transition-colors min-h-[44px]"
                  >
                    <span className="flex items-center gap-2.5 min-w-0">
                      <Icon className="w-4 h-4 shrink-0" />
                      <span className="truncate">{item.label}</span>
                    </span>
                    {item.locked && (
                      <Lock className="w-3.5 h-3.5 text-fg-subtle shrink-0" />
                    )}
                  </Link>
                );
              })}

              <button
                type="button"
                role="menuitem"
                onClick={() => {
                  setOpen(false);
                  onOpenShortcuts();
                }}
                className="hidden md:flex w-full items-center justify-between gap-2 px-3 py-2.5 rounded-xl text-sm font-medium text-fg-muted hover:text-fg hover:bg-surface-2 transition-colors min-h-[44px] cursor-pointer"
              >
                <span className="flex items-center gap-2.5">
                  <Keyboard className="w-4 h-4 shrink-0" />
                  <span>Keyboard Shortcuts</span>
                </span>
                <kbd className="px-1.5 py-0.5 rounded bg-surface-2 border border-line font-mono text-xs text-fg-muted">
                  ?
                </kbd>
              </button>
            </div>

            {/* Sign Out */}
            <div className="pt-2 border-t border-line">
              <button
                type="button"
                role="menuitem"
                onClick={async () => {
                  setOpen(false);
                  await logout();
                  if (!isDemoMode && typeof window !== "undefined") {
                    window.location.replace("/login");
                  } else {
                    router.replace("/login");
                  }
                }}
                className="w-full flex items-center gap-2.5 px-3 py-2.5 rounded-xl text-sm font-medium text-danger hover:bg-danger-light transition-colors min-h-[44px] cursor-pointer"
              >
                <LogOut className="w-4 h-4 shrink-0" />
                <span>Sign Out</span>
              </button>
            </div>
          </motion.div>
        )}
      </AnimatePresence>
    </div>
  );
}
