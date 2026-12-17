import { NextRequest, NextResponse } from "next/server";
import {
  canAdminResetTargetPassword,
  evaluateAdminApiAccess,
} from "@/lib/routeAccess";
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
      .select("role, admin_role, department_id, is_approved, is_suspended, account_status")
      .eq("id", callerAuth.user.id)
      .maybeSingle();

    const callerAccess = evaluateAdminApiAccess(callerProfile, {
      forbiddenMessage: "Only active, approved administrators can set temporary passwords for user accounts.",
    });
    if (!callerAccess.allowed) {
      return NextResponse.json(
        { error: callerAccess.error },
        { status: callerAccess.status }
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

    if (targetUserId && !UUID_REGEX.test(targetUserId)) {
      return NextResponse.json(
        { error: "Invalid target user ID format." },
        { status: 400 }
      );
    }

    let targetProfile: {
      id: string;
      role?: string | null;
      department_id?: string | null;
      email?: string | null;
    } | null = null;

    if (UUID_REGEX.test(targetUserId)) {
      const { data: byId } = await supabaseAdmin
        .from("profiles")
        .select("id, role, department_id, email")
        .eq("id", targetUserId)
        .maybeSingle();
      if (!byId) {
        return NextResponse.json(
          { error: "Target user profile was not found." },
          { status: 404 }
        );
      }
      if (targetEmail) {
        const profileEmail = (byId.email ?? "").trim().toLowerCase();
        if (!profileEmail || profileEmail !== targetEmail) {
          return NextResponse.json(
            { error: "Provided email does not match the specified user profile." },
            { status: 400 }
          );
        }
      }
      targetProfile = byId;
    }

    if (!targetProfile && targetEmail) {
      const { data: byEmail } = await supabaseAdmin
        .from("profiles")
        .select("id, role, department_id, email")
        .eq("email", targetEmail)
        .maybeSingle();
      if (byEmail) targetProfile = byEmail;
    }

    const initialAccess = canAdminResetTargetPassword(callerProfile, targetProfile);
    if (!initialAccess.allowed) {
      return NextResponse.json(
        { error: initialAccess.error },
        { status: initialAccess.status }
      );
    }

    let resolvedAuthId = targetProfile?.id && UUID_REGEX.test(targetProfile.id)
      ? targetProfile.id
      : UUID_REGEX.test(targetUserId)
      ? targetUserId
      : "";
    let resolvedAuthEmail = "";
    let existingMeta: Record<string, unknown> = {};

    if (resolvedAuthId) {
      const { data: existingUser } = await supabaseAdmin.auth.admin.getUserById(resolvedAuthId);
      if (existingUser?.user) {
        existingMeta = (existingUser.user.user_metadata as Record<string, unknown>) || {};
        resolvedAuthEmail = (existingUser.user.email || "").trim().toLowerCase();
      } else {
        resolvedAuthId = "";
      }
    }

    // Fallback: locate Auth user strictly by targetProfile.email (never untrusted body.email when targetProfile is already resolved)
    const fallbackLookupEmail = targetProfile
      ? (targetProfile.email ?? "").trim().toLowerCase()
      : targetEmail;

    if (!resolvedAuthId && fallbackLookupEmail) {
      let page = 1;
      while (page <= 10 && !resolvedAuthId) {
        const { data: listed } = await supabaseAdmin.auth.admin.listUsers({
          page,
          perPage: 200,
        });
        const usersPage = listed?.users ?? [];
        const found = usersPage.find(
          (u) => (u.email || "").trim().toLowerCase() === fallbackLookupEmail
        );
        if (found) {
          resolvedAuthId = found.id;
          resolvedAuthEmail = (found.email || "").trim().toLowerCase();
          existingMeta = (found.user_metadata as Record<string, unknown>) || {};
          break;
        }
        if (usersPage.length < 200) break;
        page += 1;
      }
    }

    if (!resolvedAuthId) {
      return NextResponse.json(
        { error: "Target user was not found in Supabase Authentication." },
        { status: 404 }
      );
    }

    let resolvedProfile: typeof targetProfile = null;
    const { data: profileByAuthId } = await supabaseAdmin
      .from("profiles")
      .select("id, role, department_id, email")
      .eq("id", resolvedAuthId)
      .maybeSingle();
    if (profileByAuthId) {
      resolvedProfile = profileByAuthId;
    } else if (resolvedAuthEmail) {
      const { data: profileByAuthEmail } = await supabaseAdmin
        .from("profiles")
        .select("id, role, department_id, email")
        .eq("email", resolvedAuthEmail)
        .maybeSingle();
      if (profileByAuthEmail) {
        resolvedProfile = profileByAuthEmail;
      }
    }

    if (!resolvedProfile) {
      return NextResponse.json(
        { error: "Target authentication account has no matching authorized profile." },
        { status: 403 }
      );
    }

    if (targetUserId && (!targetProfile || resolvedProfile.id !== targetProfile.id)) {
      return NextResponse.json(
        { error: "Resolved authentication account does not match the requested user profile." },
        { status: 403 }
      );
    }

    const targetAccess = canAdminResetTargetPassword(callerProfile, resolvedProfile);
    if (!targetAccess.allowed) {
      return NextResponse.json(
        { error: targetAccess.error },
        { status: targetAccess.status }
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
