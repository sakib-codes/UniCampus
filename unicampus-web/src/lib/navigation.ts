import {
  Award,
  BarChart3,
  BookOpen,
  Building2,
  Calendar,
  CheckSquare,
  ClipboardList,
  CreditCard,
  FileBadge2,
  FolderGit2,
  GraduationCap,
  Home,
  Layers,
  LayoutDashboard,
  Megaphone,
  Menu,
  MessageSquare,
  Settings,
  TrendingUp,
  User,
  Users,
  type LucideIcon,
} from "lucide-react";
import {
  BUILT_IN_ACADEMIC_PROGRAMS,
  resolveEffectiveAdvisingState,
} from "@/lib/academicPrograms";
import type { AcademicProgram, Department, Subject } from "@/types/admin";

export type PortalRole = "student" | "teacher" | "admin";

export type NavBadgeKey =
  | "notices"
  | "messages"
  | "pendingApprovals"
  | "liveAttendance";

export interface NavItem {
  id: string;
  label: string;
  href: string;
  icon: LucideIcon;
  badgeKey?: NavBadgeKey;
  badgeTone?: "brand" | "danger" | "success";
  superAdminOnly?: boolean;
  exact?: boolean;
}

export interface BottomTabItem {
  id: string;
  label: string;
  href?: string;
  icon: LucideIcon;
  badgeKey?: NavBadgeKey;
  action?: "more";
  exact?: boolean;
}

export interface PortalNavConfig {
  portalLabel: string;
  homeHref: string;
  desktop: NavItem[];
  mobileTabs: BottomTabItem[];
  mobileOverflow: NavItem[];
}

