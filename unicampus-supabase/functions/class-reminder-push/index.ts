import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2";
import webpush from "npm:web-push@3.6.7";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type, x-cron-secret",
  "Access-Control-Allow-Methods": "POST, GET, OPTIONS",
};

interface ServiceAccount {
  project_id: string;
  client_email: string;
  private_key: string;
}

interface RoutineRow {
  id: string;
  subject_code: string;
  subject_title: string;
  day_of_week: number;
  start_time: string;
  end_time: string;
  room: string;
  section: string | null;
  teacher_id: string | null;
  teacher_name: string | null;
  department_name: string | null;
  semester_name: string | null;
}

interface ProfileRow {
  id: string;
  role: string;
  department_id: string | null;
  semester_id: string | null;
  section_name: string | null;
  departments?: { name?: string | null; code?: string | null } | null;
  semesters?: { name?: string | null } | null;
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

async function authorizeCaller(
  req: Request,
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
  if (
    matchesAnySecret(bearerToken, validSecrets) ||
    matchesAnySecret(apiKeyHeader, validSecrets)
  ) {
    return { ok: true, actorId: null, mode: "service" };
  }
  if (!bearerToken) {
    return { ok: false, status: 401, error: "Unauthorized" };
  }

  const { data: userData, error: userErr } = await supabaseAdmin.auth.getUser(bearerToken);
  if (userErr || !userData?.user) {
    return { ok: false, status: 401, error: "Unauthorized" };
  }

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

function getDhakaNow(): { dateStr: string; dayOfWeek: number; minutesOfDay: number } {
  const nowUtc = new Date();
  const dhakaMs = nowUtc.getTime() + 6 * 60 * 60 * 1000;
  const dhaka = new Date(dhakaMs);
  const year = dhaka.getUTCFullYear();
  const month = String(dhaka.getUTCMonth() + 1).padStart(2, "0");
  const day = String(dhaka.getUTCDate()).padStart(2, "0");
  return {
    dateStr: `${year}-${month}-${day}`,
    dayOfWeek: dhaka.getUTCDay(), // 0=Sun..6=Sat
    minutesOfDay: dhaka.getUTCHours() * 60 + dhaka.getUTCMinutes(),
  };
}

function parseStartMinutes(raw: string | null | undefined): number | null {
  if (!raw) return null;
  const match = raw.trim().toUpperCase().match(/^(\d{1,2}):(\d{2})(?:\s*(AM|PM))?$/);
  if (!match) return null;
  let hours = Number(match[1]);
  const minutes = Number(match[2]);
  const meridiem = match[3];
  if (!Number.isFinite(hours) || !Number.isFinite(minutes) || minutes < 0 || minutes > 59) {
    return null;
  }
  if (meridiem === "PM" && hours < 12) hours += 12;
  else if (meridiem === "AM" && hours === 12) hours = 0;
  else if (!meridiem && hours >= 1 && hours <= 6) hours += 12;
  if (hours < 0 || hours > 23) return null;
  return hours * 60 + minutes;
}

function deriveSectionSlug(raw: string | null | undefined): string {
  return (raw ?? "")
    .trim()
    .toLowerCase()
    .replace(/^section\s+/i, "")
    .replace(/^sec\.?\s*/i, "")
    .replace(/[^a-z0-9]+/g, "")
    .trim();
}

function normalizeCourseCode(raw: string | null | undefined): string {
  return (raw ?? "").trim().toUpperCase().replace(/[^A-Z0-9]/g, "");
}

function base64UrlEncode(input: Uint8Array | string): string {
  const bytes = typeof input === "string" ? new TextEncoder().encode(input) : input;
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
  if (!res.ok) throw new Error(`OAuth token error: ${res.status}`);
  const data = (await res.json()) as { access_token?: string };
  if (!data.access_token) throw new Error("Missing access_token");
  return data.access_token;
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (req.method !== "POST" && req.method !== "GET") {
    return jsonResponse({ error: "Method not allowed" }, 405);
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL")?.trim() ?? "";
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")?.trim() ?? "";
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

  const { dateStr, dayOfWeek, minutesOfDay } = getDhakaNow();

  const { data: routinesData, error: rtnErr } = await supabaseAdmin
    .from("class_routines")
    .select(
      "id, subject_code, subject_title, day_of_week, start_time, end_time, room, section, teacher_id, teacher_name, department_name, semester_name"
    )
    .eq("day_of_week", dayOfWeek);

  if (rtnErr) {
    return jsonResponse({ error: rtnErr.message }, 500);
  }

  const upcoming = ((routinesData ?? []) as RoutineRow[]).filter((r) => {
    const startMin = parseStartMinutes(r.start_time);
    if (startMin === null) return false;
    const diff = startMin - minutesOfDay;
    return diff >= 8 && diff <= 12;
  });

  if (upcoming.length === 0) {
    return jsonResponse({
      ok: true,
      date: dateStr,
      day_of_week: dayOfWeek,
      matched_routines: 0,
      dispatched: 0,
    });
  }

  // Load approved active students + advising approvals once for recipient matching
  const [{ data: studentRows }, { data: advisingRows }] = await Promise.all([
    supabaseAdmin
      .from("profiles")
      .select(
        "id, role, department_id, semester_id, section_name, departments:department_id(name, code), semesters:semester_id(name)"
      )
      .eq("role", "student")
      .eq("is_approved", true)
      .eq("account_status", "active"),
    supabaseAdmin
      .from("advising_submissions")
      .select("student_profile_id, status, items")
      .in("status", ["approved", "submitted"]),
  ]);

  const students = (studentRows ?? []) as ProfileRow[];
  const advisedByStudent = new Map<string, Set<string>>();
  for (const sub of (advisingRows ?? []) as Array<{
    student_profile_id?: string | null;
    items?: Array<{ courseCode?: string; course_code?: string; sectionId?: string; section_id?: string }>;
  }>) {
    const pid = sub.student_profile_id ?? "";
    if (!pid || !Array.isArray(sub.items)) continue;
    let set = advisedByStudent.get(pid);
    if (!set) {
      set = new Set<string>();
      advisedByStudent.set(pid, set);
    }
    for (const item of sub.items) {
      const code = normalizeCourseCode(item.courseCode ?? item.course_code);
      if (code) set.add(code);
    }
  }

  const vapidPublic = Deno.env.get("VAPID_PUBLIC_KEY")?.trim();
  const vapidPrivate = Deno.env.get("VAPID_PRIVATE_KEY")?.trim();
  const vapidSubject = Deno.env.get("VAPID_SUBJECT")?.trim() || "mailto:admin@unicampus.edu";
  if (vapidPublic && vapidPrivate) {
    webpush.setVapidDetails(vapidSubject, vapidPublic, vapidPrivate);
  }

  let fcmProjectId = Deno.env.get("FCM_PROJECT_ID")?.trim() ?? "";
  let fcmAccessToken = Deno.env.get("FCM_OAUTH_ACCESS_TOKEN")?.trim() ?? "";
  const saRaw = Deno.env.get("FIREBASE_SERVICE_ACCOUNT_JSON")?.trim() ?? "";
  if (saRaw) {
    try {
      const sa = JSON.parse(saRaw) as ServiceAccount;
      if (sa.project_id && sa.client_email && sa.private_key) {
        fcmProjectId = sa.project_id;
        fcmAccessToken = await getGoogleAccessToken(sa);
      }
    } catch {
      // Fallback to explicit env tokens if provided
    }
  }

  let dispatched = 0;
  let webSentTotal = 0;
  let mobileSentTotal = 0;

  for (const routine of upcoming) {
    // Idempotency lock: insert once per (routine_id, reminder_date)
    const { data: lockRow, error: lockErr } = await supabaseAdmin
      .from("class_reminder_dispatches")
      .insert({ routine_id: routine.id, reminder_date: dateStr })
      .select("routine_id")
      .maybeSingle();

    if (lockErr || !lockRow) {
      continue; // Already dispatched today
    }

    const routineDept = (routine.department_name ?? "").trim().toLowerCase();
    const routineSem = (routine.semester_name ?? "").trim().toLowerCase();
    const routineSec = deriveSectionSlug(routine.section);
    const normCode = normalizeCourseCode(routine.subject_code);

    const recipientSet = new Set<string>();
    if (routine.teacher_id) {
      recipientSet.add(routine.teacher_id);
    }

    for (const st of students) {
      const advised = advisedByStudent.get(st.id);
      if (advised && normCode && advised.has(normCode)) {
        recipientSet.add(st.id);
        continue;
      }

      const stDeptName = (st.departments?.name ?? "").trim().toLowerCase();
      const stDeptCode = (st.departments?.code ?? "").trim().toLowerCase();
      const deptMatch =
        !routineDept ||
        stDeptName === routineDept ||
        stDeptCode === routineDept ||
        (stDeptCode && routineDept.includes(stDeptCode)) ||
        (stDeptName && stDeptName.includes(routineDept));
      if (!deptMatch) continue;

      const stSem = (st.semesters?.name ?? "").trim().toLowerCase();
      const semMatch =
        !routineSem ||
        !stSem ||
        stSem === routineSem ||
        stSem.split(" ")[0] === routineSem.split(" ")[0];
      if (!semMatch) continue;

      const stSec = deriveSectionSlug(st.section_name);
      const secMatch = !routineSec || routineSec === "general" || !stSec || stSec === routineSec;
      if (!secMatch) continue;

      recipientSet.add(st.id);
    }

    const recipientIds = Array.from(recipientSet);
    if (recipientIds.length === 0) continue;

    const tag = `class-reminder-${routine.id}-${dateStr}`;
    const title = `Class in 10 min · ${routine.subject_code}`;
    const body = `${routine.subject_title} starts at ${routine.start_time} in ${routine.room}${
      routine.section ? ` (${routine.section})` : ""
    }`;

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
    const fcmTokens = Array.from(
      new Set(
        subs
          .filter((s) => (s.platform === "android" || s.platform === "ios") && s.fcm_token)
          .map((s) => s.fcm_token!.trim())
          .filter(Boolean)
      )
    );

    if (vapidPublic && vapidPrivate && webSubs.length > 0) {
      const payload = JSON.stringify({
        id: tag,
        title,
        body,
        category: "routine",
        url: "/routine",
      });
      await Promise.all(
        webSubs.map(async (sub) => {
          try {
            await webpush.sendNotification(
              {
                endpoint: sub.endpoint!,
                keys: { p256dh: sub.p256dh!, auth: sub.auth! },
              },
              payload
            );
            webSentTotal++;
          } catch {
            // Ignore transient web push errors
          }
        })
      );
    }

    if (fcmProjectId && fcmAccessToken && fcmTokens.length > 0) {
      const endpoint = `https://fcm.googleapis.com/v1/projects/${fcmProjectId}/messages:send`;
      await Promise.all(
        fcmTokens.map(async (token) => {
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
                  notification: { title, body },
                  data: {
                    action_url: "/routine",
                    category: "routine",
                    notification_id: tag,
                    course_code: routine.subject_code,
                  },
                  android: {
                    priority: "HIGH",
                    notification: {
                      channel_id: "unicampus_class_reminders",
                      sound: "default",
                      visibility: "PUBLIC",
                      tag,
                    },
                  },
                  apns: {
                    headers: {
                      "apns-priority": "10",
                      "apns-collapse-id": tag,
                    },
                    payload: {
                      aps: {
                        alert: { title, body },
                        sound: "default",
                      },
                    },
                  },
                },
              }),
            });
            if (res.ok) mobileSentTotal++;
          } catch {
            // Ignore transient FCM error
          }
        })
      );
    }

    dispatched++;
  }

  return jsonResponse({
    ok: true,
    date: dateStr,
    day_of_week: dayOfWeek,
    matched_routines: upcoming.length,
    dispatched,
    web_sent: webSentTotal,
    mobile_sent: mobileSentTotal,
  });
});
