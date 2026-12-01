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

  const todayDhaka = new Intl.DateTimeFormat("en-CA", {
    timeZone: "Asia/Dhaka",
  }).format(new Date());

  const { data: pendingRows, error: fetchError } = await supabaseAdmin
    .from("student_invoices")
    .select("id, invoice_no, student_id, student_name, department_id, department_name, due_date, due_amount")
    .eq("status", "Pending")
    .gt("due_amount", 0);

  if (fetchError) {
    return jsonResponse({ ok: false, error: fetchError.message }, 500);
  }

  const overdueRows = (pendingRows ?? []).filter((row) => {
    if (typeof row.due_date !== "string") return false;
    const trimmed = row.due_date.trim();
    if (!/^\d{4}-\d{2}-\d{2}/.test(trimmed)) return false;
    return trimmed.slice(0, 10) < todayDhaka;
  });

  const overdueIds = overdueRows.map((row) => row.id as string);
  const nowIso = new Date().toISOString();

  if (overdueIds.length > 0) {
    const chunkSize = 200;
    for (let i = 0; i < overdueIds.length; i += chunkSize) {
      const chunk = overdueIds.slice(i, i + chunkSize);
      const { error: updateError } = await supabaseAdmin
        .from("student_invoices")
        .update({ status: "Overdue", updated_at: nowIso })
        .in("id", chunk);

      if (updateError) {
        return jsonResponse({ ok: false, error: updateError.message }, 500);
      }
    }

    await supabaseAdmin.from("audit_logs").insert({
      actor_id: auth.actorId,
      actor_name: auth.actorId ? "Admin Trigger" : "System Scheduler",
      category: "Finance",
      title: "Automated Overdue Invoice Sweep",
      description: `Marked ${overdueIds.length} pending student invoice(s) as Overdue as of ${todayDhaka}.`,
      department_id: null,
      department_name: "Campus Wide",
    });
  }

  return jsonResponse({
    ok: true,
    asOfDate: todayDhaka,
    checkedCount: pendingRows?.length ?? 0,
    markedOverdueCount: overdueIds.length,
    overdueInvoiceIds: overdueIds,
  });
});
