// @vitest-environment jsdom
import React, { act } from "react";
import { createRoot, type Root } from "react-dom/client";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import type { Profile } from "@/types/admin";

(globalThis as { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT =
  true;

const mockReplace = vi.fn();
const mockPush = vi.fn();
let mockPathname = "/dashboard";

const mockAuthState = {
  currentUser: null as Profile | null,
  isApproved: true,
  isSuspended: false,
  accountStatus: "active" as "pending" | "active" | "rejected" | "suspended",
  isLoaded: true,
  hasExplicitSession: true,
  isDemoMode: false,
  isAdmin: false,
  isPreviewing: false,
  previewProfile: null as Profile | null,
  exitPreview: vi.fn(),
  loginAsFaculty: vi.fn(),
  loginAsAdmin: vi.fn(),
  logout: vi.fn(),
};

vi.mock("next/navigation", () => ({
  useRouter: () => ({ replace: mockReplace, push: mockPush }),
  usePathname: () => mockPathname,
}));

vi.mock("next-themes", () => ({
  useTheme: () => ({ setTheme: vi.fn(), resolvedTheme: "light" }),
}));

vi.mock("@/context/AdminAuthContext", () => ({
  useAdminAuth: () => mockAuthState,
}));

vi.mock("@/components/shell/PortalShell", () => ({
  PortalShell: ({ children }: { children: React.ReactNode }) =>
    React.createElement("div", { "data-testid": "portal-shell" }, children),
}));

vi.mock("@/components/common/PageTransition", () => ({
  PageTransition: ({ children }: { children: React.ReactNode }) =>
    React.createElement("div", { "data-testid": "page-transition" }, children),
}));

vi.mock("@/components/messages/GlobalCallOverlay", () => ({
  GlobalCallOverlay: () => null,
}));

vi.mock("@/components/common/GlobalNoticeToastListener", () => ({
  GlobalNoticeToastListener: () => null,
}));

vi.mock("@/components/ui/Collapse", () => ({
  Collapse: ({ open, children }: { open: boolean; children: React.ReactNode }) =>
    open ? React.createElement("div", null, children) : null,
}));

vi.mock("@/lib/adminSettings", () => ({
  ADMIN_SETTINGS_UPDATED_EVENT: "unicampus:admin-settings-updated",
  hydrateAdminSettingsFromSupabase: vi.fn(async () => ({})),
  isMaintenanceLockdownActive: vi.fn(() => false),
  readAdminSettings: vi.fn(() => ({ maintenanceMode: false, maintenanceReason: "" })),
}));

import { StudentRoleGate } from "@/components/layout/StudentRoleGate";
import { AppShell } from "@/components/layout/AppShell";
import { TeacherRoleGate } from "@/components/teacher/TeacherRoleGate";
import { AdminRoleGate } from "@/components/admin/AdminRoleGate";

function makeProfile(role: "student" | "teacher" | "admin"): Profile {
  return {
    id: `user-${role}`,
    full_name: `Test ${role}`,
    email: `${role}@institution.edu`,
    role,
    department_id: "",
    semester_id: null,
    teacher_code: null,
    student_id: null,
    avatar_url: "",
    is_approved: true,
    account_status: "active",
    created_at: "2026-01-01T00:00:00.000Z",
  };
}

describe("StudentRoleGate & AppShell client gating (F1 & F4)", () => {
  let container: HTMLDivElement;
  let root: Root;

  beforeEach(() => {
    container = document.createElement("div");
    document.body.appendChild(container);
    root = createRoot(container);
    mockReplace.mockReset();
    mockPush.mockReset();
    mockPathname = "/dashboard";
    mockAuthState.currentUser = null;
    mockAuthState.isApproved = true;
    mockAuthState.isSuspended = false;
    mockAuthState.accountStatus = "active";
    mockAuthState.hasExplicitSession = true;
    mockAuthState.isLoaded = true;
    mockAuthState.isDemoMode = false;
    mockAuthState.isAdmin = false;
    mockAuthState.isPreviewing = false;
    mockAuthState.previewProfile = null;
    mockAuthState.loginAsFaculty.mockReset();
    mockAuthState.loginAsAdmin.mockReset();
    mockAuthState.logout.mockReset();
  });

  afterEach(async () => {
    await act(async () => {
      root.unmount();
    });
    container.remove();
  });

  it("redirects teacher on student route to /teacher/dashboard without mounting children", async () => {
    mockAuthState.currentUser = makeProfile("teacher");

    await act(async () => {
      root.render(
        React.createElement(
          StudentRoleGate,
          null,
          React.createElement("div", { "data-testid": "student-content" }, "Student Body")
        )
      );
    });

    expect(mockReplace).toHaveBeenCalledWith("/teacher/dashboard");
    expect(container.querySelector('[data-testid="student-content"]')).toBeNull();
  });

  it("redirects admin on student route to /admin/dashboard without mounting children", async () => {
    mockAuthState.currentUser = makeProfile("admin");

    await act(async () => {
      root.render(
        React.createElement(
          StudentRoleGate,
          null,
          React.createElement("div", { "data-testid": "student-content" }, "Student Body")
        )
      );
    });

    expect(mockReplace).toHaveBeenCalledWith("/admin/dashboard");
    expect(container.querySelector('[data-testid="student-content"]')).toBeNull();
  });

  it("renders children when currentUser is a student", async () => {
    mockAuthState.currentUser = makeProfile("student");

    await act(async () => {
      root.render(
        React.createElement(
          StudentRoleGate,
          null,
          React.createElement("div", { "data-testid": "student-content" }, "Student Body")
        )
      );
    });

    expect(mockReplace).not.toHaveBeenCalled();
    expect(container.querySelector('[data-testid="student-content"]')?.textContent).toBe(
      "Student Body"
    );
  });

  it("renders /auth/callback children directly in AppShell even when unauthenticated in Live Mode (F1)", async () => {
    mockPathname = "/auth/callback";
    mockAuthState.isDemoMode = false;
    mockAuthState.currentUser = null;

    await act(async () => {
      root.render(
        React.createElement(
          AppShell,
          null,
          React.createElement("div", { "data-testid": "oauth-callback" }, "Exchanging Code")
        )
      );
    });

    expect(mockReplace).not.toHaveBeenCalled();
    expect(container.querySelector('[data-testid="portal-shell"]')).toBeNull();
    expect(container.querySelector('[data-testid="oauth-callback"]')?.textContent).toBe(
      "Exchanging Code"
    );
  });

  it("renders rejected state with rejection reason and /register link in TeacherRoleGate", async () => {
    mockPathname = "/teacher/dashboard";
    mockAuthState.currentUser = {
      ...makeProfile("teacher"),
      is_approved: false,
      account_status: "rejected",
      rejection_reason: "Invalid faculty ID card",
    };
    mockAuthState.isApproved = false;
    mockAuthState.accountStatus = "rejected";

    await act(async () => {
      root.render(
        React.createElement(
          TeacherRoleGate,
          null,
          React.createElement("div", { "data-testid": "teacher-body" }, "Teacher Portal")
        )
      );
    });

    expect(container.querySelector('[data-testid="teacher-body"]')).toBeNull();
    expect(container.textContent).toContain("Faculty Application Rejected");
    expect(container.textContent).toContain("Invalid faculty ID card");
    expect(container.querySelector('a[href="/register"]')).not.toBeNull();
  });

  it("enforces approval gate when unapproved or pending admin visits /teacher/* via TeacherRoleGate", async () => {
    mockPathname = "/teacher/grades";
    mockAuthState.currentUser = {
      ...makeProfile("admin"),
      is_approved: false,
      account_status: "pending",
    };
    mockAuthState.isApproved = false;
    mockAuthState.accountStatus = "pending";

    await act(async () => {
      root.render(
        React.createElement(
          TeacherRoleGate,
          null,
          React.createElement("div", { "data-testid": "teacher-body" }, "Teacher Portal")
        )
      );
    });

    expect(container.querySelector('[data-testid="teacher-body"]')).toBeNull();
    expect(container.textContent).toContain("Pending");
  });

  it("renders distinct rejected, suspended, and pending states in AdminRoleGate", async () => {
    mockPathname = "/admin/dashboard";
    mockAuthState.currentUser = {
      ...makeProfile("admin"),
      is_approved: false,
      account_status: "rejected",
      rejection_reason: "Department authorization missing",
    };
    mockAuthState.isApproved = false;
    mockAuthState.accountStatus = "rejected";

    await act(async () => {
      root.render(
        React.createElement(
          AdminRoleGate,
          null,
          React.createElement("div", { "data-testid": "admin-body" }, "Admin Portal")
        )
      );
    });

    expect(container.querySelector('[data-testid="admin-body"]')).toBeNull();
    expect(container.textContent).toContain("Administrative Account Rejected");
    expect(container.textContent).toContain("Department authorization missing");

    mockAuthState.currentUser = {
      ...makeProfile("admin"),
      is_approved: true,
      account_status: "suspended",
    };
    mockAuthState.isApproved = true;
    mockAuthState.isSuspended = true;
    mockAuthState.accountStatus = "suspended";

    await act(async () => {
      root.render(
        React.createElement(
          AdminRoleGate,
          null,
          React.createElement("div", { "data-testid": "admin-body" }, "Admin Portal")
        )
      );
    });

    expect(container.querySelector('[data-testid="admin-body"]')).toBeNull();
    expect(container.textContent).toContain("Suspended");
  });
});