export const PORTAL_NAV: Record<PortalRole, PortalNavConfig> = {
  student: {
    portalLabel: "Student",
    homeHref: "/dashboard",
    desktop: [
      { id: "home", label: "Home", href: "/dashboard", icon: Home, exact: true },
      { id: "advising", label: "Advising", href: "/advising", icon: BookOpen },
      { id: "assignments", label: "Assignments", href: "/assignments", icon: ClipboardList },
      { id: "routine", label: "Routine", href: "/routine", icon: Calendar },
      { id: "progress", label: "Progress", href: "/dashboard/progress", icon: TrendingUp },
      { id: "payments", label: "Payments", href: "/payments", icon: CreditCard },
      {
        id: "notices",
        label: "Notices",
        href: "/notices",
        icon: Megaphone,
        badgeKey: "notices",
        badgeTone: "brand",
      },
      { id: "classmates", label: "Classmates", href: "/students", icon: GraduationCap },
      { id: "faculty", label: "Faculty", href: "/teachers", icon: Users },
      { id: "materials", label: "Materials", href: "/materials", icon: FolderGit2 },
      {
        id: "messages",
        label: "Messages",
        href: "/messages",
        icon: MessageSquare,
        badgeKey: "messages",
        badgeTone: "brand",
      },
    ],
    mobileTabs: [
      { id: "home", label: "Home", href: "/dashboard", icon: Home, exact: true },
      { id: "routine", label: "Routine", href: "/routine", icon: Calendar },
      { id: "notices", label: "Notices", href: "/notices", icon: Megaphone, badgeKey: "notices" },
      {
        id: "messages",
        label: "Messages",
        href: "/messages",
        icon: MessageSquare,
        badgeKey: "messages",
      },
      { id: "more", label: "More", icon: Menu, action: "more" },
    ],
    mobileOverflow: [
      { id: "profile", label: "Profile", href: "/profile", icon: User },
      { id: "advising", label: "Advising", href: "/advising", icon: BookOpen },
      { id: "assignments", label: "Assignments", href: "/assignments", icon: ClipboardList },
      { id: "payments", label: "Payments", href: "/payments", icon: CreditCard },
      { id: "progress", label: "Progress", href: "/dashboard/progress", icon: TrendingUp },
      { id: "classmates", label: "Classmates", href: "/students", icon: GraduationCap },
      { id: "faculty", label: "Faculty", href: "/teachers", icon: Users },
      { id: "materials", label: "Materials", href: "/materials", icon: FolderGit2 },
      { id: "settings", label: "Settings", href: "/settings", icon: Settings },
    ],
  },
  teacher: {
    portalLabel: "Faculty",
    homeHref: "/teacher/dashboard",
    desktop: [
      {
        id: "home",
        label: "Home",
        href: "/teacher/dashboard",
        icon: LayoutDashboard,
        exact: true,
      },
      {
        id: "attendance",
        label: "Attendance",
        href: "/teacher/attendance",
        icon: CheckSquare,
        badgeKey: "liveAttendance",
        badgeTone: "success",
      },
      { id: "gradebook", label: "Gradebook", href: "/teacher/grades", icon: GraduationCap },
      { id: "advising", label: "Advising", href: "/teacher/advising", icon: BookOpen },
      { id: "assignments", label: "Assignments", href: "/teacher/assignments", icon: ClipboardList },
      { id: "routine", label: "Routine", href: "/teacher/routine", icon: Calendar },
      { id: "materials", label: "Materials", href: "/teacher/materials", icon: FolderGit2 },
      { id: "notices", label: "Notices", href: "/teacher/notices", icon: Megaphone },
      { id: "payroll", label: "Payroll", href: "/teacher/payroll", icon: CreditCard },
      {
        id: "messages",
        label: "Messages",
        href: "/messages",
        icon: MessageSquare,
        badgeKey: "messages",
        badgeTone: "brand",
      },
    ],
    mobileTabs: [
      { id: "home", label: "Home", href: "/teacher/dashboard", icon: LayoutDashboard, exact: true },
      {
        id: "attendance",
        label: "Attendance",
        href: "/teacher/attendance",
        icon: CheckSquare,
        badgeKey: "liveAttendance",
      },
      { id: "gradebook", label: "Gradebook", href: "/teacher/grades", icon: GraduationCap },
      {
        id: "messages",
        label: "Messages",
        href: "/messages",
        icon: MessageSquare,
        badgeKey: "messages",
      },
      { id: "more", label: "More", icon: Menu, action: "more" },
    ],
    mobileOverflow: [
      { id: "advising", label: "Advising Approvals", href: "/teacher/advising", icon: BookOpen },
      { id: "assignments", label: "Assignments", href: "/teacher/assignments", icon: ClipboardList },
      { id: "routine", label: "Routine", href: "/teacher/routine", icon: Calendar },
      { id: "materials", label: "Materials", href: "/teacher/materials", icon: FolderGit2 },
      { id: "notices", label: "Notices", href: "/teacher/notices", icon: Megaphone },
      { id: "payroll", label: "Payroll", href: "/teacher/payroll", icon: CreditCard },
      { id: "faculty-profile", label: "Faculty Profile", href: "/teacher/profile", icon: User },
      { id: "faculty-directory", label: "Faculty Directory", href: "/teachers", icon: Users },
      { id: "settings", label: "Settings", href: "/settings", icon: Settings },
    ],
  },
  admin: {
    portalLabel: "Admin",
    homeHref: "/admin/dashboard",
    desktop: [
      {
        id: "overview",
        label: "Overview",
        href: "/admin/dashboard",
        icon: LayoutDashboard,
        exact: true,
      },
      {
        id: "programs",
        label: "Programs",
        href: "/admin/programs",
        icon: Layers,
        superAdminOnly: true,
      },
      {
        id: "users",
        label: "Users",
        href: "/admin/users",
        icon: Users,
        badgeKey: "pendingApprovals",
        badgeTone: "danger",
      },
      { id: "departments", label: "Departments", href: "/admin/departments", icon: Building2 },
      { id: "routine", label: "Routine", href: "/admin/routine", icon: Calendar },
      { id: "results", label: "Results", href: "/admin/results", icon: Award },
      { id: "promotion", label: "Promotion", href: "/admin/promotion", icon: GraduationCap },
      { id: "certificates", label: "Certificates", href: "/admin/certificates", icon: FileBadge2 },
      { id: "notices", label: "Notices", href: "/admin/notices", icon: Megaphone },
      { id: "finance", label: "Finance", href: "/admin/finance", icon: CreditCard },
      { id: "analytics", label: "Analytics", href: "/admin/analytics", icon: BarChart3 },
      {
        id: "messages",
        label: "Messages",
        href: "/messages",
        icon: MessageSquare,
        badgeKey: "messages",
        badgeTone: "brand",
      },
      {
        id: "settings",
        label: "Settings",
        href: "/admin/settings",
        icon: Settings,
        superAdminOnly: true,
      },
    ],
    mobileTabs: [
      { id: "overview", label: "Overview", href: "/admin/dashboard", icon: LayoutDashboard, exact: true },
      {
        id: "users",
        label: "Users",
        href: "/admin/users",
        icon: Users,
        badgeKey: "pendingApprovals",
      },
      { id: "routine", label: "Routine", href: "/admin/routine", icon: Calendar },
      { id: "notices", label: "Notices", href: "/admin/notices", icon: Megaphone },
      { id: "more", label: "More", icon: Menu, action: "more" },
    ],
    mobileOverflow: [
      {
        id: "programs",
        label: "Programs",
        href: "/admin/programs",
        icon: Layers,
        superAdminOnly: true,
      },
      { id: "departments", label: "Departments", href: "/admin/departments", icon: Building2 },
      { id: "results", label: "Results", href: "/admin/results", icon: Award },
      { id: "promotion", label: "Promotion", href: "/admin/promotion", icon: GraduationCap },
      { id: "certificates", label: "Certificates", href: "/admin/certificates", icon: FileBadge2 },
      { id: "finance", label: "Finance", href: "/admin/finance", icon: CreditCard },
      { id: "analytics", label: "Analytics", href: "/admin/analytics", icon: BarChart3 },
      { id: "messages", label: "Messages", href: "/messages", icon: MessageSquare },
      { id: "account-settings", label: "Account Settings", href: "/settings", icon: User },
      {
        id: "settings",
        label: "Global Settings",
        href: "/admin/settings",
        icon: Settings,
        superAdminOnly: true,
      },
    ],
  },
};

