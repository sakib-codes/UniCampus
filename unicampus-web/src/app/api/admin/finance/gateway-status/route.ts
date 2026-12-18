import { createClient } from "@supabase/supabase-js";
import { NextRequest, NextResponse } from "next/server";
import {
  evaluateAdminApiAccess,
  type AdminApiCallerProfile,
} from "@/lib/routeAccess";
import { checkRateLimit, getClientRateLimitKey } from "@/lib/scalability/rateLimiter";
import { getSupabaseServerClient, isSupabaseConfigured } from "@/lib/supabase/client";
import { createSupabaseServerClient } from "@/lib/supabase/server";

export const dynamic = "force-dynamic";

function maskValue(raw: string | undefined, head = 4, tail = 4): string | null {
  if (!raw) return null;
  const trimmed = raw.trim();
  if (!trimmed) return null;
  if (trimmed.length <= head + tail) return "••••";
  return `${trimmed.slice(0, head)}••••${trimmed.slice(-tail)}`;
}

export async function GET(req: NextRequest) {
  try {
    const rl = await checkRateLimit(
      getClientRateLimitKey(req, "admin:finance:gateway-status"),
      {
        capacity: 30,
        refillPerSecond: 1,
      }
    );
    if (!rl.allowed) {
      return NextResponse.json(
        { error: "Too many gateway status requests. Please try again shortly." },
        { status: 429, headers: rl.headers }
      );
    }

    if (!isSupabaseConfigured()) {
      return NextResponse.json(
        { error: "Authentication required." },
        { status: 401, headers: { "Cache-Control": "no-store, max-age=0" } }
      );
    }

    const authHeader = req.headers.get("authorization") || "";
    const bearerToken = authHeader.startsWith("Bearer ")
      ? authHeader.slice(7).trim()
      : "";

    const serviceKey = process.env.SUPABASE_SERVICE_ROLE_KEY;
    const supabaseUrl = process.env.NEXT_PUBLIC_SUPABASE_URL || "";
    const supabaseAnonKey = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY || "";

    let userId: string | null = null;
    let callerProfile: AdminApiCallerProfile | null = null;

    if (bearerToken) {
      const verifier = getSupabaseServerClient() || (await createSupabaseServerClient());
      if (!verifier) {
        return NextResponse.json(
          { error: "Authentication required." },
          { status: 401, headers: { "Cache-Control": "no-store, max-age=0" } }
        );
      }
      const { data: userData, error: userErr } = await verifier.auth.getUser(bearerToken);
      if (userErr || !userData?.user) {
        return NextResponse.json(
          { error: "Invalid or expired session." },
          { status: 401, headers: { "Cache-Control": "no-store, max-age=0" } }
        );
      }
      userId = userData.user.id;

      const dbClient =
        serviceKey && getSupabaseServerClient()
          ? getSupabaseServerClient()!
          : createClient(supabaseUrl, supabaseAnonKey, {
              auth: { persistSession: false, autoRefreshToken: false },
              global: { headers: { Authorization: `Bearer ${bearerToken}` } },
            });

      const { data: profile } = await dbClient
        .from("profiles")
        .select("role, admin_role, department_id, is_approved, is_suspended, account_status")
        .eq("id", userId)
        .maybeSingle();
      callerProfile = profile ?? null;
    } else {
      const ssrClient = await createSupabaseServerClient();
      if (!ssrClient) {
        return NextResponse.json(
          { error: "Authentication required." },
          { status: 401, headers: { "Cache-Control": "no-store, max-age=0" } }
        );
      }
      const { data: userData, error: userErr } = await ssrClient.auth.getUser();
      if (userErr || !userData?.user) {
        return NextResponse.json(
          { error: "Authentication required." },
          { status: 401, headers: { "Cache-Control": "no-store, max-age=0" } }
        );
      }
      userId = userData.user.id;

      const dbClient =
        serviceKey && getSupabaseServerClient() ? getSupabaseServerClient()! : ssrClient;
      const { data: profile } = await dbClient
        .from("profiles")
        .select("role, admin_role, department_id, is_approved, is_suspended, account_status")
        .eq("id", userId)
        .maybeSingle();
      callerProfile = profile ?? null;
    }

    const accessDecision = evaluateAdminApiAccess(callerProfile, {
      requireSuperAdmin: true,
      forbiddenMessage: "Only active central super administrators can inspect payment gateway status.",
    });
    if (!accessDecision.allowed) {
      return NextResponse.json(
        { error: accessDecision.error },
        { status: accessDecision.status, headers: { "Cache-Control": "no-store, max-age=0" } }
      );
    }

    const bkashBaseUrl =
      process.env.BKASH_BASE_URL ||
      "https://tokenized.sandbox.bka.sh/v1.2.0-beta";
    const bkashAppKey = process.env.BKASH_APP_KEY;
    const bkashAppSecret = process.env.BKASH_APP_SECRET;
    const bkashUsername = process.env.BKASH_USERNAME;
    const bkashPassword = process.env.BKASH_PASSWORD;
    const bkashConfigured = Boolean(
      bkashAppKey && bkashAppSecret && bkashUsername && bkashPassword
    );
    const bkashMode: "unconfigured" | "sandbox" | "live" = !bkashConfigured
      ? "unconfigured"
      : bkashBaseUrl.toLowerCase().includes("sandbox")
      ? "sandbox"
      : "live";

    const sslStoreId =
      process.env.SSLCOMMERZ_STORE_ID || process.env.SSLCZ_STORE_ID;
    const sslStorePasswd =
      process.env.SSLCOMMERZ_STORE_PASSWD || process.env.SSLCZ_STORE_PASSWD;
    const sslIsLive =
      (process.env.SSLCOMMERZ_IS_LIVE || process.env.SSLCZ_IS_LIVE) === "true";
    const sslConfigured = Boolean(sslStoreId && sslStorePasswd);
    const sslMode: "unconfigured" | "sandbox" | "live" = !sslConfigured
      ? "unconfigured"
      : sslIsLive
      ? "live"
      : "sandbox";

    const moneybagBaseUrl =
      process.env.MONEYBAG_BASE_URL || "https://sandbox.api.moneybag.com.bd";
    const moneybagMerchantId = process.env.MONEYBAG_MERCHANT_ID;
    const moneybagApiKey = process.env.MONEYBAG_API_KEY;
    const moneybagConfigured = Boolean(moneybagApiKey);
    const moneybagMode: "unconfigured" | "sandbox" | "live" = !moneybagConfigured
      ? "unconfigured"
      : moneybagBaseUrl.toLowerCase().includes("sandbox")
      ? "sandbox"
      : "live";

    const sandboxAllowed =
      process.env.NODE_ENV !== "production" ||
      process.env.ALLOW_SANDBOX_PAYMENTS === "true";

    return NextResponse.json(
      {
        bkash: {
          configured: bkashConfigured,
          mode: bkashMode,
          maskedKey: bkashConfigured ? maskValue(bkashAppKey, 4, 4) : null,
        },
        sslcommerz: {
          configured: sslConfigured,
          mode: sslMode,
          maskedStoreId: sslConfigured ? maskValue(sslStoreId, 4, 3) : null,
        },
        moneybag: {
          configured: moneybagConfigured,
          mode: moneybagMode,
          maskedMerchantId: moneybagMerchantId
            ? maskValue(moneybagMerchantId, 4, 4)
            : moneybagConfigured
            ? maskValue(moneybagApiKey, 4, 4)
            : null,
        },
        sandboxAllowed,
        isLiveMode: isSupabaseConfigured(),
      },
      {
        status: 200,
        headers: { "Cache-Control": "no-store, max-age=0" },
      }
    );
  } catch (err) {
    return NextResponse.json(
      { error: err instanceof Error ? err.message : "Failed to inspect gateway status." },
      { status: 500, headers: { "Cache-Control": "no-store, max-age=0" } }
    );
  }
}
