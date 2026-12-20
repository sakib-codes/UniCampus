"use client";

import { useEffect, useMemo, useState, useSyncExternalStore } from "react";
import Link from "next/link";
import { usePathname, useRouter } from "next/navigation";
import { motion, useReducedMotion } from "framer-motion";
import {
  ChevronLeft,
  ChevronRight,
  Lock,
  LogOut,
} from "lucide-react";
import { useAdminAuth } from "@/context/AdminAuthContext";
import {
  PORTAL_NAV,
  adaptPortalNavItems,
  isTeacherDepartmentAdvisingEnabled,
  isNavItemActive,
  resolveNavBadge,
  type LiveNavBadgeCounts,
  type NavItem,
  type PortalRole,
} from "@/lib/navigation";
import {
  ADMIN_SETTINGS_UPDATED_EVENT,
  readAdminSettings,
} from "@/lib/adminSettings";
import {
  adminService,
  PROGRAMS_UPDATED_EVENT,
} from "@/lib/services/adminService";
import { resolveStudentIdentity } from "@/lib/activeIdentity";
import { BUILT_IN_ACADEMIC_PROGRAMS } from "@/lib/academicPrograms";
import {
  DEFAULT_INSTITUTION_BRANDING,
  getInstitutionBranding,
  getStudentNavLabels,
  isSchoolOrCollegeTier,
  resolveInstitutionTerminology,
} from "@/lib/programTerminology";
import ProfileAvatar from "@/components/common/ProfileAvatar";

const emptySubscribe = () => () => {};

export const NAV_GROUPS: Record<
  PortalRole,
  Array<{ key: string; label: string; ids: string[] }>
> = {
  admin: [
    { key: "overview", label: "Overview", ids: ["overview"] },
    {
      key: "academic",
      label: "Academic",
      ids: ["programs", "users", "departments", "routine", "results", "promotion"],
    },
    {
      key: "operations",
      label: "Operations",
      ids: ["certificates", "notices", "finance", "analytics", "messages", "settings"],
    },
  ],
  student: [
    {
      key: "academic",
      label: "Academic",
      ids: ["home", "advising", "assignments", "routine", "progress", "payments"],
    },
    {
      key: "community",
      label: "Campus & Community",
      ids: ["notices", "classmates", "faculty", "materials", "messages"],
    },
  ],
  teacher: [
    {
      key: "teaching",
      label: "Teaching",
      ids: ["home", "attendance", "gradebook", "advising", "assignments", "routine", "materials"],
    },
    {
      key: "operations",
      label: "Operations",
      ids: ["notices", "payroll", "messages"],
    },
  ],
};

interface SideNavProps {
  role: PortalRole;
  collapsed: boolean;
  onToggleCollapse: () => void;
  pendingCount: number;
  liveCounts?: LiveNavBadgeCounts;
}

