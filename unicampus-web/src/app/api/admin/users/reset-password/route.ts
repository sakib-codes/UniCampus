import { NextRequest, NextResponse } from "next/server";
import { checkRateLimit, getClientRateLimitKey } from "@/lib/scalability/rateLimiter";
import { getSupabaseServerClient } from "@/lib/supabase/client";

const UUID_REGEX =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;

export async function POST(req: NextRequest) {
  try {
    const rl = await checkRateLimit(getClientRateLimitKey(req, "admin:reset-password"), {
      capacity: 15,
      refillPerSecond: 0.25,
    });
    if (!rl.allowed) {
      return NextResponse.json(
        { error: "Too many password reset requests. Please wait a moment and try again." },
        { status: 429, headers: rl.headers }
      );
    }

    const serviceKey = process.env.SUPABASE_SERVICE_ROLE_KEY;
    const supabaseAdmin = getSupabaseServerClient();
    if (!serviceKey || !supabaseAdmin) {
      return NextResponse.json(
        {
          error:
            "Direct temporary password reset requires SUPABASE_SERVICE_ROLE_KEY in unicampus-web/.env.local (from Supabase Dashboard → Settings → API). You can still use 'Send Reset Link' without it.",
        },
        { status: 503 }
      );
    }

    // Verify caller is an authenticated Admin
    const authHeader = req.headers.get("authorization") || "";
    const token = authHeader.startsWith("Bearer ") ? authHeader.slice(7).trim() : "";
    if (!token) {
      return NextResponse.json(
        { error: "Admin authentication token is required." },
        { status: 401 }
      );
    }

    const { data: callerAuth, error: callerErr } = await supabaseAdmin.auth.getUser(token);
    if (callerErr || !callerAuth.user) {
      return NextResponse.json(
        { error: "Invalid or expired admin session. Please sign in again." },
        { status: 401 }
      );
    }

    const { data: callerProfile } = await supabaseAdmin
      .from("profiles")
      .select("role")
      .eq("id", callerAuth.user.id)
      .maybeSingle();

    if (callerProfile?.role !== "admin") {
      return NextResponse.json(
        { error: "Only administrators can set temporary passwords for user accounts." },
        { status: 403 }
      );
    }

    const body = await req.json().catch(() => ({}));
    const targetUserId = typeof body.userId === "string" ? body.userId.trim() : "";
    const targetEmail = typeof body.email === "string" ? body.email.trim().toLowerCase() : "";
    const tempPassword = typeof body.tempPassword === "string" ? body.tempPassword : "";

    if (!tempPassword || tempPassword.length < 6) {
      return NextResponse.json(
        { error: "Temporary password must be at least 6 characters long." },
        { status: 400 }
      );
    }

    let resolvedAuthId = UUID_REGEX.test(targetUserId) ? targetUserId : "";
    let existingMeta: Record<string, unknown> = {};

    if (resolvedAuthId) {
      const { data: existingUser } = await supabaseAdmin.auth.admin.getUserById(resolvedAuthId);
      if (existingUser?.user) {
        existingMeta = (existingUser.user.user_metadata as Record<string, unknown>) || {};
      } else {
        resolvedAuthId = "";
      }
    }

    // Fallback: locate Auth user by email if profile ID differs
    if (!resolvedAuthId && targetEmail) {
      const { data: listed } = await supabaseAdmin.auth.admin.listUsers({ perPage: 200 });
      const found = listed?.users?.find(
        (u) => (u.email || "").toLowerCase() === targetEmail
      );
      if (found) {
        resolvedAuthId = found.id;
        existingMeta = (found.user_metadata as Record<string, unknown>) || {};
      }
    }

    if (!resolvedAuthId) {
      return NextResponse.json(
        { error: "Target user was not found in Supabase Authentication." },
        { status: 404 }
      );
    }

    const { error: updateErr } = await supabaseAdmin.auth.admin.updateUserById(resolvedAuthId, {
      password: tempPassword,
      user_metadata: {
        ...existingMeta,
        must_change_password: true,
        temp_password_set_at: new Date().toISOString(),
        temp_password_set_by: callerAuth.user.email || "admin",
      },
    });

    if (updateErr) {
      return NextResponse.json(
        { error: updateErr.message || "Failed to update user password." },
        { status: 500 }
      );
    }

    return NextResponse.json({ ok: true });
  } catch (err) {
    return NextResponse.json(
      { error: err instanceof Error ? err.message : "Unexpected server error." },
      { status: 500 }
    );
  }
}
