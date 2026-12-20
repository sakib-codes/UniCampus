import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2";
import webpush from "npm:web-push@3.6.7";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type, x-cron-secret",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

type TargetType = "all" | "role" | "department" | "semester" | "user" | "users";

interface SendPushPayload {
  title: string;
  body: string;
  category?:
    | "general"
    | "notice"
    | "message"
    | "academic"
    | "finance"
    | "attendance"
    | "call"
    | "system";
  action_url?: string;
  metadata?: Record<string, unknown>;
  target_type: TargetType;
  target_role?: "student" | "teacher" | "admin" | null;
  target_department_id?: string | null;
  target_semester_id?: string | null;
  target_user_id?: string | null;
  target_user_ids?: string[] | null;
}

interface SubscriptionRow {
  id: string;
  user_id: string;
  platform: "web" | "android" | "ios";
  endpoint: string | null;
  p256dh: string | null;
  auth: string | null;
  fcm_token: string | null;
}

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

async function authorizeCaller(
  req: Request,
  supabaseAdmin: ReturnType<typeof createClient>
): Promise<
  | {
      ok: true;
      actorId: string | null;
      role: "service" | "admin" | "teacher" | "student";
      isApproved: boolean;
    }
  | { ok: false; status: 401 | 403; error: string }
> {
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")?.trim() ?? "";
  const cronSecret = Deno.env.get("CRON_SECRET")?.trim() ?? "";
  const authHeader = req.headers.get("authorization") ?? "";
  const bearer = authHeader.toLowerCase().startsWith("bearer ")
    ? authHeader.slice(7).trim()
    : "";
  const cronHeader = (req.headers.get("x-cron-secret") ?? "").trim();

  if (
    (serviceRoleKey && bearer && timingSafeEqual(bearer, serviceRoleKey)) ||
    (cronSecret && cronHeader && timingSafeEqual(cronHeader, cronSecret))
  ) {
    return { ok: true, actorId: null, role: "service", isApproved: true };
  }

  if (!bearer) {
    return { ok: false, status: 401, error: "Missing Authorization bearer token." };
  }

  const { data: userData, error: userErr } = await supabaseAdmin.auth.getUser(bearer);
  if (userErr || !userData?.user) {
    return { ok: false, status: 401, error: "Invalid or expired user token." };
  }

  const { data: profile, error: profErr } = await supabaseAdmin
    .from("profiles")
    .select("role, is_approved")
    .eq("id", userData.user.id)
    .maybeSingle();

  if (profErr || !profile) {
    return { ok: false, status: 403, error: "User profile not found." };
  }

  return {
    ok: true,
    actorId: userData.user.id,
    role: (profile.role as "admin" | "teacher" | "student") ?? "student",
    isApproved: Boolean(profile.is_approved),
  };
}