export function SideNav({
  role,
  collapsed,
  onToggleCollapse,
  pendingCount,
  liveCounts,
}: SideNavProps) {
  const pathname = usePathname();
  const router = useRouter();
  const { currentUser, isDeptAdmin, isDemoMode, logout } = useAdminAuth();
  const reduceMotion = useReducedMotion();
  const mounted = useSyncExternalStore(
    emptySubscribe,
    () => true,
    () => false
  );
  const [syncTick, setSyncTick] = useState(0);

  useEffect(() => {
    const bump = () => setSyncTick((t) => t + 1);
    window.addEventListener(ADMIN_SETTINGS_UPDATED_EVENT, bump);
    window.addEventListener(PROGRAMS_UPDATED_EVENT, bump);
    window.addEventListener("unicampus:departments-updated", bump);
    window.addEventListener("storage", bump);
    return () => {
      window.removeEventListener(ADMIN_SETTINGS_UPDATED_EVENT, bump);
      window.removeEventListener(PROGRAMS_UPDATED_EVENT, bump);
      window.removeEventListener("unicampus:departments-updated", bump);
      window.removeEventListener("storage", bump);
    };
  }, []);

  const config = PORTAL_NAV[role];

  const branding = useMemo(() => {
    void syncTick;
    if (!mounted) return DEFAULT_INSTITUTION_BRANDING;
    return getInstitutionBranding(readAdminSettings());
  }, [mounted, syncTick]);

  const enabledPrograms = useMemo(() => {
    void syncTick;
    if (!mounted) return [];
    try {
      return adminService.getEnabledPrograms();
    } catch {
      return [];
    }
  }, [mounted, syncTick]);

  const institutionTerminology = useMemo(
    () => resolveInstitutionTerminology(enabledPrograms),
    [enabledPrograms]
  );

  const isSchoolOnlyMode = useMemo(
    () =>
      enabledPrograms.length > 0 &&
      enabledPrograms.every((p) => isSchoolOrCollegeTier(p.tier_category)),
    [enabledPrograms]
  );

  const desktopItems = useMemo(() => {
    void syncTick;
    if (!mounted) return config.desktop;
    if (role === "admin") {
      return config.desktop.map((item) =>
        item.id === "departments"
          ? { ...item, label: institutionTerminology.unitLabelPlural }
          : item
      );
    }
    try {
      const programs = adminService.getPrograms();
      const departments = adminService.getDepartments();
      const subjects = adminService.getSubjects();
      const programPool = programs.length > 0 ? programs : BUILT_IN_ACADEMIC_PROGRAMS;

      if (role === "student") {
        const student = resolveStudentIdentity(
          currentUser,
          isDemoMode,
          departments,
          programs,
          subjects
        );
        const program =
          programPool.find(
            (p) => p.id === student.programId || p.slug === student.programSlug
          ) ?? null;
        const dept =
          departments.find(
            (d) =>
              d.id === student.departmentId ||
              d.code.toLowerCase() === student.departmentCode.toLowerCase()
          ) ?? null;
        const isClosedInDemo =
          isDemoMode &&
          (dept?.credit_mode === "closed" ||
            ((!dept?.credit_mode || dept.credit_mode === "inherit") &&
              program?.default_credit_mode === "closed"));
        const advisingEnabled = isDemoMode
          ? !isClosedInDemo
          : student.effectiveAdvisingState.advisingEnabled;
        const labels = getStudentNavLabels({ program, advisingEnabled });
        return adaptPortalNavItems("student", config.desktop, {
          studentAdvisingEnabled: advisingEnabled,
          studentAdvisingLabel: advisingEnabled ? "Advising" : labels.advisingLabel,
          studentFacultyLabel: labels.facultyLabel,
        });
      }

      if (role === "teacher") {
        const teacherAdvisingEnabled = isTeacherDepartmentAdvisingEnabled({
          currentUser,
          programs,
          departments,
          subjects,
          isDemoMode,
        });
        return adaptPortalNavItems("teacher", config.desktop, {
          teacherAdvisingEnabled,
        });
      }
    } catch {
      return config.desktop;
    }
    return config.desktop;
  }, [
    mounted,
    role,
    syncTick,
    config.desktop,
    currentUser,
    isDemoMode,
    institutionTerminology.unitLabelPlural,
  ]);

  const defaultName =
    role === "admin"
      ? "Administrator"
      : role === "teacher"
      ? "Faculty"
      : "Student";

  const rawDisplayName = currentUser?.full_name || defaultName;
  const displayName =
    role === "admin" &&
    isSchoolOnlyMode &&
    rawDisplayName.toLowerCase() === "university admin"
      ? "School Admin"
      : rawDisplayName;
  const displayMeta =
    role === "admin"
      ? isDeptAdmin
        ? isSchoolOnlyMode
          ? "Wing Admin"
          : "Department Admin"
        : "Admin"
      : role === "teacher"
      ? currentUser?.department_name ||
        (isSchoolOnlyMode ? "Teacher" : "Faculty")
      : currentUser?.student_id || "Student";

  return (
    <aside
      aria-label={`${config.portalLabel} navigation`}
      className={`hidden md:flex flex-col justify-between shrink-0 h-dvh sticky top-0 bg-surface border-r border-line transition-[width] duration-200 select-none z-30 ${
        collapsed ? "w-[72px]" : "w-[240px]"
      }`}
    >
      {/* Top Brand + Nav Links */}
      <div className="flex flex-col flex-1 min-h-0">
        <div
          className={`h-14 flex items-center border-b border-line shrink-0 ${
            collapsed ? "px-3 justify-center" : "px-4 justify-between"
          }`}
        >
          <Link
            href={config.homeHref}
            className="flex items-center gap-2.5 min-w-0 rounded-xl focus:outline-none focus-visible:ring-2 focus-visible:ring-brand"
            title={`${branding.name} ${config.portalLabel}`}
          >
            {/* eslint-disable-next-line @next/next/no-img-element */}
            <img
              src={branding.logoUrl || "/images/unicampus_logo.png"}
              alt={branding.name}
              className="w-8 h-8 rounded-xl object-contain shrink-0"
            />
            {!collapsed && (
              <div className="min-w-0">
                <p className="text-[15px] font-semibold tracking-tight text-fg truncate leading-tight">
                  {branding.name}
                </p>
                <p className="text-xs text-fg-muted truncate leading-tight">
                  {config.portalLabel}
                </p>
              </div>
            )}
          </Link>

          {!collapsed && (
            <button
              type="button"
              onClick={onToggleCollapse}
              title="Collapse sidebar ([)"
              aria-label="Collapse sidebar"
              className="w-8 h-8 rounded-lg flex items-center justify-center text-fg-muted hover:text-fg hover:bg-surface-2 transition-colors cursor-pointer shrink-0"
            >
              <ChevronLeft className="w-4 h-4" />
            </button>
          )}
        </div>

        {collapsed && (
          <div className="px-3 pt-3 flex justify-center">
            <button
              type="button"
              onClick={onToggleCollapse}
              title="Expand sidebar ([)"
              aria-label="Expand sidebar"
              className="w-11 h-9 rounded-xl flex items-center justify-center text-fg-muted hover:text-fg hover:bg-surface-2 transition-colors cursor-pointer"
            >
              <ChevronRight className="w-4 h-4" />
            </button>
          </div>
        )}

        <nav
          className={`flex-1 overflow-y-auto py-3 space-y-1 ${
            collapsed ? "px-2" : "px-3"
          }`}
        >
          {(() => {
            const renderNavItem = (item: NavItem) => {
              const isActive = isNavItemActive(pathname, item.href, item.exact);
              const badgeText = resolveNavBadge(item.badgeKey, role, pendingCount, liveCounts);
              const isRestrictedForDept = Boolean(isDeptAdmin && item.superAdminOnly);
              const Icon = item.icon;

              const badgeClass =
                item.badgeTone === "danger"
                  ? "bg-danger-light text-danger"
                  : item.badgeTone === "success"
                  ? "bg-success-light text-success"
                  : "bg-brand-soft text-brand";

              return (
                <Link
                  key={item.id}
                  href={item.href}
                  title={collapsed ? item.label : undefined}
                  aria-current={isActive ? "page" : undefined}
                  className={`group relative flex items-center h-9 rounded-lg text-sm transition-colors focus:outline-none focus-visible:ring-2 focus-visible:ring-brand ${
                    collapsed ? "justify-center px-2" : "gap-3 px-3"
                  } ${
                    isActive
                      ? "text-brand font-semibold"
                      : isRestrictedForDept
                      ? "text-fg-subtle hover:bg-surface-2 hover:text-fg-muted font-medium"
                      : "text-fg-muted hover:bg-surface-2 hover:text-fg font-medium"
                  }`}
                >
                  {isActive && (
                    <>
                      <motion.span
                        layoutId={`sidenav-active-pill-${role}`}
                        transition={
                          reduceMotion
                            ? { duration: 0 }
                            : { type: "spring", stiffness: 420, damping: 28, mass: 0.8 }
                        }
                        aria-hidden="true"
                        className="absolute inset-0 rounded-xl bg-brand-soft pointer-events-none"
                      />
                    </>
                  )}
                  <Icon className="relative z-10 w-[18px] h-[18px] shrink-0" />
                  {!collapsed && (
                    <div className="relative z-10 flex-1 flex items-center justify-between gap-2 min-w-0">
                      <span className="truncate">{item.label}</span>
                      {badgeText && (
                        <span
                          className={`px-2 py-0.5 rounded-full text-[12px] font-medium leading-none shrink-0 tabular-nums ${badgeClass}`}
                        >
                          {badgeText}
                        </span>
                      )}
                      {isRestrictedForDept && (
                        <span
                          className="inline-flex items-center gap-1 px-1.5 py-0.5 rounded-md bg-surface-2 text-fg-muted text-[12px] leading-none shrink-0"
                          title="Admin only"
                        >
                          <Lock className="w-3 h-3" />
                        </span>
                      )}
                    </div>
                  )}
                </Link>
              );
            };

            if (!collapsed && NAV_GROUPS[role]) {
              const groups = NAV_GROUPS[role];
              const renderedIds = new Set<string>();

              return (
                <div className="space-y-3">
                  {groups.map((group) => {
                    const groupItems = group.ids
                      .map((id) => {
                        renderedIds.add(id);
                        return desktopItems.find((item) => item.id === id);
                      })
                      .filter((item): item is NavItem => Boolean(item));
                    if (groupItems.length === 0) return null;
                    return (
                      <div key={group.key} className="space-y-1">
                        <div className="px-3 pt-3 pb-1 text-[11px] font-semibold uppercase tracking-wider text-fg-subtle">
                          {group.label}
                        </div>
                        {groupItems.map(renderNavItem)}
                      </div>
                    );
                  })}
                  {/* Failsafe to ensure zero dropped navigation items */}
                  {desktopItems
                    .filter((item) => !renderedIds.has(item.id))
                    .map(renderNavItem)}
                </div>
              );
            }

            return desktopItems.map(renderNavItem);
          })()}
        </nav>
      </div>

      {/* Bottom Compact User Strip */}
      <div className="border-t border-line p-3 shrink-0">
        {collapsed ? (
          <div className="flex flex-col items-center gap-2">
            <div className="relative shrink-0" title={`${displayName} (${displayMeta})`}>
              <ProfileAvatar size="sm" alt={displayName} />
              <span
                className="absolute -bottom-0.5 -right-0.5 w-2.5 h-2.5 rounded-full bg-success ring-2 ring-surface"
                aria-hidden="true"
              />
            </div>
            <button
              type="button"
              onClick={async () => {
                await logout();
                if (!isDemoMode && typeof window !== "undefined") {
                  window.location.replace("/login");
                } else {
                  router.replace("/login");
                }
              }}
              title="Sign out"
              aria-label="Sign out"
              className="w-9 h-9 rounded-lg flex items-center justify-center text-fg-muted hover:text-danger hover:bg-danger-light transition-colors cursor-pointer"
            >
              <LogOut className="w-4 h-4" />
            </button>
          </div>
        ) : (
          <div className="flex items-center justify-between gap-2 px-1.5 py-1">
            <div className="flex items-center gap-2.5 min-w-0">
              <div className="relative shrink-0">
                <ProfileAvatar size="sm" alt={displayName} />
                <span
                  className="absolute -bottom-0.5 -right-0.5 w-2.5 h-2.5 rounded-full bg-success ring-2 ring-surface"
                  title="Online"
                  aria-label="Online status"
                />
              </div>
              <div className="min-w-0">
                <p className="text-sm font-medium text-fg truncate leading-tight">
                  {displayName}
                </p>
                <p className="text-xs text-fg-muted truncate leading-tight">
                  {displayMeta}
                </p>
              </div>
            </div>
            <button
              type="button"
              onClick={async () => {
                await logout();
                if (!isDemoMode && typeof window !== "undefined") {
                  window.location.replace("/login");
                } else {
                  router.replace("/login");
                }
              }}
              title="Sign out"
              aria-label="Sign out"
              className="w-8 h-8 rounded-lg flex items-center justify-center text-fg-muted hover:text-danger hover:bg-danger-light transition-colors shrink-0 cursor-pointer"
            >
              <LogOut className="w-4 h-4" />
            </button>
          </div>
        )}
      </div>
    </aside>
  );
}
