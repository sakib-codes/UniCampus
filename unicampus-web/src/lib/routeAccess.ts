import type { PortalRole } from "@/lib/navigation";

export const ROLE_PREVIEW_COOKIE_NAME = "unicampus_role_preview";

const PUBLIC_AUTH_ROUTES = new Set([
  "/",
  "/splash",
  "/login",
  "/register",
  "/forgot-password",
  "/guardian",
  "/auth/callback",
  "/privacy",
  "/terms",
]);

const SHARED_PORTAL_PREFIXES = ["/messages", "/settings", "/teachers", "/students"] as const;

const STUDENT_ONLY_PREFIXES = [
  "/student",
  "/dashboard",
  "/profile",
  "/routine",
  "/notices",
  "/materials",
  "/payments",
  "/advising",
  "/assignments",
] as const;

export function normalizePathname(pathname: string | null | undefined): string {
  if (!pathname) return "";
  const withoutQueryOrHash = pathname.split(/[?#]/)[0]?.trim() ?? "";
  if (!withoutQueryOrHash) return "";
  if (withoutQueryOrHash === "/") return "/";
  const stripped = withoutQueryOrHash.replace(/\/+$/, "");
  return stripped || "/";
}

function matchesPrefix(normalizedPath: string, prefix: string): boolean {
  return (
    normalizedPath === prefix || normalizedPath.startsWith(`${prefix}/`)
  );
}

export function isPublicAuthRoute(pathname: string | null | undefined): boolean {
  const normalized = normalizePathname(pathname);
  if (!normalized) return false;
  if (PUBLIC_AUTH_ROUTES.has(normalized)) return true;
  return normalized.startsWith("/auth/");
}

export function isSharedPortalRoute(
  pathname: string | null | undefined
): boolean {
  const normalized = normalizePathname(pathname);
  if (!normalized) return false;
  return SHARED_PORTAL_PREFIXES.some((prefix) =>
    matchesPrefix(normalized, prefix)
  );
}

export function isStudentOnlyRoute(
  pathname: string | null | undefined
): boolean {
  const normalized = normalizePathname(pathname);
  if (!normalized) return false;
  return STUDENT_ONLY_PREFIXES.some((prefix) =>
    matchesPrefix(normalized, prefix)
  );
}

export function resolveCrossRoleRedirect(
  pathname: string | null | undefined,
  role: PortalRole | string | null | undefined,
  options?: { isPreviewingStudent?: boolean }
): string | null {
  const normalized = normalizePathname(pathname);
  if (!normalized || !role) return null;
  if (isPublicAuthRoute(normalized) || isSharedPortalRoute(normalized)) {
    return null;
  }

  if (matchesPrefix(normalized, "/admin") && role !== "admin") {
    return role === "teacher" ? "/teacher/dashboard" : "/dashboard";
  }

  if (matchesPrefix(normalized, "/teacher") && role === "student") {
    return "/dashboard";
  }

  if (isStudentOnlyRoute(normalized)) {
    if (role === "teacher") {
      return "/teacher/dashboard";
    }
    if (role === "admin" && !options?.isPreviewingStudent) {
      return "/admin/dashboard";
    }
  }

  return null;
}

export function resolveLoginPortalFromRoleParam(
  roleParam: string | null | undefined
): "student" | "faculty" | "admin" | null {
  if (!roleParam) return null;
  const normalized = roleParam.trim().toLowerCase();
  if (normalized === "student") return "student";
  if (normalized === "teacher" || normalized === "faculty") return "faculty";
  if (normalized === "admin") return "admin";
  return null;
}

export interface AdminApiCallerProfile {
  role?: string | null;
  admin_role?: string | null;
  department_id?: string | null;
  is_approved?: boolean | null;
  is_suspended?: boolean | null;
  account_status?: string | null;
}

export interface AdminApiTargetProfile {
  role?: string | null;
  department_id?: string | null;
}

export interface AdminApiAuthDecision {
  allowed: boolean;
  status: 200 | 403;
  error?: string;
}

export function evaluateAdminApiAccess(
  caller: AdminApiCallerProfile | null | undefined,
  options?: { requireSuperAdmin?: boolean; forbiddenMessage?: string }
): AdminApiAuthDecision {
  if (
    !caller ||
    caller.role !== "admin" ||
    caller.is_approved !== true ||
    caller.is_suspended === true ||
    caller.account_status !== "active"
  ) {
    return {
      allowed: false,
      status: 403,
      error:
        options?.forbiddenMessage ||
        "Only active, approved administrators can perform this action.",
    };
  }

  if (
    options?.requireSuperAdmin &&
    (caller.admin_role === "dept_admin" ||
      (caller.admin_role != null &&
        caller.admin_role !== "" &&
        caller.admin_role !== "super_admin"))
  ) {
    return {
      allowed: false,
      status: 403,
      error:
        options?.forbiddenMessage ||
        "Only central super administrators can perform this action.",
    };
  }

  return { allowed: true, status: 200 };
}

export function canAdminResetTargetPassword(
  caller: AdminApiCallerProfile | null | undefined,
  target: AdminApiTargetProfile | null | undefined
): AdminApiAuthDecision {
  const baseAccess = evaluateAdminApiAccess(caller, {
    forbiddenMessage:
      "Only active, approved administrators can set temporary passwords for user accounts.",
  });
  if (!baseAccess.allowed || !caller) {
    return baseAccess;
  }

  if (caller.admin_role === "dept_admin") {
    if (
      !caller.department_id ||
      !target ||
      target.role === "admin" ||
      target.department_id !== caller.department_id
    ) {
      return {
        allowed: false,
        status: 403,
        error:
          "Department administrators can only reset passwords for non-admin users in their own department.",
      };
    }
  }

  return { allowed: true, status: 200 };
}
