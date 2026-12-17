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

async function sendFcmLegacyOrHttp(
  tokens: string[],
  payload: { title: string; body: string; action_url?: string; category: string; notification_id: string }
): Promise<{ sent: number; failedTokens: string[] }> {
  const fcmServerKey = Deno.env.get("FCM_SERVER_KEY")?.trim();
  const fcmAccessToken = Deno.env.get("FCM_OAUTH_ACCESS_TOKEN")?.trim();
  const fcmProjectId = Deno.env.get("FCM_PROJECT_ID")?.trim();

  if (tokens.length === 0) return { sent: 0, failedTokens: [] };

  let sent = 0;
  const failedTokens: string[] = [];

  if (fcmProjectId && fcmAccessToken) {
    // FCM HTTP v1 API
    for (const token of tokens) {
      try {
        const res = await fetch(
          `https://fcm.googleapis.com/v1/projects/${fcmProjectId}/messages:send`,
          {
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
                android: { priority: "high" },
              },
            }),
          }
        );
        if (res.ok) {
          sent++;
        } else if (res.status === 404 || res.status === 400) {
          failedTokens.push(token);
        }
      } catch {
        // Network error — keep token active for retry
      }
    }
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
            notification: { title: payload.title, body: payload.body },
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

  const recipientIds = ((recipientRows ?? []) as Array<{ user_id: string }>)
    .map((r) => r.user_id)
    .filter(Boolean);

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
  const webSubs = subs.filter((s) => s.platform === "web" && s.endpoint && s.p256dh && s.auth);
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

  // 5. Dispatch Mobile Push (FCM)
  const fcmTokens = mobileSubs.map((s) => s.fcm_token!).filter(Boolean);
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
