import { NextRequest, NextResponse } from "next/server";
import {
  checkRateLimit,
  getClientRateLimitKey,
  type RateLimitConfig,
} from "@/lib/scalability/rateLimiter";
import { isSupabaseConfigured } from "@/lib/supabase/client";
import { createSupabaseProxyClient } from "@/lib/supabase/server";

/**
 * Next.js 16 Request Proxy — Distributed API Rate-Limiting & Server-Side Route Protection
 *
 * 1. Applies tiered Token Bucket / Upstash Redis rate limits across all `/api/*` endpoints.
 * 2. When live Supabase is configured, verifies the Supabase Auth user via `@supabase/ssr`
 *    cookies (`supabase.auth.getUser()`) and checks `public.profiles` role & approval status
 *    on protected portal routes (`/admin/*`, `/teacher/*`, `/dashboard/*`, etc.) before rendering.
 */

const PROTECTED_PREFIXES = [
  "/admin",
  "/teacher",
  "/dashboard",
  "/profile",
  "/routine",
  "/notices",
  "/messages",
  "/payments",
  "/advising",
  "/assignments",
  "/settings",
  "/materials",
  "/students",
  "/teachers",
];

function isProtectedRoute(pathname: string): boolean {
  return PROTECTED_PREFIXES.some(
    (prefix) => pathname === prefix || pathname.startsWith(`${prefix}/`)
  );
}

function resolvePolicy(pathname: string): { scope: string; config: RateLimitConfig } {
  if (pathname.startsWith("/api/auth/otp")) {
    return { scope: "api:otp", config: { capacity: 15, refillPerSecond: 0.25 } };
  }
  if (pathname.startsWith("/api/payments")) {
    return { scope: "api:payments", config: { capacity: 20, refillPerSecond: 0.5 } };
  }
  if (pathname.startsWith("/api/health")) {
    return { scope: "api:health", config: { capacity: 60, refillPerSecond: 2 } };
  }
  return { scope: "api:general", config: { capacity: 40, refillPerSecond: 1 } };
}

export async function proxy(req: NextRequest) {
  const { pathname } = req.nextUrl;

  // 1. API Rate Limiting
  if (pathname.startsWith("/api/")) {
    const { scope, config } = resolvePolicy(pathname);
    const rl = await checkRateLimit(getClientRateLimitKey(req, scope), config);

    if (!rl.allowed) {
      return NextResponse.json(
        {
          error: "Rate limit exceeded. Please wait before retrying.",
          retryAfterSeconds: rl.retryAfterSeconds,
        },
        {
          status: 429,
          headers: rl.headers,
        }
      );
    }

    const res = NextResponse.next();
    for (const [k, v] of Object.entries(rl.headers)) {
      res.headers.set(k, v);
    }
    return res;
  }

  // 2. Server-Side Portal Route Protection (Live Supabase mode only)
  const isLiveSupabase = isSupabaseConfigured();

  if (isLiveSupabase && isProtectedRoute(pathname)) {
    const { supabase, getResponse } = createSupabaseProxyClient(req);
    const {
      data: { user },
      error: authError,
    } = await supabase.auth.getUser();

    if (authError || !user) {
      const loginUrl = new URL("/login", req.url);
      if (pathname !== "/admin") {
        loginUrl.searchParams.set("next", pathname);
      }
      return NextResponse.redirect(loginUrl);
    }

    const { data: profile, error: profileError } = await supabase
      .from("profiles")
      .select("role, is_approved, account_status")
      .eq("id", user.id)
      .maybeSingle();

    if (profileError) {
      const loginUrl = new URL("/login", req.url);
      if (pathname !== "/admin") {
        loginUrl.searchParams.set("next", pathname);
      }
      return NextResponse.redirect(loginUrl);
    }

    if (!profile) {
      return NextResponse.redirect(new URL("/register?oauth=google", req.url));
    }

    const status =
      profile.account_status || (profile.is_approved ? "active" : "pending");
    if (status !== "active" || !profile.is_approved) {
      return NextResponse.redirect(
        new URL(`/login?oauth_status=${encodeURIComponent(status)}`, req.url)
      );
    }

    const copyRefreshedCookies = (redirectRes: NextResponse) => {
      for (const cookie of getResponse().cookies.getAll()) {
        redirectRes.cookies.set(cookie);
      }
      return redirectRes;
    };

    if (
      (pathname === "/admin" || pathname.startsWith("/admin/")) &&
      profile.role !== "admin"
    ) {
      const fallback =
        profile.role === "teacher" ? "/teacher/dashboard" : "/dashboard";
      return copyRefreshedCookies(
        NextResponse.redirect(new URL(fallback, req.url))
      );
    }

    if (
      (pathname === "/teacher" || pathname.startsWith("/teacher/")) &&
      profile.role === "student"
    ) {
      return copyRefreshedCookies(
        NextResponse.redirect(new URL("/dashboard", req.url))
      );
    }

    return getResponse();
  }

  return NextResponse.next();
}

export const config = {
  matcher: [
    "/api/:path*",
    "/admin/:path*",
    "/admin",
    "/teacher/:path*",
    "/teacher",
    "/dashboard/:path*",
    "/dashboard",
    "/profile/:path*",
    "/profile",
    "/routine/:path*",
    "/routine",
    "/notices/:path*",
    "/notices",
    "/messages/:path*",
    "/messages",
    "/payments/:path*",
    "/payments",
    "/advising/:path*",
    "/advising",
    "/assignments/:path*",
    "/assignments",
    "/settings/:path*",
    "/settings",
    "/materials/:path*",
    "/materials",
    "/students/:path*",
    "/students",
    "/teachers/:path*",
    "/teachers",
  ],
};
