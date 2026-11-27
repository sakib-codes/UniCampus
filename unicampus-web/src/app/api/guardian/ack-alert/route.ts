import { NextRequest, NextResponse } from "next/server";
import { checkRateLimit, getClientRateLimitKey } from "@/lib/scalability/rateLimiter";
import { getSupabaseServerClient } from "@/lib/supabase/client";

const UUID_REGEX =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;

export async function POST(req: NextRequest) {
  try {
    const rl = await checkRateLimit(getClientRateLimitKey(req, "guardian:ack"), {
      capacity: 20,
      refillPerSecond: 0.5,
    });
    if (!rl.allowed) {
      return NextResponse.json(
        { error: "Too many alert acknowledgement requests. Please wait a moment." },
        { status: 429, headers: rl.headers }
      );
    }

    const serviceKey = process.env.SUPABASE_SERVICE_ROLE_KEY;
    const supabaseAdmin = getSupabaseServerClient();
    if (!serviceKey || !supabaseAdmin) {
      return NextResponse.json(
        {
          error:
            "Guardian alert acknowledgement requires SUPABASE_SERVICE_ROLE_KEY in server configuration.",
        },
        { status: 503 }
      );
    }

    const body = (await req.json().catch(() => ({}))) as {
      alertId?: string;
      phone?: string;
    };
    const alertId = typeof body.alertId === "string" ? body.alertId.trim() : "";
    const rawPhone = typeof body.phone === "string" ? body.phone.trim() : "";
    const digits = rawPhone.replace(/\D/g, "");

    if (!UUID_REGEX.test(alertId)) {
      return NextResponse.json(
        { error: "Valid alert ID is required." },
        { status: 400 }
      );
    }

    if (digits.length < 10) {
      return NextResponse.json(
        { error: "Valid 10+ digit guardian phone number is required." },
        { status: 400 }
      );
    }

    const tail = digits.slice(-10);

    const { data: alertRow, error: alertErr } = await supabaseAdmin
      .from("absent_alerts")
      .select("id, student_profile_id, guardian_phone, is_acknowledged")
      .eq("id", alertId)
      .maybeSingle();

    if (alertErr) {
      return NextResponse.json(
        { error: alertErr.message || "Failed to load absent alert." },
        { status: 500 }
      );
    }

    if (!alertRow) {
      return NextResponse.json(
        { error: "Absent alert record not found." },
        { status: 404 }
      );
    }

    const alertPhoneDigits = (alertRow.guardian_phone || "").replace(/\D/g, "");
    let authorized =
      alertPhoneDigits.length >= 10 && alertPhoneDigits.endsWith(tail);

    if (!authorized && alertRow.student_profile_id) {
      const { data: studentRow } = await supabaseAdmin
        .from("profiles")
        .select("father_phone, mother_phone, emergency_phone")
        .eq("id", alertRow.student_profile_id)
        .maybeSingle();

      if (studentRow) {
        const linkedPhones = [
          studentRow.father_phone,
          studentRow.mother_phone,
          studentRow.emergency_phone,
        ];
        authorized = linkedPhones.some((ph) => {
          const phDigits = typeof ph === "string" ? ph.replace(/\D/g, "") : "";
          return phDigits.length >= 10 && phDigits.endsWith(tail);
        });
      }
    }

    if (!authorized) {
      return NextResponse.json(
        { error: "Phone number does not match the guardian on file for this alert." },
        { status: 403 }
      );
    }

    const { error: updateErr } = await supabaseAdmin
      .from("absent_alerts")
      .update({ is_acknowledged: true })
      .eq("id", alertId);

    if (updateErr) {
      return NextResponse.json(
        { error: updateErr.message || "Failed to acknowledge absent alert." },
        { status: 500 }
      );
    }

    return NextResponse.json({ ok: true, alertId });
  } catch (err) {
    return NextResponse.json(
      {
        error:
          err instanceof Error
            ? err.message
            : "Unexpected error acknowledging absent alert.",
      },
      { status: 500 }
    );
  }
}
