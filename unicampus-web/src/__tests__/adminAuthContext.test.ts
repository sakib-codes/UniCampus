// @vitest-environment jsdom
import React, { act } from "react";
import { createRoot, type Root } from "react-dom/client";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import type { Profile } from "@/types/admin";

(globalThis as { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT =
  true;

const mockIsLive = vi.fn(() => false);
const mockGetCurrentSessionProfile = vi.fn<() => Promise<Profile | null>>(
  async () => null
);
const mockSignOut = vi.fn(async () => {});

vi.mock("@/lib/supabase/syncBridge", async () => {
  const actual = await vi.importActual<typeof import("@/lib/supabase/syncBridge")>(
    "@/lib/supabase/syncBridge"
  );
  return {
    ...actual,
    supabaseSyncBridge: {
      ...actual.supabaseSyncBridge,
      isLive: () => mockIsLive(),
      getCurrentSessionProfile: () => mockGetCurrentSessionProfile(),
      signOut: () => mockSignOut(),
    },
  };
});

vi.mock("@/lib/services/adminService", () => ({
  adminService: {
    getProfiles: vi.fn(() => []),
    hydrateFromSupabase: vi.fn(async () => false),
    subscribeRealtime: vi.fn(),
    disconnectRealtime: vi.fn(),
    clearSessionCache: vi.fn(),
  },
}));

vi.mock("@/lib/systemNotifications", () => ({
  notifySystem: vi.fn(),
}));

import {
  AdminAuthProvider,
  buildSandboxProfile,
  useAdminAuth,
} from "@/context/AdminAuthContext";
import { ROLE_PREVIEW_COOKIE_NAME } from "@/lib/routeAccess";

type AuthCtxValue = ReturnType<typeof useAdminAuth>;

function makeLiveProfile(
  overrides: Partial<Profile> & { id: string; role: Profile["role"] }
): Profile {
  const { id, role, ...rest } = overrides;
  return {
    id,
    full_name: `Test ${role}`,
    email: `${id}@institution.edu`,
    role,
    department_id: "dept-cse",
    semester_id: null,
    teacher_code: role === "teacher" ? `FAC-${id}` : null,
    student_id: role === "student" ? `STU-${id}` : null,
    avatar_url: "",
    is_approved: true,
    account_status: "active",
    created_at: "2026-01-01T00:00:00.000Z",
    ...rest,
  };
}

describe("AdminAuthContext (F2)", () => {
  let container: HTMLDivElement;
  let root: Root;
  let latestAuth: AuthCtxValue | null = null;

  function Consumer() {
    latestAuth = useAdminAuth();
    return null;
  }

  async function mountProvider() {
    await act(async () => {
      root.render(
        React.createElement(
          AdminAuthProvider,
          null,
          React.createElement(Consumer)
        )
      );
      await Promise.resolve();
      await Promise.resolve();
    });
  }

  beforeEach(() => {
    localStorage.clear();
    sessionStorage.clear();
    document.cookie = `${ROLE_PREVIEW_COOKIE_NAME}=; path=/; max-age=0; SameSite=Lax`;
    container = document.createElement("div");
    document.body.appendChild(container);
    root = createRoot(container);
    latestAuth = null;
    mockIsLive.mockReturnValue(false);
    mockGetCurrentSessionProfile.mockResolvedValue(null);
    mockSignOut.mockResolvedValue();
  });

  afterEach(async () => {
    await act(async () => {
      root.unmount();
    });
    container.remove();
  });

  it("buildSandboxProfile constructs complete zero-PII profiles without undefined", () => {
    const student = buildSandboxProfile("student");
    expect(student.role).toBe("student");
    expect(student.id).toBeTruthy();
    expect(student.full_name).toBe("Demo Student");
    expect(student.is_approved).toBe(true);
    expect(student.account_status).toBe("active");

    const pendingAdmin = buildSandboxProfile("admin", { approved: false });
    expect(pendingAdmin.role).toBe("admin");
    expect(pendingAdmin.admin_role).toBe("super_admin");
    expect(pendingAdmin.is_approved).toBe(false);
    expect(pendingAdmin.account_status).toBe("pending");

    const deptAdmin = buildSandboxProfile("admin", {
      approved: true,
      adminRole: "dept_admin",
      deptId: "dept-eee",
    });
    expect(deptAdmin.role).toBe("admin");
    expect(deptAdmin.admin_role).toBe("dept_admin");
    expect(deptAdmin.department_id).toBe("dept-eee");
    expect(deptAdmin.email).toBe("eee.admin@institution.edu");
  });

  it("initializes Demo Mode with valid student profile and switches roles cleanly", async () => {
    await mountProvider();
    expect(latestAuth?.isDemoMode).toBe(true);
    expect(latestAuth?.isLoaded).toBe(true);
    expect(latestAuth?.currentUser).not.toBeNull();
    expect(latestAuth?.currentUser?.role).toBe("student");
    expect(latestAuth?.currentUser?.full_name).toBe("Demo Student");

    await act(async () => {
      latestAuth?.switchUserRole("teacher", true);
    });
    expect(latestAuth?.currentUser?.role).toBe("teacher");
    expect(latestAuth?.isApproved).toBe(true);
    expect(latestAuth?.accountStatus).toBe("active");
    expect(latestAuth?.hasExplicitSession).toBe(true);

    await act(async () => {
      latestAuth?.switchUserRole("admin", false);
    });
    expect(latestAuth?.currentUser?.role).toBe("admin");
    expect(latestAuth?.isAdmin).toBe(true);
    expect(latestAuth?.isSuperAdmin).toBe(true);
    expect(latestAuth?.isApproved).toBe(false);
    expect(latestAuth?.accountStatus).toBe("pending");

    await act(async () => {
      latestAuth?.switchUserRole("admin", true, "dept_admin", "dept-bba");
    });
    expect(latestAuth?.isDeptAdmin).toBe(true);
    expect(latestAuth?.adminDepartmentId).toBe("dept-bba");
    expect(latestAuth?.effectiveDeptId).toBe("dept-bba");

    await act(async () => {
      latestAuth?.loginAsFaculty();
    });
    expect(latestAuth?.currentUser?.role).toBe("teacher");
    expect(latestAuth?.hasExplicitSession).toBe(true);

    await act(async () => {
      latestAuth?.loginAsAdmin();
    });
    expect(latestAuth?.currentUser?.role).toBe("admin");
    expect(latestAuth?.activeScopeDeptId).toBe("all");

    await act(async () => {
      latestAuth?.loginAsDeptAdmin("");
    });
    expect(latestAuth?.currentUser?.role).toBe("admin");
    expect(latestAuth?.isSuperAdmin).toBe(true);
    expect(latestAuth?.isDeptAdmin).toBe(false);
    expect(latestAuth?.effectiveDeptId).toBe("all");
  });

  it("clears active role preview when calling loginAs* or switchUserRole in Demo Mode", async () => {
    await mountProvider();

    await act(async () => {
      latestAuth?.loginAsAdmin();
    });
    await act(async () => {
      latestAuth?.startPreviewAs(buildSandboxProfile("student"));
    });
    expect(latestAuth?.isPreviewing).toBe(true);
    expect(latestAuth?.currentUser?.role).toBe("student");
    expect(sessionStorage.getItem("unicampus_role_preview_profile")).not.toBeNull();
    expect(document.cookie).toContain(`${ROLE_PREVIEW_COOKIE_NAME}=student`);

    await act(async () => {
      latestAuth?.loginAsFaculty();
    });
    expect(latestAuth?.currentUser?.role).toBe("teacher");
    expect(latestAuth?.isPreviewing).toBe(false);
    expect(latestAuth?.previewProfile).toBeNull();
    expect(sessionStorage.getItem("unicampus_role_preview_profile")).toBeNull();
    expect(document.cookie).not.toContain(`${ROLE_PREVIEW_COOKIE_NAME}=student`);

    await act(async () => {
      latestAuth?.loginAsAdmin();
    });
    await act(async () => {
      latestAuth?.startPreviewAs(buildSandboxProfile("student"));
    });
    expect(latestAuth?.isPreviewing).toBe(true);

    await act(async () => {
      latestAuth?.switchUserRole("teacher", true);
    });
    expect(latestAuth?.currentUser?.role).toBe("teacher");
    expect(latestAuth?.isPreviewing).toBe(false);
    expect(sessionStorage.getItem("unicampus_role_preview_profile")).toBeNull();
  });

  it("purges corrupted { is_approved: true } localStorage profile automatically", async () => {
    localStorage.setItem("unicampus_auth_schema_version", "v4-sandbox");
    localStorage.setItem(
      "unicampus_auth_current_user",
      JSON.stringify({ is_approved: true })
    );

    await mountProvider();

    expect(latestAuth?.currentUser?.role).toBe("student");
    expect(latestAuth?.currentUser?.id).toBe("sandbox-student");
    expect(latestAuth?.hasExplicitSession).toBe(false);
    expect(localStorage.getItem("unicampus_auth_current_user")).toBeNull();
  });

  it("rejects stale previewProfile when Live Mode session is null or non-admin, and honors preview only for verified Live admins", async () => {
    mockIsLive.mockReturnValue(true);
    mockGetCurrentSessionProfile.mockResolvedValue(null);
    sessionStorage.setItem(
      "unicampus_role_preview_profile",
      JSON.stringify(buildSandboxProfile("student"))
    );
    document.cookie = `${ROLE_PREVIEW_COOKIE_NAME}=student; path=/; SameSite=Lax`;

    await mountProvider();
    expect(latestAuth?.isDemoMode).toBe(false);
    expect(latestAuth?.currentUser).toBeNull();
    expect(latestAuth?.isPreviewing).toBe(false);
    expect(latestAuth?.previewProfile).toBeNull();
    expect(sessionStorage.getItem("unicampus_role_preview_profile")).toBeNull();
    expect(document.cookie).not.toContain(`${ROLE_PREVIEW_COOKIE_NAME}=student`);

    // switchUserRole / loginAs* / unauthenticated startPreviewAs must be no-ops in Live Mode
    await act(async () => {
      latestAuth?.switchUserRole("admin", true);
      latestAuth?.loginAsAdmin();
      latestAuth?.startPreviewAs(buildSandboxProfile("admin"));
    });
    expect(latestAuth?.currentUser).toBeNull();
    expect(latestAuth?.isAdmin).toBe(false);
    expect(latestAuth?.isPreviewing).toBe(false);

    // Unmount and remount as verified Live student with forged admin preview in sessionStorage
    await act(async () => {
      root.unmount();
    });
    root = createRoot(container);

    const liveStudent: Profile = {
      id: "live-student-1",
      full_name: "Live Student",
      email: "live.student@institution.edu",
      role: "student",
      department_id: "dept-bba",
      semester_id: "sem-1",
      teacher_code: null,
      student_id: "STU-101",
      avatar_url: "",
      is_approved: true,
      account_status: "active",
      created_at: "2026-01-01T00:00:00.000Z",
    };
    mockGetCurrentSessionProfile.mockResolvedValue(liveStudent);
    sessionStorage.setItem(
      "unicampus_role_preview_profile",
      JSON.stringify(buildSandboxProfile("admin"))
    );
    document.cookie = `${ROLE_PREVIEW_COOKIE_NAME}=admin; path=/; SameSite=Lax`;

    await mountProvider();
    expect(latestAuth?.currentUser?.role).toBe("student");
    expect(latestAuth?.currentUser?.id).toBe("live-student-1");
    expect(latestAuth?.isPreviewing).toBe(false);
    expect(sessionStorage.getItem("unicampus_role_preview_profile")).toBeNull();
    expect(document.cookie).not.toContain(`${ROLE_PREVIEW_COOKIE_NAME}=admin`);

    // Non-admin Live user calling startPreviewAs must be ignored
    await act(async () => {
      latestAuth?.startPreviewAs(buildSandboxProfile("admin"));
    });
    expect(latestAuth?.isPreviewing).toBe(false);
    expect(latestAuth?.currentUser?.role).toBe("student");

    // Unmount and remount as verified Live admin with stored student preview
    await act(async () => {
      root.unmount();
    });
    root = createRoot(container);

    const liveAdmin: Profile = {
      id: "live-admin-1",
      full_name: "Live Admin",
      email: "live.admin@institution.edu",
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
    };
    mockGetCurrentSessionProfile.mockResolvedValue(liveAdmin);
    sessionStorage.setItem(
      "unicampus_role_preview_profile",
      JSON.stringify(buildSandboxProfile("student"))
    );

    await mountProvider();
    expect(latestAuth?.isPreviewing).toBe(true);
    expect(latestAuth?.currentUser?.role).toBe("student");
    expect(document.cookie).toContain(`${ROLE_PREVIEW_COOKIE_NAME}=student`);

    await act(async () => {
      latestAuth?.loginWithSupabaseProfile(liveAdmin);
    });
    expect(latestAuth?.isPreviewing).toBe(false);
    expect(latestAuth?.previewProfile).toBeNull();
    expect(latestAuth?.currentUser?.id).toBe("live-admin-1");

    const previewStudent = buildSandboxProfile("student");
    await act(async () => {
      latestAuth?.startPreviewAs(previewStudent);
    });
    expect(latestAuth?.isPreviewing).toBe(true);
    expect(document.cookie).toContain(`${ROLE_PREVIEW_COOKIE_NAME}=student`);

    await act(async () => {
      latestAuth?.exitPreview();
    });
    expect(latestAuth?.isPreviewing).toBe(false);
    expect(document.cookie).not.toContain(`${ROLE_PREVIEW_COOKIE_NAME}=student`);
  });

  it("enforces canManageUser across super_admin, dept_admin, and missing department_id", async () => {
    const superAdmin = makeLiveProfile({
      id: "super-1",
      role: "admin",
      admin_role: "super_admin",
      department_id: "",
    });
    const deptAdminEee = makeLiveProfile({
      id: "dept-admin-eee",
      role: "admin",
      admin_role: "dept_admin",
      department_id: "dept-eee",
    });
    const deptAdminNoDept = makeLiveProfile({
      id: "dept-admin-empty",
      role: "admin",
      admin_role: "dept_admin",
      department_id: "",
    });
    const eeeStudent = makeLiveProfile({
      id: "stu-eee",
      role: "student",
      department_id: "dept-eee",
    });
    const cseTeacher = makeLiveProfile({
      id: "tea-cse",
      role: "teacher",
      department_id: "dept-cse",
    });
    const otherAdminEee = makeLiveProfile({
      id: "adm-eee",
      role: "admin",
      admin_role: "dept_admin",
      department_id: "dept-eee",
    });

    await mountProvider();

    await act(async () => {
      latestAuth?.loginWithSupabaseProfile(superAdmin);
    });
    expect(latestAuth?.canManageUser(eeeStudent)).toBe(true);
    expect(latestAuth?.canManageUser(cseTeacher)).toBe(true);
    expect(latestAuth?.canManageUser(otherAdminEee)).toBe(true);

    await act(async () => {
      latestAuth?.loginWithSupabaseProfile(deptAdminEee);
    });
    expect(latestAuth?.canManageUser(eeeStudent)).toBe(true);
    expect(latestAuth?.canManageUser(cseTeacher)).toBe(false);
    expect(latestAuth?.canManageUser(otherAdminEee)).toBe(false);

    await act(async () => {
      latestAuth?.loginWithSupabaseProfile(deptAdminNoDept);
    });
    expect(latestAuth?.canManageUser(eeeStudent)).toBe(false);
    expect(latestAuth?.canManageUser(cseTeacher)).toBe(false);

    // Regression: empty department_id on both dept_admin and target must fail closed
    const targetNoDept = makeLiveProfile({
      id: "stu-empty-dept",
      role: "student",
      department_id: "",
    });
    expect(latestAuth?.canManageUser(targetNoDept)).toBe(false);

    // Regression: unapproved or suspended super_admin / dept_admin must fail closed
    const unapprovedSuperAdmin = makeLiveProfile({
      id: "super-unapproved",
      role: "admin",
      admin_role: "super_admin",
      department_id: "",
      is_approved: false,
      account_status: "pending",
    });
    await act(async () => {
      latestAuth?.loginWithSupabaseProfile(unapprovedSuperAdmin);
    });
    expect(latestAuth?.canManageUser(eeeStudent)).toBe(false);

    const suspendedSuperAdmin = makeLiveProfile({
      id: "super-suspended",
      role: "admin",
      admin_role: "super_admin",
      department_id: "",
      is_approved: true,
      account_status: "suspended",
    });
    await act(async () => {
      latestAuth?.loginWithSupabaseProfile(suspendedSuperAdmin);
    });
    expect(latestAuth?.canManageUser(eeeStudent)).toBe(false);

    const suspendedDeptAdmin = makeLiveProfile({
      id: "dept-suspended",
      role: "admin",
      admin_role: "dept_admin",
      department_id: "dept-eee",
      is_approved: true,
      account_status: "suspended",
    });
    await act(async () => {
      latestAuth?.loginWithSupabaseProfile(suspendedDeptAdmin);
    });
    expect(latestAuth?.canManageUser(eeeStudent)).toBe(false);
  });

  it("keeps loginWithSupabaseProfile referentially stable across state updates", async () => {
    await mountProvider();
    const initialFn = latestAuth?.loginWithSupabaseProfile;
    expect(typeof initialFn).toBe("function");

    const teacherProfile = makeLiveProfile({
      id: "teacher-stable-1",
      role: "teacher",
      department_id: "dept-cse",
      is_approved: true,
      account_status: "active",
    });

    await act(async () => {
      latestAuth?.loginWithSupabaseProfile(teacherProfile);
    });
    expect(latestAuth?.currentUser?.id).toBe("teacher-stable-1");
    expect(latestAuth?.loginWithSupabaseProfile).toBe(initialFn);
  });
});
