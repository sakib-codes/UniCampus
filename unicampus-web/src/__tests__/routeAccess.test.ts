import { describe, expect, it } from "vitest";
import {
  isPublicAuthRoute,
  isSharedPortalRoute,
  isStudentOnlyRoute,
  normalizePathname,
  resolveCrossRoleRedirect,
  resolveLoginPortalFromRoleParam,
  evaluateAdminApiAccess,
  canAdminResetTargetPassword,
} from "@/lib/routeAccess";

describe("routeAccess", () => {
  describe("normalizePathname", () => {
    it("normalizes trailing slashes, queries, and empty inputs", () => {
      expect(normalizePathname("/")).toBe("/");
      expect(normalizePathname("/auth/callback/")).toBe("/auth/callback");
      expect(normalizePathname("/auth/callback?code=abc#hash")).toBe("/auth/callback");
      expect(normalizePathname("/teachers/42///")).toBe("/teachers/42");
      expect(normalizePathname(null)).toBe("");
      expect(normalizePathname("")).toBe("");
    });
  });

  describe("isPublicAuthRoute (F1)", () => {
    it("recognizes /auth/callback and all 7 public/auth routes", () => {
      const publicRoutes = [
        "/",
        "/splash",
        "/login",
        "/register",
        "/forgot-password",
        "/guardian",
        "/auth/callback",
        "/auth/callback/",
        "/auth/callback?code=pkce-123",
      ];

      for (const route of publicRoutes) {
        expect(isPublicAuthRoute(route)).toBe(true);
        expect(isStudentOnlyRoute(route)).toBe(false);
        expect(resolveCrossRoleRedirect(route, null)).toBeNull();
        expect(resolveCrossRoleRedirect(route, "teacher")).toBeNull();
        expect(resolveCrossRoleRedirect(route, "admin")).toBeNull();
      }
    });

    it("does not mark portal routes as public", () => {
      expect(isPublicAuthRoute("/dashboard")).toBe(false);
      expect(isPublicAuthRoute("/admin/dashboard")).toBe(false);
      expect(isPublicAuthRoute("/teacher/dashboard")).toBe(false);
      expect(isPublicAuthRoute("/messages")).toBe(false);
    });
  });

  describe("isSharedPortalRoute & resolveCrossRoleRedirect (F4)", () => {
    const sharedRoutes = [
      "/messages",
      "/messages/thread-1",
      "/settings",
      "/settings/security",
      "/teachers",
      "/teachers/1",
      "/teachers/abc/",
      "/students",
      "/students/stu-1",
    ];

    it("allows all 3 roles on shared routes without redirecting", () => {
      for (const route of sharedRoutes) {
        expect(isSharedPortalRoute(route)).toBe(true);
        expect(isStudentOnlyRoute(route)).toBe(false);
        expect(resolveCrossRoleRedirect(route, "student")).toBeNull();
        expect(resolveCrossRoleRedirect(route, "teacher")).toBeNull();
        expect(resolveCrossRoleRedirect(route, "admin")).toBeNull();
      }
    });

    const studentOnlyRoutes = [
      "/student",
      "/dashboard",
      "/dashboard/progress",
      "/profile",
      "/routine",
      "/notices",
      "/notices/not-1",
      "/materials",
      "/payments",
      "/advising",
      "/assignments",
    ];

    it("redirects teacher and non-previewing admin away from student-only routes", () => {
      for (const route of studentOnlyRoutes) {
        expect(isStudentOnlyRoute(route)).toBe(true);
        expect(resolveCrossRoleRedirect(route, "student")).toBeNull();
        expect(resolveCrossRoleRedirect(route, "teacher")).toBe("/teacher/dashboard");
        expect(resolveCrossRoleRedirect(route, "admin")).toBe("/admin/dashboard");
        expect(
          resolveCrossRoleRedirect(route, "admin", { isPreviewingStudent: true })
        ).toBeNull();
      }
    });

    it("enforces admin and teacher portal boundaries", () => {
      expect(resolveCrossRoleRedirect("/admin", "student")).toBe("/dashboard");
      expect(resolveCrossRoleRedirect("/admin/users", "teacher")).toBe("/teacher/dashboard");
      expect(resolveCrossRoleRedirect("/admin/users", "admin")).toBeNull();

      expect(resolveCrossRoleRedirect("/teacher", "student")).toBe("/dashboard");
      expect(resolveCrossRoleRedirect("/teacher/grades", "student")).toBe("/dashboard");
      expect(resolveCrossRoleRedirect("/teacher/grades", "teacher")).toBeNull();
      expect(resolveCrossRoleRedirect("/teacher/grades", "admin")).toBeNull();
    });
  });

  describe("resolveLoginPortalFromRoleParam (F10)", () => {
    it("maps ?role= query params to login portal tabs", () => {
      expect(resolveLoginPortalFromRoleParam("student")).toBe("student");
      expect(resolveLoginPortalFromRoleParam("teacher")).toBe("faculty");
      expect(resolveLoginPortalFromRoleParam("faculty")).toBe("faculty");
      expect(resolveLoginPortalFromRoleParam("ADMIN")).toBe("admin");
      expect(resolveLoginPortalFromRoleParam("unknown")).toBeNull();
      expect(resolveLoginPortalFromRoleParam(null)).toBeNull();
    });
  });

  describe("evaluateAdminApiAccess & canAdminResetTargetPassword", () => {
    it("rejects non-admin, unapproved, suspended, rejected, or pending callers", () => {
      expect(evaluateAdminApiAccess(null).allowed).toBe(false);
      expect(
        evaluateAdminApiAccess({
          role: "teacher",
          is_approved: true,
          is_suspended: false,
          account_status: "active",
        }).allowed
      ).toBe(false);
      expect(
        evaluateAdminApiAccess({
          role: "admin",
          is_approved: false,
          is_suspended: false,
          account_status: "active",
        }).allowed
      ).toBe(false);
      expect(
        evaluateAdminApiAccess({
          role: "admin",
          is_approved: true,
          is_suspended: true,
          account_status: "active",
        }).allowed
      ).toBe(false);
      expect(
        evaluateAdminApiAccess({
          role: "admin",
          is_approved: true,
          is_suspended: false,
          account_status: "rejected",
        }).allowed
      ).toBe(false);
    });

    it("enforces super_admin requirement when requireSuperAdmin is set", () => {
      const deptAdmin = {
        role: "admin",
        admin_role: "dept_admin",
        department_id: "dept-cse",
        is_approved: true,
        is_suspended: false,
        account_status: "active",
      };
      const superAdmin = {
        role: "admin",
        admin_role: "super_admin",
        department_id: null,
        is_approved: true,
        is_suspended: false,
        account_status: "active",
      };
      expect(evaluateAdminApiAccess(deptAdmin, { requireSuperAdmin: true }).allowed).toBe(false);
      expect(evaluateAdminApiAccess(superAdmin, { requireSuperAdmin: true }).allowed).toBe(true);
    });

    it("scopes password reset permissions for dept_admin and allows super_admin", () => {
      const deptAdmin = {
        role: "admin",
        admin_role: "dept_admin",
        department_id: "dept-cse",
        is_approved: true,
        is_suspended: false,
        account_status: "active",
      };
      const deptAdminNoDept = { ...deptAdmin, department_id: null };
      const superAdmin = { ...deptAdmin, admin_role: "super_admin", department_id: null };

      expect(
        canAdminResetTargetPassword(deptAdmin, {
          role: "student",
          department_id: "dept-cse",
        }).allowed
      ).toBe(true);
      expect(
        canAdminResetTargetPassword(deptAdmin, {
          role: "teacher",
          department_id: "dept-eee",
        }).allowed
      ).toBe(false);
      expect(
        canAdminResetTargetPassword(deptAdmin, {
          role: "admin",
          department_id: "dept-cse",
        }).allowed
      ).toBe(false);
      expect(
        canAdminResetTargetPassword(deptAdminNoDept, {
          role: "student",
          department_id: "dept-cse",
        }).allowed
      ).toBe(false);
      expect(canAdminResetTargetPassword(deptAdmin, null).allowed).toBe(false);
      expect(
        canAdminResetTargetPassword(superAdmin, {
          role: "admin",
          department_id: "dept-eee",
        }).allowed
      ).toBe(true);
    });
  });
});