export function isNavItemActive(pathname: string, href: string, exact = false): boolean {
  if (pathname === href) return true;
  if (href === "/dashboard" && (pathname === "/" || pathname === "/student")) return true;
  if (href === "/teacher/dashboard" && pathname === "/teacher") return true;
  if (href === "/admin/dashboard" && pathname === "/admin") return true;
  if (exact) return false;
  return pathname.startsWith(`${href}/`);
}

export interface LiveNavBadgeCounts {
  pendingApprovals?: number;
  unreadMessages?: number;
  unreadNotices?: number;
  hasLiveAttendance?: boolean;
}

export function resolveNavBadge(
  badgeKey: NavBadgeKey | undefined,
  _role: PortalRole,
  pendingCount: number,
  liveCounts?: LiveNavBadgeCounts
): string | null {
  if (!badgeKey) return null;
  switch (badgeKey) {
    case "notices":
      return liveCounts?.unreadNotices && liveCounts.unreadNotices > 0
        ? String(liveCounts.unreadNotices)
        : null;
    case "messages":
      return liveCounts?.unreadMessages && liveCounts.unreadMessages > 0
        ? String(liveCounts.unreadMessages)
        : null;
    case "liveAttendance":
      return liveCounts?.hasLiveAttendance ? "Live" : null;
    case "pendingApprovals": {
      const count = liveCounts?.pendingApprovals ?? pendingCount;
      return count > 0 ? String(count) : null;
    }
    default:
      return null;
  }
}

