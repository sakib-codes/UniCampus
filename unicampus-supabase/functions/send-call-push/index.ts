import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

interface CallPushBody {
  type: "call_invite" | "call_cancel";
  callId: string;
  threadId?: string;
  recipientId: string;
  callerName?: string;
  withScreenShare?: boolean;
}

interface ServiceAccount {
  project_id: string;
  client_email: string;
  private_key: string;
}

function jsonResponse(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

function base64UrlEncode(input: Uint8Array | string): string {
  const bytes =
    typeof input === "string" ? new TextEncoder().encode(input) : input;
  let binary = "";
  for (let i = 0; i < bytes.length; i++) {
    binary += String.fromCharCode(bytes[i]);
  }
  return btoa(binary).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

function pemToArrayBuffer(pem: string): ArrayBuffer {
  const b64 = pem
    .replace(/-----BEGIN PRIVATE KEY-----/g, "")
    .replace(/-----END PRIVATE KEY-----/g, "")
    .replace(/\s+/g, "");
  const bin = atob(b64);
  const bytes = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) {
    bytes[i] = bin.charCodeAt(i);
  }
  return bytes.buffer;
}

async function getGoogleAccessToken(sa: ServiceAccount): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  const header = base64UrlEncode(JSON.stringify({ alg: "RS256", typ: "JWT" }));
  const claim = base64UrlEncode(
    JSON.stringify({
      iss: sa.client_email,
      scope: "https://www.googleapis.com/auth/firebase.messaging",
      aud: "https://oauth2.googleapis.com/token",
      iat: now,
      exp: now + 3600,
    })
  );
  const unsigned = `${header}.${claim}`;
  const key = await crypto.subtle.importKey(
    "pkcs8",
    pemToArrayBuffer(sa.private_key),
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
    false,
    ["sign"]
  );
  const sig = await crypto.subtle.sign(
    "RSASSA-PKCS1-v1_5",
    key,
    new TextEncoder().encode(unsigned)
  );
  const jwt = `${unsigned}.${base64UrlEncode(new Uint8Array(sig))}`;

  const res = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion: jwt,
    }),
  });
  if (!res.ok) {
    throw new Error(`OAuth token error: ${res.status}`);
  }
  const data = (await res.json()) as { access_token?: string };
  if (!data.access_token) throw new Error("Missing access_token");
  return data.access_token;
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (req.method !== "POST") {
    return jsonResponse({ error: "Method not allowed" }, 405);
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL")?.trim() ?? "";
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")?.trim() ?? "";
  const saRaw = Deno.env.get("FIREBASE_SERVICE_ACCOUNT_JSON")?.trim() ?? "";

  if (!supabaseUrl || !serviceKey) {
    return jsonResponse({ error: "Supabase env missing" }, 500);
  }
  if (!saRaw) {
    return jsonResponse({ sent: 0, skipped: "FIREBASE_SERVICE_ACCOUNT_JSON not set" }, 200);
  }

  const authHeader = req.headers.get("authorization") ?? "";
  const bearer = authHeader.toLowerCase().startsWith("bearer ")
    ? authHeader.slice(7).trim()
    : "";
  if (!bearer) {
    return jsonResponse({ error: "Unauthorized" }, 401);
  }

  const supabaseAdmin = createClient(supabaseUrl, serviceKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  const { data: userData, error: userErr } = await supabaseAdmin.auth.getUser(bearer);
  if (userErr || !userData?.user) {
    return jsonResponse({ error: "Invalid token" }, 401);
  }

  let body: CallPushBody;
  try {
    body = (await req.json()) as CallPushBody;
  } catch {
    return jsonResponse({ error: "Invalid JSON" }, 400);
  }

  if (!body?.callId || !body?.recipientId || !body?.type) {
    return jsonResponse({ error: "Missing required fields" }, 400);
  }

  const { data: subs, error: subErr } = await supabaseAdmin
    .from("push_subscriptions")
    .select("id, fcm_token")
    .eq("user_id", body.recipientId)
    .eq("is_active", true)
    .in("platform", ["android", "ios"])
    .not("fcm_token", "is", null);

  if (subErr || !subs || subs.length === 0) {
    return jsonResponse({ sent: 0, reason: "no_tokens" }, 200);
  }

  let sa: ServiceAccount;
  try {
    sa = JSON.parse(saRaw) as ServiceAccount;
  } catch {
    return jsonResponse({ error: "Invalid FIREBASE_SERVICE_ACCOUNT_JSON" }, 500);
  }

  const accessToken = await getGoogleAccessToken(sa);
  const fcmEndpoint = `https://fcm.googleapis.com/v1/projects/${sa.project_id}/messages:send`;

  const dataPayload: Record<string, string> = {
    type: body.type,
    callId: String(body.callId),
    threadId: String(body.threadId ?? ""),
    callerId: userData.user.id,
    recipientId: String(body.recipientId),
    callerName: String(body.callerName || "UniCampus User"),
    withScreenShare: body.withScreenShare ? "true" : "false",
  };

  let sent = 0;
  const staleIds: string[] = [];

  // Deduplicate by fcm_token so shared/refreshed rows never ring twice
  const seenTokens = new Set<string>();
  const uniqueSubs = subs.filter((row) => {
    const t = typeof row.fcm_token === "string" ? row.fcm_token.trim() : "";
    if (!t || seenTokens.has(t)) return false;
    seenTokens.add(t);
    return true;
  });

  await Promise.all(
    uniqueSubs.map(async (row) => {
      const token = (row.fcm_token as string).trim();
      const res = await fetch(fcmEndpoint, {
        method: "POST",
        headers: {
          Authorization: `Bearer ${accessToken}`,
          "Content-Type": "application/json",
        },
        body: JSON.stringify({
          message: {
            token,
            data: dataPayload,
            android: {
              priority: "HIGH",
              ttl: "45s",
            },
            apns: {
              headers: {
                "apns-priority": "10",
                "apns-push-type": "background",
              },
              payload: {
                aps: { "content-available": 1 },
              },
            },
          },
        }),
      });
      if (res.ok) {
        sent++;
      } else if (res.status === 404 || res.status === 400) {
        staleIds.push(row.id as string);
      }
    })
  );

  if (staleIds.length > 0) {
    await supabaseAdmin
      .from("push_subscriptions")
      .update({ is_active: false })
      .in("id", staleIds);
  }

  return jsonResponse({ sent, total: uniqueSubs.length }, 200);
});
