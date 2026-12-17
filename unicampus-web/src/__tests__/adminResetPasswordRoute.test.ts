import { beforeEach, describe, expect, it, vi } from "vitest";
import { NextRequest } from "next/server";

const mockGetUser = vi.fn();
const mockGetUserById = vi.fn();
const mockListUsers = vi.fn();
const mockUpdateUserById = vi.fn();

interface MockProfileRow {
  id: string;
  role?: string | null;
  admin_role?: string | null;
  department_id?: string | null;
  email?: string | null;
  is_approved?: boolean | null;
  is_suspended?: boolean | null;
  account_status?: string | null;
}

const profileRows = new Map<string, MockProfileRow>();

const mockFrom = vi.fn(() => ({
  select: () => ({
    eq: (col: string, value: string) => ({
      maybeSingle: vi.fn(async () => {
        if (col === "id") {
          return { data: profileRows.get(value) ?? null, error: null };
        }
        if (col === "email") {
          const match = Array.from(profileRows.values()).find(
            (p) => (p.email ?? "").trim().toLowerCase() === value.trim().toLowerCase()
          );
          return { data: match ?? null, error: null };
        }
        return { data: null, error: null };
      }),
    }),
  }),
}));

vi.mock("@/lib/supabase/client", () => ({
  getSupabaseServerClient: () => ({
    auth: {
      getUser: mockGetUser,
      admin: {
        getUserById: mockGetUserById,
        listUsers: mockListUsers,
        updateUserById: mockUpdateUserById,
      },
    },
    from: mockFrom,
  }),
}));

import { POST } from "@/app/api/admin/users/reset-password/route";

const CALLER_ID = "11111111-1111-4111-8111-111111111111";
const DEPT_STUDENT_UUID = "22222222-2222-4222-8222-222222222222";
const SUPER_ADMIN_AUTH_ID = "33333333-3333-4333-8333-333333333333";

function makeRequest(body: Record<string, unknown>, ipSuffix = "1") {
  return new NextRequest("http://localhost:3000/api/admin/users/reset-password", {
    method: "POST",
    headers: {
      "content-type": "application/json",
      authorization: "Bearer test-admin-jwt",
      "x-forwarded-for": `198.51.100.${ipSuffix}`,
    },
    body: JSON.stringify(body),
  });
}

describe("POST /api/admin/users/reset-password RBAC identity-binding", () => {
  beforeEach(() => {
    process.env.SUPABASE_SERVICE_ROLE_KEY = "test-service-role-key";
    profileRows.clear();
    vi.clearAllMocks();

    profileRows.set(CALLER_ID, {
      id: CALLER_ID,
      role: "admin",
      admin_role: "dept_admin",
      department_id: "dept-cse",
      email: "cse.admin@unicampus.edu",
      is_approved: true,
      is_suspended: false,
      account_status: "active",
    });

    profileRows.set(DEPT_STUDENT_UUID, {
      id: DEPT_STUDENT_UUID,
      role: "student",
      department_id: "dept-cse",
      email: "cse.student@unicampus.edu",
    });

    profileRows.set(SUPER_ADMIN_AUTH_ID, {
      id: SUPER_ADMIN_AUTH_ID,
      role: "admin",
      admin_role: "super_admin",
      department_id: null,
      email: "superadmin@unicampus.edu",
    });

    mockGetUser.mockResolvedValue({
      data: { user: { id: CALLER_ID, email: "cse.admin@unicampus.edu" } },
      error: null,
    });
    mockUpdateUserById.mockResolvedValue({ error: null });
  });

  it("blocks dept_admin identity-confusion attack ({ userId: deptStudentUuid, email: superAdminEmail }) when student UUID is absent from auth.users", async () => {
    mockGetUserById.mockResolvedValue({ data: { user: null } });
    mockListUsers.mockResolvedValue({
      data: {
        users: [
          {
            id: SUPER_ADMIN_AUTH_ID,
            email: "superadmin@unicampus.edu",
            user_metadata: {},
          },
        ],
      },
    });

    const res = await POST(
      makeRequest(
        {
          userId: DEPT_STUDENT_UUID,
          email: "superadmin@unicampus.edu",
          tempPassword: "PwnedPassword123!",
        },
        "10"
      )
    );

    expect([400, 403]).toContain(res.status);
    expect(mockUpdateUserById).not.toHaveBeenCalled();
    expect(mockListUsers).not.toHaveBeenCalled();
  });

  it("blocks listUsers fallback when resolved auth user belongs to a different/unauthorized profile", async () => {
    mockGetUserById.mockResolvedValue({ data: { user: null } });
    mockListUsers.mockResolvedValue({
      data: {
        users: [
          {
            id: SUPER_ADMIN_AUTH_ID,
            email: "cse.student@unicampus.edu",
            user_metadata: {},
          },
        ],
      },
    });

    const res = await POST(
      makeRequest(
        {
          userId: DEPT_STUDENT_UUID,
          tempPassword: "NewPassword123!",
        },
        "11"
      )
    );

    expect(res.status).toBe(403);
    expect(mockUpdateUserById).not.toHaveBeenCalled();
  });

  it("allows active dept_admin to reset password for an active student in their own department", async () => {
    mockGetUserById.mockResolvedValue({
      data: {
        user: {
          id: DEPT_STUDENT_UUID,
          email: "cse.student@unicampus.edu",
          user_metadata: {},
        },
      },
    });

    const res = await POST(
      makeRequest(
        {
          userId: DEPT_STUDENT_UUID,
          email: "cse.student@unicampus.edu",
          tempPassword: "ValidTempPass123!",
        },
        "12"
      )
    );

    expect(res.status).toBe(200);
    expect(mockUpdateUserById).toHaveBeenCalledTimes(1);
    expect(mockUpdateUserById).toHaveBeenCalledWith(
      DEPT_STUDENT_UUID,
      expect.objectContaining({
        password: "ValidTempPass123!",
      })
    );
  });
});