export function getPortalTitle(
  role: PortalRole,
  pathname: string
): { section: string; title: string; homeHref: string } {
  if (role === "admin") {
    const homeHref = "/admin/dashboard";
    if (pathname === "/admin" || pathname === "/admin/dashboard") {
      return { section: "Admin", title: "Overview", homeHref };
    }
    if (pathname.startsWith("/admin/programs")) {
      return { section: "Admin", title: "Programs", homeHref };
    }
    if (pathname.startsWith("/admin/users")) {
      return { section: "Admin", title: "Users", homeHref };
    }
    if (pathname.startsWith("/admin/departments")) {
      return { section: "Admin", title: "Departments", homeHref };
    }
    if (pathname.startsWith("/admin/routine")) {
      return { section: "Admin", title: "Routine", homeHref };
    }
    if (pathname.startsWith("/admin/results")) {
      return { section: "Admin", title: "Results & Tabulation", homeHref };
    }
    if (pathname.startsWith("/admin/promotion")) {
      return { section: "Admin", title: "Class Promotion", homeHref };
    }
    if (pathname.startsWith("/admin/certificates")) {
      return { section: "Admin", title: "Certificates & Board Form", homeHref };
    }
    if (pathname.startsWith("/admin/notices")) {
      return { section: "Admin", title: "Notices", homeHref };
    }
    if (pathname.startsWith("/admin/finance")) {
      return { section: "Admin", title: "Finance", homeHref };
    }
    if (pathname.startsWith("/admin/analytics/attendance")) {
      return { section: "Admin", title: "Attendance Logs", homeHref };
    }
    if (pathname.startsWith("/admin/analytics")) {
      return { section: "Admin", title: "Analytics", homeHref };
    }
    if (pathname.startsWith("/admin/settings")) {
      return { section: "Admin", title: "Settings", homeHref };
    }
    if (pathname === "/messages") {
      return { section: "Admin", title: "Messages", homeHref };
    }
    if (pathname === "/settings") {
      return { section: "Admin", title: "Account Settings", homeHref };
    }
    if (pathname === "/teachers") {
      return { section: "Admin", title: "Faculty Directory", homeHref };
    }
    if (pathname.startsWith("/teachers/")) {
      return { section: "Admin", title: "Faculty Profile", homeHref };
    }
    if (pathname === "/students" || pathname.startsWith("/students/")) {
      return { section: "Admin", title: "Student Directory", homeHref };
    }
    const seg = pathname.split("/").filter(Boolean)[1] || "Overview";
    return {
      section: "Admin",
      title: seg.charAt(0).toUpperCase() + seg.slice(1),
      homeHref,
    };
  }

  if (role === "teacher") {
    const homeHref = "/teacher/dashboard";
    if (pathname === "/teacher" || pathname === "/teacher/dashboard") {
      return { section: "Faculty", title: "Home", homeHref };
    }
    if (pathname.startsWith("/teacher/attendance")) {
      return { section: "Faculty", title: "Attendance", homeHref };
    }
    if (pathname.startsWith("/teacher/grades")) {
      return { section: "Faculty", title: "Gradebook", homeHref };
    }
    if (pathname.startsWith("/teacher/advising")) {
      return { section: "Faculty", title: "Advising Approvals", homeHref };
    }
    if (pathname.startsWith("/teacher/assignments")) {
      return { section: "Faculty", title: "Assignments", homeHref };
    }
    if (pathname.startsWith("/teacher/routine")) {
      return { section: "Faculty", title: "Routine", homeHref };
    }
    if (pathname.startsWith("/teacher/materials")) {
      return { section: "Faculty", title: "Materials", homeHref };
    }
    if (pathname.startsWith("/teacher/notices")) {
      return { section: "Faculty", title: "Notices", homeHref };
    }
    if (pathname.startsWith("/teacher/payroll")) {
      return { section: "Faculty", title: "Payroll & Slips", homeHref: "/teacher/dashboard" };
    }
    if (pathname.startsWith("/teacher/profile")) {
      return { section: "Faculty", title: "Profile", homeHref };
    }
    if (pathname === "/messages") {
      return { section: "Faculty", title: "Messages", homeHref };
    }
    if (pathname === "/settings") {
      return { section: "Faculty", title: "Settings", homeHref };
    }
    if (pathname === "/teachers") {
      return { section: "Faculty", title: "Faculty Directory", homeHref };
    }
    if (pathname.startsWith("/teachers/")) {
      return { section: "Faculty", title: "Faculty Profile", homeHref };
    }
    if (pathname === "/students" || pathname.startsWith("/students/")) {
      return { section: "Faculty", title: "Student Directory", homeHref };
    }
    const segments = pathname.split("/").filter(Boolean);
    const seg = segments.length > 1 ? segments[1] : segments[0] || "Home";
    return {
      section: "Faculty",
      title: seg.charAt(0).toUpperCase() + seg.slice(1),
      homeHref,
    };
  }

  const homeHref = "/dashboard";
  if (pathname === "/dashboard" || pathname === "/student") {
    return { section: "Student", title: "Home", homeHref };
  }
  if (pathname === "/dashboard/progress") {
    return { section: "Student", title: "Progress", homeHref };
  }
  if (pathname === "/payments") {
    return { section: "Student", title: "Payments & Fees", homeHref };
  }
  if (pathname === "/advising") {
    return { section: "Student", title: "Course Advising", homeHref };
  }
  if (pathname === "/assignments") {
    return { section: "Student", title: "Assignments", homeHref };
  }
  if (pathname === "/routine") {
    return { section: "Student", title: "Routine", homeHref };
  }
  if (pathname === "/notices") {
    return { section: "Student", title: "Notices", homeHref };
  }
  if (pathname.startsWith("/notices/")) {
    return { section: "Notices", title: "Notice Detail", homeHref };
  }
  if (pathname === "/students") {
    return { section: "Student", title: "Classmates", homeHref };
  }
  if (pathname === "/teachers") {
    return { section: "Student", title: "Faculty", homeHref };
  }
  if (pathname.startsWith("/teachers/")) {
    return { section: "Faculty", title: "Faculty Profile", homeHref };
  }
  if (pathname === "/materials") {
    return { section: "Student", title: "Materials", homeHref };
  }
  if (pathname === "/messages") {
    return { section: "Student", title: "Messages", homeHref };
  }
  if (pathname === "/profile") {
    return { section: "Account", title: "Profile", homeHref };
  }
  if (pathname === "/settings") {
    return { section: "Account", title: "Settings", homeHref };
  }

  const segments = pathname.split("/").filter(Boolean);
  const last = segments[segments.length - 1] || "Home";
  return {
    section: "Student",
    title: last.charAt(0).toUpperCase() + last.slice(1),
    homeHref,
  };
}

