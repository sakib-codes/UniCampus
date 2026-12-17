"use client";

import { useEffect, useMemo, useRef, useState, useSyncExternalStore } from "react";
import Link from "next/link";
import { usePathname } from "next/navigation";
import { AnimatePresence, motion, useReducedMotion } from "framer-motion";
import {
  Building2,
  Check,
  ChevronDown,
  Globe,
  GraduationCap,
} from "lucide-react";
import { SearchIcon, type SearchIconHandle } from "@/components/icons/search";
import { useAdminAuth } from "@/context/AdminAuthContext";
import {
  adminService,
  PROGRAMS_UPDATED_EVENT,
} from "@/lib/services/adminService";
import {
  ADMIN_SETTINGS_UPDATED_EVENT,
  readAdminSettings,
} from "@/lib/adminSettings";
import { resolveStudentIdentity } from "@/lib/activeIdentity";
import { BUILT_IN_ACADEMIC_PROGRAMS } from "@/lib/academicPrograms";
import {
  DEFAULT_INSTITUTION_BRANDING,
  getInstitutionBranding,
  getStudentNavLabels,
  resolveInstitutionTerminology,
} from "@/lib/programTerminology";
import type { PortalRole } from "@/lib/navigation";
import { ThemeToggle } from "@/components/common/ThemeToggle";
import { NotificationsMenu } from "@/components/shell/NotificationsMenu";
import { AccountMenu } from "@/components/shell/AccountMenu";
import { BilingualToggle } from "@/components/ui/BilingualToggle";
import { useLanguage } from "@/context/LanguageContext";
import { translatePortalTitle, translateSection } from "@/lib/i18n";

const emptySubscribe = () => () => {};

interface TopBarProps {
  role: PortalRole;
  section: string;
  title: string;
  homeHref: string;
  onOpenCommand: () => void;
  onOpenShortcuts: () => void;
}

