import { beforeEach, describe, expect, it, vi } from "vitest";
import { NextRequest, NextResponse } from "next/server";
import { ROLE_PREVIEW_COOKIE_NAME } from "@/lib/routeAccess";

const mockGetUser = vi.fn();
const mockMaybeSingle = vi.fn();
const mockIsSupabaseConfigured = vi.fn(() => true);
const mockRefreshedCookies = [{ name: "sb-refresh", value: "fresh-token" }];

vi.mock("@/lib/supabase/client", () => ({
  isSupabaseConfigured: () => mockIsSupabaseConfigured(),
}));

vi.mock("@/lib/supabase/server", () => ({
  createSupabaseProxyClient: vi.fn((req: NextRequest) => {
    const baseRes = NextResponse.next({ request: req });
    for (const c of mockRefreshedCookies) {
      baseRes.cookies.set(c.name, c.value);
    }
    return {
      supabase: {
        auth: {
          getUser: mockGetUser,
        },
        from: () => ({
          select: () => ({
            eq: () => ({
              maybeSingle: mockMaybeSingle,
            }),
          }),
        }),
      },
      getResponse: () => baseRes,
    };
  }),
}));

import { proxy } from "@/proxy";

describe("proxy.ts server-side route protection (F1 & F4)", () => {
  beforeEach(() => {
    mockIsSupabaseConfigured.mockReturnValue(true);
    mockGetUser.mockResolvedValue({
      data: { user: { id: "user-123" } },
      error: null,
    });
    mockMaybeSingle.mockResolvedValue({
      data: { role: "student", is_approved: true, account_status: "active" },
      error: null,
    });
  });

  it("lets /auth/callback pass through without auth lookup", async () => {
    const req = new NextRequest("http://localhost:3000/auth/callback?code=oauth-pkce");
    const res = await proxy(req);
    expect(res.status).toBe(200);
    expect(res.headers.get("location")).toBeNull();
    expect(mockGetUser).not.toHaveBeenCalled();
  });

  it("redirects teacher off student-only routes to /teacher/dashboard with refreshed cookies", async () => {
    mockMaybeSingle.mockResolvedValue({
      data: { role: "teacher", is_approved: true, account_status: "active" },
      error: null,
    });

    for (const path of ["/dashboard", "/notices", "/student", "/payments"]) {
      const req = new NextRequest(`http://localhost:3000${path}`);
      const res = await proxy(req);
      expect(res.status).toBe(307);
      expect(res.headers.get("location")).toBe("http://localhost:3000/teacher/dashboard");
      expect(res.cookies.get("sb-refresh")?.value).toBe("fresh-token");
    }
  });

  it("redirects non-previewing admin off student-only routes to /admin/dashboard", async () => {
    mockMaybeSingle.mockResolvedValue({
      data: { role: "admin", is_approved: true, account_status: "active" },
      error: null,
    });

    const req = new NextRequest("http://localhost:3000/payments");
    const res = await proxy(req);
    expect(res.status).toBe(307);
    expect(res.headers.get("location")).toBe("http://localhost:3000/admin/dashboard");
    expect(res.cookies.get("sb-refresh")?.value).toBe("fresh-token");
  });

  it("preserves Live Mode Admin Role Preview as Student when preview cookie is present", async () => {
    mockMaybeSingle.mockResolvedValue({
      data: { role: "admin", is_approved: true, account_status: "active" },
      error: null,
    });

    const req = new NextRequest("http://localhost:3000/dashboard", {
      headers: {
        cookie: `${ROLE_PREVIEW_COOKIE_NAME}=student`,
      },
    });
    const res = await proxy(req);
    expect(res.status).toBe(200);
    expect(res.headers.get("location")).toBeNull();
  });

  it("allows student, teacher, and admin on shared routes (/messages, /settings, /teachers/*, /students)", async () => {
    for (const role of ["student", "teacher", "admin"] as const) {
      mockMaybeSingle.mockResolvedValue({
        data: { role, is_approved: true, account_status: "active" },
        error: null,
      });

      for (const path of ["/messages", "/settings", "/teachers/1", "/students", "/students/stu-1"]) {
        const req = new NextRequest(`http://localhost:3000${path}`);
        const res = await proxy(req);
        expect(res.status).toBe(200);
        expect(res.headers.get("location")).toBeNull();
      }
    }
  });
});