/**
 * Returns true if at least one enabled department/program or subject uses
 * Open or Hybrid credit advising. Used to automatically hide Teacher Advising
 * navigation when the institution is strictly Closed Credit (e.g. School/HSC).
 */
export function hasAnyOpenOrHybridAdvising(
  programs: readonly AcademicProgram[],
  departments: readonly Department[],
  subjects: readonly Subject[],
  isDemoMode = false
): boolean {
  const programPool = programs.length > 0 ? programs : BUILT_IN_ACADEMIC_PROGRAMS;
  const enabledPrograms = programPool.filter((p) => p.is_enabled);
  if (enabledPrograms.length === 0) return false;

  const programMap = new Map(programPool.map((p) => [p.id, p]));
  const fallbackProgram =
    enabledPrograms.find((p) => p.slug === "undergraduate") ?? enabledPrograms[0];

  if (departments.length === 0) {
    return enabledPrograms.some((p) => p.default_credit_mode !== "closed");
  }

  for (const dept of departments) {
    const prog =
      (dept.program_id ? programMap.get(dept.program_id) : undefined) ??
      fallbackProgram;
    if (!prog || !prog.is_enabled) continue;

    const deptSubjects = subjects.filter((s) => s.department_id === dept.id);
    if (
      isDemoMode &&
      deptSubjects.every((s) => !s.credit_mode) &&
      dept.credit_mode !== "closed" &&
      prog.default_credit_mode !== "closed"
    ) {
      return true;
    }

    const state = resolveEffectiveAdvisingState(prog, dept, deptSubjects);
    if (state.advisingEnabled) return true;
  }

  return false;
}

