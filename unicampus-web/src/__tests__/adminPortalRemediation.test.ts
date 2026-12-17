// @vitest-environment jsdom
import React, { act } from "react";
import { createRoot, type Root } from "react-dom/client";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import type { ClassRoutine, Department, Profile, Subject } from "@/types/admin";

(globalThis as { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT =
  true;

const mockUseAdminAuth = vi.fn();
const mockGetProfiles = vi.fn<() => Profile[]>(() => []);
const mockGetDepartments = vi.fn<() => Department[]>(() => []);
const mockGetSubjects = vi.fn<() => Subject[]>(() => []);
const mockGetRoutines = vi.fn<() => ClassRoutine[]>(() => []);

vi.mock("next/navigation", () => ({
  usePathname: () => "/admin/users",
  useRouter: () => ({ push: vi.fn(), replace: vi.fn(), prefetch: vi.fn() }),
}));

vi.mock("next/link", () => ({
  default: ({
    children,
    href,
    ...rest
  }: React.AnchorHTMLAttributes<HTMLAnchorElement> & { href: string }) =>
    React.createElement("a", { href, ...rest }, children),
}));

vi.mock("@/context/AdminAuthContext", () => ({
  useAdminAuth: () => mockUseAdminAuth(),
}));

vi.mock("@/lib/supabase/syncBridge", () => ({
  supabaseSyncBridge: {
    isLive: () => false,
    hydrateFromSupabase: vi.fn(async () => false),
  },
}));

vi.mock("@/lib/services/adminService", () => ({
  PROGRAMS_UPDATED_EVENT: "unicampus:programs-updated",
  adminService: {
    getPrograms: () => [],
    getDepartments: () => mockGetDepartments(),
    getSubjects: () => mockGetSubjects(),
    getSemesters: () => [],
    getProfiles: () => mockGetProfiles(),
    getRoutines: () => mockGetRoutines(),
    getNotices: () => [],
    getDepartmentTermLabels: () => ["1st Semester", "2nd Semester"],
    getDepartmentSemesterCount: () => 8,
    getGradebookPolicies: () => ({}),
    hydrateFromSupabase: vi.fn(async () => false),
  },
}));

vi.mock("@/lib/services/bdEducationService", () => ({
  bdEducationService: {
    hydrateFromSupabase: vi.fn(async () => false),
    getSections: () => [],
    getSwapRequests: () => [],
  },
}));

vi.mock("@/lib/services/advisingService", () => ({
  advisingService: {
    getSubmissions: () => [],
    hydrateFromSupabase: vi.fn(async () => []),
  },
}));

vi.mock("@/lib/services/messagesService", () => ({
  MESSAGES_UPDATED_EVENT: "unicampus:messages-updated",
  messagesService: {
    getThreadsForRole: () => [],
  },
}));

const capturedSideNavProps: Array<{ pendingCount?: number }> = [];
vi.mock("@/components/shell/SideNav", () => ({
  SideNav: (props: { pendingCount?: number }) => {
    capturedSideNavProps.push(props);
    return React.createElement("div", { "data-testid": "sidenav-mock" });
  },
}));

vi.mock("@/components/shell/TopBar", () => ({
  TopBar: () => React.createElement("div", { "data-testid": "topbar-mock" }),
}));

vi.mock("@/components/shell/BottomTabs", () => ({
  BottomTabs: () => React.createElement("div", { "data-testid": "bottomtabs-mock" }),
}));

vi.mock("@/components/shell/MoreSheet", () => ({
  MoreSheet: () => null,
}));

import AdminDepartmentsPage from "@/app/admin/departments/page";
import AdminRoutinePage from "@/app/admin/routine/page";
import { PortalShell } from "@/components/shell/PortalShell";

describe("M1 Admin Portal Remediation Regressions", () => {
  let container: HTMLDivElement;
  let root: Root;

  beforeEach(() => {
    container = document.createElement("div");
    document.body.appendChild(container);
    root = createRoot(container);
    vi.clearAllMocks();
    capturedSideNavProps.length = 0;

    Object.defineProperty(window, "matchMedia", {
      writable: true,
      value: vi.fn().mockImplementation((query: string) => ({
        matches: true,
        media: query,
        onchange: null,
        addListener: vi.fn(),
        removeListener: vi.fn(),
        addEventListener: vi.fn(),
        removeEventListener: vi.fn(),
        dispatchEvent: vi.fn(),
      })),
    });
  });

  afterEach(async () => {
    await act(async () => {
      root.unmount();
    });
    container.remove();
  });

  it("AdminDepartmentsPage fails closed to 0 KPIs when isDeptAdmin has empty/missing department_id", async () => {
    mockUseAdminAuth.mockReturnValue({
      isDeptAdmin: true,
      isDemoMode: false,
      currentUser: {
        id: "adm-unscoped",
        full_name: "Unscoped Dept Admin",
        email: "unscoped@institution.edu",
        role: "admin",
        admin_role: "dept_admin",
        department_id: "",
        semester_id: null,
        teacher_code: null,
        student_id: null,
        avatar_url: "",
        is_approved: true,
        account_status: "active",
        created_at: "2026-01-01T00:00:00.000Z",
      },
    });

    mockGetDepartments.mockReturnValue([
      {
        id: "dept-eee",
        name: "Electrical & Electronic Engineering",
        code: "EEE",
        head_teacher_id: null,
        faculty: "Engineering",
        stats: { students: 7, teachers: 2, courses: 3 },
      },
    ]);

    mockGetProfiles.mockReturnValue(
      Array.from({ length: 7 }, (_, i) => ({
        id: `stu-${i}`,
        full_name: `EEE Student ${i}`,
        email: `stu${i}@eee.edu`,
        role: "student" as const,
        department_id: "dept-eee",
        semester_id: null,
        teacher_code: null,
        student_id: `EEE-${i}`,
        avatar_url: "",
        is_approved: true,
        account_status: "active" as const,
        created_at: "2026-01-01T00:00:00.000Z",
      }))
    );

    mockGetSubjects.mockReturnValue([
      {
        id: "sub-1",
        code: "EEE-101",
        title: "Circuits",
        credit: 3,
        department_id: "dept-eee",
        semester_id: "sem-1",
      },
    ]);

    await act(async () => {
      root.render(React.createElement(AdminDepartmentsPage));
      await Promise.resolve();
      await Promise.resolve();
    });

    const text = container.textContent ?? "";
    expect(text).toContain("Total Enrolled Students0");
    expect(text).toContain("Active Departments0");
    expect(text).not.toContain("Total Enrolled Students7");
  });

  it("AdminRoutinePage renders cleanly when ClassRoutine rows have null room and null subject_code", async () => {
    mockUseAdminAuth.mockReturnValue({
      isDeptAdmin: false,
      isDemoMode: true,
      currentUser: {
        id: "adm-super",
        full_name: "Super Admin",
        email: "super@institution.edu",
        role: "admin",
        admin_role: "super_admin",
        department_id: "",
        semester_id: null,
        teacher_code: null,
        student_id: null,
        avatar_url: "",
        is_approved: true,
        account_status: "active",
        created_at: "2026-01-01T00:00:00.000Z",
      },
    });

    mockGetDepartments.mockReturnValue([
      {
        id: "dept-cse",
        name: "Computer Science & Engineering",
        code: "CSE",
        head_teacher_id: null,
        faculty: "Engineering",
      },
    ]);

    mockGetRoutines.mockReturnValue([
      {
        id: "rtn-null-fields",
        subject_code: null as unknown as string,
        subject_title: "Seminar",
        day_of_week: 0,
        start_time: "08:30 AM",
        end_time: "10:00 AM",
        room: null as unknown as string,
        section: "Section A",
        teacher_name: "Dr. Karim",
        teacher_id: "tea-1",
        department_name: "Computer Science & Engineering",
        semester_name: "1st Semester",
      },
    ]);

    await act(async () => {
      root.render(React.createElement(AdminRoutinePage));
      await Promise.resolve();
      await Promise.resolve();
    });

    expect(container.textContent).toContain("Master Routine & Room Allocation");
  });

  it("PortalShell excludes pending role === 'admin' profiles from dept_admin pendingCount", async () => {
    mockUseAdminAuth.mockReturnValue({
      isDeptAdmin: true,
      effectiveDeptId: "dept-cse",
      isDemoMode: false,
      isPreviewing: false,
      currentUser: {
        id: "adm-cse",
        full_name: "CSE Dept Admin",
        email: "cse.admin@institution.edu",
        role: "admin",
        admin_role: "dept_admin",
        department_id: "dept-cse",
        semester_id: null,
        teacher_code: null,
        student_id: null,
        avatar_url: "",
        is_approved: true,
        account_status: "active",
        created_at: "2026-01-01T00:00:00.000Z",
      },
    });

    mockGetProfiles.mockReturnValue([
      {
        id: "pending-admin-cse",
        full_name: "Pending Admin",
        email: "pending.admin@institution.edu",
        role: "admin",
        admin_role: "dept_admin",
        department_id: "dept-cse",
        semester_id: null,
        teacher_code: null,
        student_id: null,
        avatar_url: "",
        is_approved: false,
        account_status: "pending",
        created_at: "2026-01-01T00:00:00.000Z",
      },
      {
        id: "pending-stu-cse",
        full_name: "Pending Student",
        email: "pending.stu@institution.edu",
        role: "student",
        department_id: "dept-cse",
        semester_id: null,
        teacher_code: null,
        student_id: "CSE-01",
        avatar_url: "",
        is_approved: false,
        account_status: "pending",
        created_at: "2026-01-01T00:00:00.000Z",
      },
    ]);

    await act(async () => {
      const Shell = PortalShell as React.ComponentType<
        Omit<React.ComponentProps<typeof PortalShell>, "children">
      >;
      root.render(
        React.createElement(
          Shell,
          {
            role: "admin",
            onOpenShortcuts: vi.fn(),
            onOpenCommand: vi.fn(),
            isMoreOpen: false,
            onOpenMore: vi.fn(),
            onCloseMore: vi.fn(),
          },
          React.createElement("div", null, "Child")
        )
      );
      await Promise.resolve();
      await Promise.resolve();
    });

    const latestProps = capturedSideNavProps[capturedSideNavProps.length - 1];
    expect(latestProps?.pendingCount).toBe(1);
  });
});
