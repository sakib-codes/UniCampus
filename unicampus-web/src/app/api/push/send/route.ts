import { NextResponse } from "next/server";
import { createSupabaseServerClient } from "@/lib/supabase/server";
import type { SendPushRequest } from "@/lib/pushNotifications";

const VALID_TARGET_TYPES = new Set([
  "all",
  "role",
  "department",
  "semester",
  "user",
  "users",
]);

export async function POST(req: Request) {
  const supabase = await createSupabaseServerClient();
  if (!supabase) {
    return NextResponse.json({
      ok: true,
      mode: "demo",
      recipients_resolved: 1,
    });
  }

  const {
    data: { user },
    error: authError,
  } = await supabase.auth.getUser();
  if (authError || !user) {
    return NextResponse.json({ error: "Unauthorized" }, { status: 401 });
  }

  let body: SendPushRequest;
  try {
    body = (await req.json()) as SendPushRequest;
  } catch {
    return NextResponse.json({ error: "Invalid JSON payload." }, { status: 400 });
  }

  const title = (body.title ?? "").trim();
  const messageBody = (body.body ?? "").trim();
  const targetType = body.target_type;

  if (!title || !messageBody || !VALID_TARGET_TYPES.has(targetType)) {
    return NextResponse.json(
      { error: "Valid 'title', 'body', and 'target_type' are required." },
      { status: 400 }
    );
  }

  // Enforce authorization: non-single-user broadcasts require approved admin or teacher
  if (targetType !== "user") {
    const { data: profile } = await supabase
      .from("profiles")
      .select("role, is_approved")
      .eq("id", user.id)
      .maybeSingle();

    const isStaff =
      profile &&
      Boolean(profile.is_approved) &&
      (profile.role === "admin" || profile.role === "teacher");

    if (!isStaff) {
      return NextResponse.json(
        { error: "Only approved admins or teachers can send group or broadcast notifications." },
        { status: 403 }
      );
    }
  }

  // Try invoking the Supabase send-push Edge Function first (handles Web Push + FCM + DB insert)
  const { data: fnData, error: fnError } = await supabase.functions.invoke("send-push", {
    body: {
      ...body,
      title,
      body: messageBody,
      target_user_id: targetType === "user" ? body.target_user_id || user.id : body.target_user_id ?? null,
    },
  });

  if (!fnError && fnData) {
    return NextResponse.json(fnData);
  }

  // Graceful fallback: insert directly into push_notifications so Supabase Realtime
  // delivers immediately to all online Web & Mobile clients even if Edge Function is not deployed yet
  const { data: inserted, error: insertErr } = await supabase
    .from("push_notifications")
    .insert({
      title,
      body: messageBody,
      category: body.category ?? "general",
      action_url: body.action_url ?? null,
      metadata: body.metadata ?? {},
      target_type: targetType,
      target_role: body.target_role ?? null,
      target_department_id: body.target_department_id ?? null,
      target_semester_id: body.target_semester_id ?? null,
      target_user_id: targetType === "user" ? body.target_user_id || user.id : body.target_user_id ?? null,
      target_user_ids: body.target_user_ids ?? [],
      sender_id: user.id,
    })
    .select("id")
    .single();

  if (insertErr) {
    return NextResponse.json({ error: insertErr.message }, { status: 500 });
  }

  return NextResponse.json({
    ok: true,
    notification_id: inserted.id,
    realtime_broadcast: true,
    fallback: "realtime_only",
  });
}