/**
 * Returns true if the teacher's own assigned department/program supports Open or Hybrid
 * credit advising. Admins and Demo Mode fall back to institution-wide check.
 */
export function isTeacherDepartmentAdvisingEnabled(params: {
  currentUser: {
    role?: string | null;
    department_id?: string | null;
    department_name?: string | null;
    program_id?: string | null;
  } | null;
  programs: readonly AcademicProgram[];
  departments: readonly Department[];
  subjects: readonly Subject[];
  isDemoMode?: boolean;
}): boolean {
  const { currentUser, programs, departments, subjects, isDemoMode = false } = params;
  if (isDemoMode || currentUser?.role === "admin") {
    return hasAnyOpenOrHybridAdvising(programs, departments, subjects, isDemoMode);
  }

  const rawDeptId = (currentUser?.department_id || "").trim();
  const rawDeptName = (currentUser?.department_name || "").trim().toLowerCase();
  const dept = departments.find(
    (d) =>
      (rawDeptId && d.id === rawDeptId) ||
      (rawDeptName &&
        (d.code.trim().toLowerCase() === rawDeptName ||
          d.name.trim().toLowerCase() === rawDeptName))
  );

  if (!dept) {
    return hasAnyOpenOrHybridAdvising(programs, departments, subjects, isDemoMode);
  }

  const programPool = programs.length > 0 ? programs : BUILT_IN_ACADEMIC_PROGRAMS;
  const targetProgId = currentUser?.program_id || dept.program_id;
  const prog =
    (targetProgId
      ? programPool.find((p) => p.id === targetProgId || p.slug === targetProgId)
      : undefined) ??
    programPool.find((p) => p.slug === "undergraduate" && p.is_enabled) ??
    programPool.find((p) => p.is_enabled) ??
    null;

  if (prog && !prog.is_enabled) return false;
  const deptSubjects = subjects.filter((s) => s.department_id === dept.id);
  return resolveEffectiveAdvisingState(prog, dept, deptSubjects).advisingEnabled;
}

export interface AdaptiveNavOptions {
  studentAdvisingEnabled?: boolean;
  studentAdvisingLabel?: string;
  studentFacultyLabel?: string;
  teacherAdvisingEnabled?: boolean;
}

/**
 * Adapts desktop or overflow navigation items for the active role's program
 * terminology and Open/Hybrid vs Closed Credit state.
 */
export function adaptPortalNavItems(
  role: PortalRole,
  items: readonly NavItem[],
  options: AdaptiveNavOptions
): NavItem[] {
  if (role === "student") {
    const filtered =
      options.studentAdvisingEnabled === false
        ? items.filter((item) => item.id !== "advising")
        : items;
    return filtered.map((item) => {
      if (item.id === "advising" && options.studentAdvisingLabel) {
        return { ...item, label: options.studentAdvisingLabel };
      }
      if (item.id === "faculty" && options.studentFacultyLabel) {
        return { ...item, label: options.studentFacultyLabel };
      }
      return item;
    });
  }

  if (role === "teacher" && options.teacherAdvisingEnabled === false) {
    return items.filter((item) => item.id !== "advising");
  }

  return [...items];
}