export function TopBar({
  role,
  section,
  title,
  homeHref,
  onOpenCommand,
  onOpenShortcuts,
}: TopBarProps) {
  const {
    currentUser,
    isSuperAdmin,
    isDeptAdmin,
    adminDepartmentName,
    activeScopeDeptId,
    setActiveScopeDeptId,
    effectiveDeptId,
    isDemoMode,
  } = useAdminAuth();

  const { locale, setLocale, toggleLocale, t } = useLanguage();
  const pathname = usePathname();
  const mounted = useSyncExternalStore(
    emptySubscribe,
    () => true,
    () => false
  );
  const [scopeOpen, setScopeOpen] = useState(false);
  const [syncTick, setSyncTick] = useState(0);
  const scopeRef = useRef<HTMLDivElement>(null);
  const mobileSearchRef = useRef<SearchIconHandle>(null);
  const desktopSearchRef = useRef<SearchIconHandle>(null);
  const reduceMotion = useReducedMotion();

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

  const branding = useMemo(() => {
    void syncTick;
    if (!mounted) return DEFAULT_INSTITUTION_BRANDING;
    return getInstitutionBranding(readAdminSettings());
  }, [mounted, syncTick]);

  const institutionTerminology = useMemo(() => {
    void syncTick;
    if (!mounted) return resolveInstitutionTerminology([]);
    try {
      return resolveInstitutionTerminology(adminService.getEnabledPrograms());
    } catch {
      return resolveInstitutionTerminology([]);
    }
  }, [mounted, syncTick]);

  const resolvedTitle = useMemo(() => {
    void syncTick;
    if (!mounted) return title;
    if (role === "admin" && pathname?.startsWith("/admin/departments")) {
      return institutionTerminology.unitLabelPlural;
    }
    if (role !== "student") return title;
    if (pathname !== "/advising" && pathname !== "/teachers") return title;
    try {
      const programs = adminService.getPrograms();
      const departments = adminService.getDepartments();
      const subjects = adminService.getSubjects();
      const programPool = programs.length > 0 ? programs : BUILT_IN_ACADEMIC_PROGRAMS;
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
      if (pathname === "/advising") return labels.advisingLabel;
      if (pathname === "/teachers") return labels.facultyLabel;
    } catch {
      return title;
    }
    return title;
  }, [
    mounted,
    role,
    title,
    pathname,
    syncTick,
    currentUser,
    isDemoMode,
    institutionTerminology.unitLabelPlural,
  ]);

  const departments = useMemo(() => {
    void syncTick;
    if (!mounted || role !== "admin") return [];
    try {
      return adminService.getDepartments();
    } catch {
      return [];
    }
  }, [mounted, role, syncTick]);

  useEffect(() => {
    function handleClickOutside(event: MouseEvent) {
      if (scopeRef.current && !scopeRef.current.contains(event.target as Node)) {
        setScopeOpen(false);
      }
    }
    function handleKeyDown(event: KeyboardEvent) {
      if (event.key === "Escape") setScopeOpen(false);
    }
    document.addEventListener("mousedown", handleClickOutside);
    document.addEventListener("keydown", handleKeyDown);
    return () => {
      document.removeEventListener("mousedown", handleClickOutside);
      document.removeEventListener("keydown", handleKeyDown);
    };
  }, []);

  const displaySection = mounted ? translateSection(section, locale) : section;
  const displayTitle = mounted ? translatePortalTitle(resolvedTitle, locale) : resolvedTitle;

  const activeScopeDepartment = departments.find((d) => d.id === effectiveDeptId);
  const activeScopeLabel = isDeptAdmin
    ? adminDepartmentName ||
      activeScopeDepartment?.code ||
      institutionTerminology.unitLabel
    : activeScopeDeptId === "all"
    ? `All ${institutionTerminology.unitLabelPlural}`
    : departments.find((d) => d.id === activeScopeDeptId)?.code ||
      institutionTerminology.unitLabel;

  return (
    <header className="h-14 sticky top-0 z-30 bg-surface/85 backdrop-blur-md border-b border-line px-3 sm:px-4 md:px-6 flex items-center justify-between gap-1.5 sm:gap-2 shrink-0 select-none">
      {/* Left: Mobile Brand Icon + Clean Title */}
      <div className="flex items-center gap-1.5 sm:gap-2.5 min-w-0 flex-1">
        <Link
          href={homeHref}
          aria-label={`${branding.name} ${section}`}
          className="md:hidden w-8 h-8 rounded-lg bg-brand-soft text-brand flex items-center justify-center shrink-0 overflow-hidden"
        >
          {branding.logoUrl ? (
            // eslint-disable-next-line @next/next/no-img-element
            <img
              src={branding.logoUrl}
              alt={branding.name}
              className="w-8 h-8 object-contain"
            />
          ) : (
            <GraduationCap className="w-[18px] h-[18px]" />
          )}
        </Link>

        <div className="flex items-center gap-2 min-w-0">
          <span className="hidden lg:inline text-sm text-fg-muted shrink-0">
            {displaySection}
          </span>
          <span className="hidden lg:inline text-fg-subtle shrink-0">/</span>
          <span className="text-sm sm:text-[15px] font-semibold text-fg truncate">
            {displayTitle}
          </span>
          {mounted && isDemoMode && (
            <span
              title="Running with demo preview data (not connected to live authentication)"
              className="inline-flex items-center gap-1.5 px-2 py-0.5 rounded-full bg-warning/15 text-warning border border-warning/30 text-[11px] font-semibold tracking-wide uppercase shrink-0"
            >
              <span className="w-1.5 h-1.5 rounded-full bg-warning" aria-hidden="true" />
              <span className="hidden sm:inline">{t.common.demoMode}</span>
              <span className="sm:hidden">{t.common.demoShort}</span>
            </span>
          )}
        </div>
      </div>

      {/* Right Controls */}
      <div className="flex items-center gap-1 sm:gap-2.5 shrink-0">
        {/* Admin Department Scope Switcher (only shown when departments exist and not on global Settings) */}
        {role === "admin" && departments.length > 0 && !pathname?.startsWith("/admin/settings") && (
          <div className="hidden sm:block relative" ref={scopeRef}>
            {isSuperAdmin ? (
              <>
                <button
                  type="button"
                  onClick={() => setScopeOpen((prev) => !prev)}
                  aria-label="Department scope"
                  aria-expanded={scopeOpen}
                  aria-haspopup="listbox"
                  className="h-9 px-3 rounded-lg bg-surface-2 border border-line text-sm font-medium text-fg hover:border-brand/40 flex items-center gap-1.5 transition-colors cursor-pointer"
                >
                  {activeScopeDeptId === "all" ? (
                    <Globe className="w-4 h-4 text-brand shrink-0" />
                  ) : (
                    <Building2 className="w-4 h-4 text-brand shrink-0" />
                  )}
                  <span className="max-w-[96px] lg:max-w-[160px] truncate">{activeScopeLabel}</span>
                  <ChevronDown
                    className={`w-3.5 h-3.5 text-fg-muted shrink-0 transition-transform duration-200 ${
                      scopeOpen ? "rotate-180 text-brand" : ""
                    }`}
                  />
                </button>

                <AnimatePresence>
                  {scopeOpen && (
                    <motion.div
                      role="listbox"
                      aria-label="Select department scope"
                      initial={
                        reduceMotion ? { opacity: 1 } : { opacity: 0, y: -8, scale: 0.92 }
                      }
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
                      className="absolute right-0 top-full mt-2 w-64 origin-top-right rounded-2xl border border-line bg-surface shadow-lg p-2 z-50"
                    >
                      <button
                        type="button"
                        role="option"
                        aria-selected={activeScopeDeptId === "all"}
                        onClick={() => {
                          setActiveScopeDeptId("all");
                          setScopeOpen(false);
                        }}
                        className={`w-full flex items-center justify-between gap-2 px-3 py-2.5 rounded-xl text-sm font-medium transition-colors cursor-pointer ${
                          activeScopeDeptId === "all"
                            ? "bg-brand-soft text-brand"
                            : "text-fg hover:bg-surface-2"
                        }`}
                      >
                        <span className="flex items-center gap-2 min-w-0">
                          <Globe className="w-4 h-4 shrink-0" />
                          <span className="truncate">All Departments</span>
                        </span>
                        {activeScopeDeptId === "all" && (
                          <Check className="w-4 h-4 shrink-0" />
                        )}
                      </button>

                      <div className="my-1 border-t border-line" />

                      <div className="max-h-60 overflow-y-auto space-y-0.5">
                        {departments.map((dept) => {
                          const selected = activeScopeDeptId === dept.id;
                          return (
                            <button
                              key={dept.id}
                              type="button"
                              role="option"
                              aria-selected={selected}
                              onClick={() => {
                                setActiveScopeDeptId(dept.id);
                                setScopeOpen(false);
                              }}
                              className={`w-full flex items-center justify-between gap-2 px-3 py-2 rounded-xl text-sm font-medium transition-colors cursor-pointer ${
                                selected
                                  ? "bg-brand-soft text-brand"
                                  : "text-fg-muted hover:text-fg hover:bg-surface-2"
                              }`}
                            >
                              <span className="flex items-center gap-2 min-w-0">
                                <span className="font-mono text-xs text-fg-subtle shrink-0">
                                  {dept.code}
                                </span>
                                <span className="truncate">{dept.name}</span>
                              </span>
                              {selected && <Check className="w-4 h-4 shrink-0" />}
                            </button>
                          );
                        })}
                      </div>
                    </motion.div>
                  )}
                </AnimatePresence>
              </>
            ) : (
              <span className="inline-flex items-center gap-1.5 h-9 px-3 rounded-lg bg-surface-2 border border-line text-sm font-medium text-fg-muted">
                <Building2 className="w-4 h-4 text-brand shrink-0" />
                <span className="max-w-[96px] lg:max-w-[160px] truncate">{activeScopeLabel}</span>
              </span>
            )}
          </div>
        )}

        {/* Search Trigger: 44x44 below sm, 36x36 on sm-lg, clean pill on lg+ */}
        <button
          type="button"
          onClick={onOpenCommand}
          onMouseEnter={() => mobileSearchRef.current?.startAnimation()}
          onMouseLeave={() => mobileSearchRef.current?.stopAnimation()}
          aria-label="Search commands and routes"
          className="lg:hidden w-11 h-11 min-w-[44px] min-h-[44px] sm:w-9 sm:h-9 sm:min-h-9 sm:min-w-9 rounded-lg bg-surface-2 border border-line text-fg-muted hover:text-fg flex items-center justify-center transition-colors cursor-pointer"
        >
          <SearchIcon ref={mobileSearchRef} size={18} aria-hidden="true" />
        </button>

        <button
          type="button"
          onClick={onOpenCommand}
          onMouseEnter={() => desktopSearchRef.current?.startAnimation()}
          onMouseLeave={() => desktopSearchRef.current?.stopAnimation()}
          aria-label="Open command palette"
          className="hidden lg:flex items-center justify-between gap-3 h-9 w-40 xl:w-56 px-3 rounded-lg bg-surface-2 border border-line text-fg-muted hover:text-fg hover:border-fg-subtle/50 transition-colors cursor-pointer"
        >
          <span className="flex items-center gap-2 min-w-0">
            <SearchIcon ref={desktopSearchRef} size={16} className="shrink-0" aria-hidden="true" />
            <span className="text-sm truncate">{t.common.searchEllipsis}</span>
          </span>
          <kbd className="px-1.5 py-0.5 rounded bg-surface border border-line font-mono text-xs text-fg-muted shrink-0">
            ⌘K
          </kbd>
        </button>

        {mounted && (
          <>
            <BilingualToggle
              value={locale}
              onChange={setLocale}
              layoutId="topbar-bilingual-toggle"
              className="hidden sm:inline-flex"
            />
            <button
              type="button"
              onClick={toggleLocale}
              aria-label={locale === "bn" ? "Switch language to English" : "Switch language to বাংলা"}
              title={locale === "bn" ? "Switch to English" : "বাংলায় পরিবর্তন করুন"}
              className="sm:hidden w-11 h-11 min-w-[44px] min-h-[44px] rounded-lg bg-surface-2 border border-line text-xs font-semibold text-fg hover:border-brand/40 flex items-center justify-center transition-colors cursor-pointer"
            >
              {locale === "bn" ? "বাং" : "EN"}
            </button>
          </>
        )}

        <NotificationsMenu
          role={role}
          isSuperAdmin={isSuperAdmin}
          activeScopeLabel={activeScopeLabel}
          scopedDeptId={effectiveDeptId && effectiveDeptId !== "all" ? effectiveDeptId : null}
          scopedDeptName={activeScopeDepartment?.name ?? adminDepartmentName ?? null}
        />

        <ThemeToggle size="sm" />

        <div className="hidden sm:block h-5 w-px bg-line shrink-0" aria-hidden="true" />

        <AccountMenu role={role} onOpenShortcuts={onOpenShortcuts} />
      </div>
    </header>
  );
}
