import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type, x-cron-secret",
  "Access-Control-Allow-Methods": "POST, GET, OPTIONS",
};

function jsonResponse(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

function timingSafeEqual(a: string, b: string): boolean {
  if (!a || !b || a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) {
    diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  }
  return diff === 0;
}

function getValidSecretKeys(): string[] {
  const keys: string[] = [];
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")?.trim();
  if (serviceRoleKey) keys.push(serviceRoleKey);

  const singleSecretKey = Deno.env.get("SUPABASE_SECRET_KEY")?.trim();
  if (singleSecretKey) keys.push(singleSecretKey);

  const secretKeysJson = Deno.env.get("SUPABASE_SECRET_KEYS")?.trim();
  if (secretKeysJson) {
    try {
      const parsed = JSON.parse(secretKeysJson) as Record<string, unknown>;
      for (const val of Object.values(parsed)) {
        if (typeof val === "string" && val.trim().length > 0) {
          keys.push(val.trim());
        }
      }
    } catch {
      // Ignore malformed JSON env var
    }
  }
  return keys;
}

function matchesAnySecret(candidate: string, secrets: string[]): boolean {
  if (!candidate) return false;
  return secrets.some((secret) => timingSafeEqual(candidate, secret));
}

async function isValidServiceRoleJwt(
  supabaseUrl: string,
  token: string
): Promise<boolean> {
  if (!token || token.split(".").length !== 3) return false;
  try {
    const res = await fetch(`${supabaseUrl}/auth/v1/admin/users?per_page=1`, {
      method: "GET",
      headers: {
        apikey: token,
        Authorization: `Bearer ${token}`,
      },
    });
    return res.ok;
  } catch {
    return false;
  }
}

async function authorizeCaller(
  req: Request,
  supabaseUrl: string,
  supabaseAdmin: ReturnType<typeof createClient>
): Promise<
  | { ok: true; actorId: string | null; mode: "cron" | "service" | "admin" }
  | { ok: false; status: 401 | 403; error: string }
> {
  const validSecrets = getValidSecretKeys();
  const cronSecret = Deno.env.get("CRON_SECRET")?.trim() ?? "";

  const authHeader = req.headers.get("authorization") ?? "";
  const bearerToken = authHeader.toLowerCase().startsWith("bearer ")
    ? authHeader.slice(7).trim()
    : "";
  const apiKeyHeader = (req.headers.get("apikey") ?? "").trim();
  const cronSecretHeader = (req.headers.get("x-cron-secret") ?? "").trim();

  if (cronSecret && cronSecretHeader && timingSafeEqual(cronSecretHeader, cronSecret)) {
    return { ok: true, actorId: null, mode: "cron" };
  }

  if (matchesAnySecret(bearerToken, validSecrets) || matchesAnySecret(apiKeyHeader, validSecrets)) {
    return { ok: true, actorId: null, mode: "service" };
  }

  if (!bearerToken) {
    return { ok: false, status: 401, error: "Unauthorized" };
  }

  const { data: userData, error: userErr } = await supabaseAdmin.auth.getUser(bearerToken);
  if (!userErr && userData?.user) {
    const { data: profile, error: profileErr } = await supabaseAdmin
      .from("profiles")
      .select("id, role, is_approved")
      .eq("id", userData.user.id)
      .maybeSingle();

    if (profileErr || !profile || profile.role !== "admin" || profile.is_approved !== true) {
      return { ok: false, status: 403, error: "Forbidden: verified admin required" };
    }

    return { ok: true, actorId: userData.user.id, mode: "admin" };
  }

  if (await isValidServiceRoleJwt(supabaseUrl, bearerToken)) {
    return { ok: true, actorId: null, mode: "service" };
  }

  return { ok: false, status: 401, error: "Unauthorized" };
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response(null, { status: 204, headers: corsHeaders });
  }

  if (req.method !== "POST" && req.method !== "GET") {
    return jsonResponse({ ok: false, error: "Method not allowed" }, 405);
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!supabaseUrl || !serviceRoleKey) {
    return jsonResponse({ ok: false, error: "Supabase environment is not configured" }, 500);
  }

  const supabaseAdmin = createClient(supabaseUrl, serviceRoleKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  const auth = await authorizeCaller(req, supabaseUrl, supabaseAdmin);
  if (!auth.ok) {
    return jsonResponse({ ok: false, error: auth.error }, auth.status);
  }

  const cutoffIso = new Date().toISOString();

  const { data: deletedIdem, error: idemErr } = await supabaseAdmin
    .from("idempotency_keys")
    .delete()
    .lt("expires_at", cutoffIso)
    .select("key");

  if (idemErr) {
    return jsonResponse({ ok: false, error: idemErr.message }, 500);
  }

  let purgedVerificationOtps = 0;
  let verificationOtpsPresent = true;

  const { data: deletedOtps, error: otpErr } = await supabaseAdmin
    .from("verification_otps")
    .delete()
    .lt("expires_at", cutoffIso)
    .select("id");

  if (otpErr) {
    if (otpErr.code === "42P01" || otpErr.code === "PGRST205") {
      verificationOtpsPresent = false;
    } else {
      return jsonResponse({ ok: false, error: otpErr.message }, 500);
    }
  } else {
    purgedVerificationOtps = deletedOtps?.length ?? 0;
  }

  return jsonResponse({
    ok: true,
    cutoff: cutoffIso,
    purgedIdempotencyKeys: deletedIdem?.length ?? 0,
    purgedVerificationOtps,
    verificationOtpsPresent,
  });
});