interface ServiceAccount {
  project_id: string;
  client_email: string;
  private_key: string;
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

async function sendFcmLegacyOrHttp(
  tokens: string[],
  payload: { title: string; body: string; action_url?: string; category: string; notification_id: string }
): Promise<{ sent: number; failedTokens: string[] }> {
  const saRaw = Deno.env.get("FIREBASE_SERVICE_ACCOUNT_JSON")?.trim() ?? "";
  const fcmServerKey = Deno.env.get("FCM_SERVER_KEY")?.trim();
  let fcmAccessToken = Deno.env.get("FCM_OAUTH_ACCESS_TOKEN")?.trim();
  let fcmProjectId = Deno.env.get("FCM_PROJECT_ID")?.trim();

  if (tokens.length === 0) return { sent: 0, failedTokens: [] };

  // Prefer FIREBASE_SERVICE_ACCOUNT_JSON (same as send-call-push) so OAuth2
  // tokens are minted fresh on every request and never go stale after 1 hour.
  if (saRaw) {
    try {
      const sa = JSON.parse(saRaw) as ServiceAccount;
      if (sa.project_id && sa.client_email && sa.private_key) {
        fcmProjectId = sa.project_id;
        fcmAccessToken = await getGoogleAccessToken(sa);
      }
    } catch {
      // Fall back to explicit FCM_PROJECT_ID / FCM_OAUTH_ACCESS_TOKEN if set
    }
  }

  let sent = 0;
  const failedTokens: string[] = [];

  if (fcmProjectId && fcmAccessToken) {
    // FCM HTTP v1 API
    const endpoint = `https://fcm.googleapis.com/v1/projects/${fcmProjectId}/messages:send`;
    await Promise.all(
      tokens.map(async (token) => {
        try {
          const res = await fetch(endpoint, {
            method: "POST",
            headers: {
              Authorization: `Bearer ${fcmAccessToken}`,
              "Content-Type": "application/json",
            },
            body: JSON.stringify({
              message: {
                token,
                notification: { title: payload.title, body: payload.body },
                data: {
                  action_url: payload.action_url ?? "/notices",
                  category: payload.category,
                  notification_id: payload.notification_id,
                },
                android: {
                  priority: "HIGH",
                  notification: {
                    channel_id: "unicampus_alerts",
                    sound: "default",
                    visibility: "PUBLIC",
                    tag: payload.notification_id,
                  },
                },
                apns: {
                  headers: {
                    "apns-priority": "10",
                    "apns-collapse-id": payload.notification_id,
                  },
                  payload: {
                    aps: {
                      alert: { title: payload.title, body: payload.body },
                      sound: "default",
                      badge: 1,
                    },
                  },
                },
              },
            }),
          });
          if (res.ok) {
            sent++;
          } else if (res.status === 404 || res.status === 400) {
            failedTokens.push(token);
          }
        } catch {
          // Network error — keep token active for retry
        }
      })
    );
    return { sent, failedTokens };
  }

  if (fcmServerKey) {
    for (const token of tokens) {
      try {
        const res = await fetch("https://fcm.googleapis.com/fcm/send", {
          method: "POST",
          headers: {
            Authorization: `key=${fcmServerKey}`,
            "Content-Type": "application/json",
          },
          body: JSON.stringify({
            to: token,
            priority: "high",
            notification: { title: payload.title, body: payload.body, android_channel_id: "unicampus_alerts" },
            data: {
              action_url: payload.action_url ?? "/notices",
              category: payload.category,
              notification_id: payload.notification_id,
            },
          }),
        });
        if (res.ok) sent++;
      } catch {
        // Ignore transient failure
      }
    }
  }

  return { sent, failedTokens };
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (req.method !== "POST") {
    return jsonResponse({ error: "Method not allowed" }, 405);
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL") ?? "";
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
  if (!supabaseUrl || !serviceRoleKey) {
    return jsonResponse({ error: "Supabase service environment not configured." }, 500);
  }

  const supabaseAdmin = createClient(supabaseUrl, serviceRoleKey, {
    auth: { autoRefreshToken: false, persistSession: false },
  });

  const auth = await authorizeCaller(req, supabaseAdmin);
  if (!auth.ok) {
    return jsonResponse({ error: auth.error }, auth.status);
  }

  let body: SendPushPayload;
  try {
    body = (await req.json()) as SendPushPayload;
  } catch {
    return jsonResponse({ error: "Invalid JSON payload." }, 400);
  }

  const title = (body.title ?? "").trim();
  const messageBody = (body.body ?? "").trim();
  const targetType = body.target_type;
  const category = body.category ?? "general";

  if (!title || !messageBody || !targetType) {
    return jsonResponse(
      { error: "Fields 'title', 'body', and 'target_type' are required." },
      400
    );
  }

  // Enforce authorization by scope: group/all broadcasts require service or approved admin/teacher
  const isStaff = auth.role === "service" || (auth.isApproved && (auth.role === "admin" || auth.role === "teacher"));
  if (targetType !== "user" && !isStaff) {
    return jsonResponse(
      { error: "Only approved admins or teachers can send group or broadcast notifications." },
      403
    );
  }

  // 1. Persist notification (also broadcasts immediately via Supabase Realtime)
  const { data: inserted, error: insertErr } = await supabaseAdmin
    .from("push_notifications")
    .insert({
      title,
      body: messageBody,
      category,
      action_url: body.action_url ?? null,
      metadata: body.metadata ?? {},
      target_type: targetType,
      target_role: body.target_role ?? null,
      target_department_id: body.target_department_id ?? null,
      target_semester_id: body.target_semester_id ?? null,
      target_user_id: body.target_user_id ?? null,
      target_user_ids: body.target_user_ids ?? [],
      sender_id: auth.actorId,
    })
    .select("id")
    .single();

  if (insertErr || !inserted) {
    return jsonResponse(
      { error: insertErr?.message ?? "Failed to persist notification." },
      500
    );
  }

  // 2. Resolve recipient user IDs for the chosen targeting scope
  const { data: recipientRows, error: rpcErr } = await supabaseAdmin.rpc(
    "resolve_push_recipients",
    {
      p_target_type: targetType,
      p_target_role: body.target_role ?? null,
      p_target_department_id: body.target_department_id ?? null,
      p_target_semester_id: body.target_semester_id ?? null,
      p_target_user_id: body.target_user_id ?? null,
      p_target_user_ids: body.target_user_ids ?? null,
    }
  );

  if (rpcErr) {
    return jsonResponse({ error: rpcErr.message }, 500);
  }

  const rawRecipientIds = ((recipientRows ?? []) as Array<{ user_id: string }>)
    .map((r) => r.user_id)
    .filter(Boolean);
  const recipientIds = Array.from(new Set(rawRecipientIds)).filter((id) => {
    if (!auth.actorId) return true;
    if (targetType === "user" && body.target_user_id === auth.actorId) return true;
    return id !== auth.actorId;
  });

  if (recipientIds.length === 0) {
    return jsonResponse({
      ok: true,
      notification_id: inserted.id,
      recipients_resolved: 0,
      web_sent: 0,
      mobile_sent: 0,
      realtime_broadcast: true,
    });
  }

  // 3. Fetch active subscriptions for resolved recipients
  const { data: subsData } = await supabaseAdmin
    .from("push_subscriptions")
    .select("id, user_id, platform, endpoint, p256dh, auth, fcm_token")
    .in("user_id", recipientIds)
    .eq("is_active", true);

  const subs = (subsData ?? []) as SubscriptionRow[];
  const seenEndpoints = new Set<string>();
  const webSubs = subs.filter((s) => {
    if (s.platform !== "web" || !s.endpoint || !s.p256dh || !s.auth) return false;
    if (seenEndpoints.has(s.endpoint)) return false;
    seenEndpoints.add(s.endpoint);
    return true;
  });
  const mobileSubs = subs.filter((s) => (s.platform === "android" || s.platform === "ios") && s.fcm_token);

  // 4. Dispatch Web Push (VAPID)
  let webSent = 0;
  const expiredSubIds: string[] = [];
  const vapidPublic = Deno.env.get("VAPID_PUBLIC_KEY")?.trim();
  const vapidPrivate = Deno.env.get("VAPID_PRIVATE_KEY")?.trim();
  const vapidSubject = Deno.env.get("VAPID_SUBJECT")?.trim() || "mailto:admin@unicampus.edu";

  if (vapidPublic && vapidPrivate && webSubs.length > 0) {
    webpush.setVapidDetails(vapidSubject, vapidPublic, vapidPrivate);
    const pushPayload = JSON.stringify({
      id: inserted.id,
      title,
      body: messageBody,
      category,
      url: body.action_url ?? "/notices",
    });

    await Promise.all(
      webSubs.map(async (sub) => {
        try {
          await webpush.sendNotification(
            {
              endpoint: sub.endpoint!,
              keys: { p256dh: sub.p256dh!, auth: sub.auth! },
            },
            pushPayload
          );
          webSent++;
        } catch (err: unknown) {
          const statusCode = (err as { statusCode?: number })?.statusCode;
          if (statusCode === 404 || statusCode === 410) {
            expiredSubIds.push(sub.id);
          }
        }
      })
    );
  }

  // 5. Dispatch Mobile Push (FCM) — deduplicated per device token
  const fcmTokens = Array.from(
    new Set(mobileSubs.map((s) => s.fcm_token!.trim()).filter(Boolean))
  );
  const { sent: mobileSent, failedTokens } = await sendFcmLegacyOrHttp(fcmTokens, {
    title,
    body: messageBody,
    action_url: body.action_url,
    category,
    notification_id: inserted.id,
  });

  if (expiredSubIds.length > 0) {
    await supabaseAdmin
      .from("push_subscriptions")
      .update({ is_active: false, updated_at: new Date().toISOString() })
      .in("id", expiredSubIds);
  }
  if (failedTokens.length > 0) {
    await supabaseAdmin
      .from("push_subscriptions")
      .update({ is_active: false, updated_at: new Date().toISOString() })
      .in("fcm_token", failedTokens);
  }

  const totalDelivered = webSent + mobileSent;
  await supabaseAdmin
    .from("push_notifications")
    .update({ delivered_count: totalDelivered })
    .eq("id", inserted.id);

  return jsonResponse({
    ok: true,
    notification_id: inserted.id,
    recipients_resolved: recipientIds.length,
    web_sent: webSent,
    mobile_sent: mobileSent,
    realtime_broadcast: true,
  });
});
