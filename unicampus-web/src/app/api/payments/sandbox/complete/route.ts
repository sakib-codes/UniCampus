import { NextRequest, NextResponse } from "next/server";
import { checkRateLimit, getClientRateLimitKey } from "@/lib/scalability/rateLimiter";
import { getSupabaseServerClient, isSupabaseConfigured } from "@/lib/supabase/client";
import { createSupabaseServerClient } from "@/lib/supabase/server";
import {
  settleVerifiedStudentPayment,
  type SettlementInvoicePayload,
} from "@/lib/supabase/paymentSettlement";

const UUID_RE =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;

export async function POST(req: NextRequest) {
  const isSandboxAllowed =
    process.env.NODE_ENV !== "production" ||
    process.env.ALLOW_SANDBOX_PAYMENTS === "true";

  if (!isSandboxAllowed) {
    return NextResponse.json(
      { error: "Sandbox payment settlement is disabled in production." },
      { status: 403 }
    );
  }

  try {
    const rl = await checkRateLimit(getClientRateLimitKey(req, "pay:sandbox:complete"), {
      capacity: 15,
      refillPerSecond: 0.5,
    });
    if (!rl.allowed) {
      return NextResponse.json(
        { error: "Too many settlement requests. Please wait and retry." },
        { status: 429, headers: rl.headers }
      );
    }

    if (!isSupabaseConfigured()) {
      return NextResponse.json(
        { error: "Live Supabase backend is not configured." },
        { status: 503 }
      );
    }

    const supabase = await createSupabaseServerClient();
    if (!supabase) {
      return NextResponse.json(
        { error: "Supabase server authentication client unavailable." },
        { status: 503 }
      );
    }

    const {
      data: { user },
      error: authError,
    } = await supabase.auth.getUser();

    if (authError || !user) {
      return NextResponse.json(
        { error: "Authentication required to complete sandbox payment." },
        { status: 401 }
      );
    }

    const body = await req.json().catch(() => ({}));
    const gatewayRaw = String(body.gateway || "").toLowerCase();
    const gateway: "bKash" | "SSLCommerz" | "Moneybag" =
      gatewayRaw === "moneybag"
        ? "Moneybag"
        : gatewayRaw === "sslcommerz"
        ? "SSLCommerz"
        : "bKash";

    const amount = Number(body.amount || 0);
    if (!Number.isFinite(amount) || amount <= 0) {
      return NextResponse.json(
        { error: "Payment amount must be greater than 0." },
        { status: 400 }
      );
    }

    const requestedProfileId =
      typeof body.studentProfileId === "string" ? body.studentProfileId.trim() : "";
    if (requestedProfileId && requestedProfileId !== user.id) {
      return NextResponse.json(
        { error: "Forbidden: cannot settle payment for another student account." },
        { status: 403 }
      );
    }

    const invoiceUuid =
      typeof body.invoiceUuid === "string" ? body.invoiceUuid.trim() : "";
    const invoiceNo =
      typeof body.invoiceNo === "string" ? body.invoiceNo.trim() : "";
    const existingPaymentId =
      typeof body.existingPaymentId === "string"
        ? body.existingPaymentId.trim()
        : "";

    const adminClient = getSupabaseServerClient();
    if (!adminClient) {
      return NextResponse.json(
        { error: "Supabase service role client unavailable." },
        { status: 503 }
      );
    }

    if (existingPaymentId && UUID_RE.test(existingPaymentId)) {
      const { data: payRow, error: payErr } = await adminClient
        .from("payments")
        .select("id, user_id")
        .eq("id", existingPaymentId)
        .maybeSingle();
      if (payErr) {
        return NextResponse.json({ error: payErr.message }, { status: 500 });
      }
      if (payRow && String(payRow.user_id || "") !== user.id) {
        return NextResponse.json(
          { error: "Forbidden: cannot settle payment owned by another student." },
          { status: 403 }
        );
      }
    }

    if (invoiceUuid && UUID_RE.test(invoiceUuid)) {
      const { data: invRow, error: invErr } = await adminClient
        .from("student_invoices")
        .select("id, student_profile_id")
        .eq("id", invoiceUuid)
        .maybeSingle();
      if (invErr) {
        return NextResponse.json({ error: invErr.message }, { status: 500 });
      }
      if (invRow && String(invRow.student_profile_id || "") !== user.id) {
        return NextResponse.json(
          { error: "Forbidden: cannot settle invoice owned by another student." },
          { status: 403 }
        );
      }
    }

    if (invoiceNo) {
      const { data: invByNo, error: invNoErr } = await adminClient
        .from("student_invoices")
        .select("id, student_profile_id")
        .eq("invoice_no", invoiceNo)
        .maybeSingle();
      if (invNoErr) {
        return NextResponse.json({ error: invNoErr.message }, { status: 500 });
      }
      if (invByNo && String(invByNo.student_profile_id || "") !== user.id) {
        return NextResponse.json(
          { error: "Forbidden: cannot settle invoice owned by another student." },
          { status: 403 }
        );
      }
    }

    const dateTag = new Date().toISOString().slice(0, 10).replace(/-/g, "");
    const randomSuffix = Math.floor(1000 + Math.random() * 9000);
    const trxId =
      typeof body.trxId === "string" && body.trxId.trim()
        ? body.trxId.trim()
        : `TXN-${dateTag}-${randomSuffix}`;

    const invoicePayload =
      body.invoicePayload && typeof body.invoicePayload === "object"
        ? (body.invoicePayload as SettlementInvoicePayload)
        : null;

    const settled = await settleVerifiedStudentPayment({
      transactionId: trxId,
      gateway,
      amount,
      invoiceUuid: invoiceUuid || null,
      invoiceNo: invoiceNo || null,
      existingPaymentId: existingPaymentId || null,
      studentProfileId: user.id,
      studentId:
        typeof body.studentId === "string" ? body.studentId.trim() || null : null,
      studentName:
        typeof body.studentName === "string" ? body.studentName.trim() || null : null,
      departmentName:
        typeof body.departmentName === "string"
          ? body.departmentName.trim() || null
          : null,
      semesterName:
        typeof body.semesterName === "string"
          ? body.semesterName.trim() || null
          : null,
      billingPeriod:
        typeof body.billingPeriod === "string"
          ? body.billingPeriod.trim() || null
          : null,
      enrolledCredits:
        typeof body.enrolledCredits === "number" ? body.enrolledCredits : null,
      perCreditRate:
        typeof body.perCreditRate === "number" ? body.perCreditRate : null,
      invoicePayload,
    });

    return NextResponse.json({
      ok: true,
      alreadySettled: settled.alreadySettled,
      transaction: settled.transaction,
      invoice: settled.invoice,
      financialHoldCleared: settled.financialHoldCleared,
    });
  } catch (err: unknown) {
    const msg =
      err instanceof Error ? err.message : "Sandbox settlement failed.";
    return NextResponse.json({ error: msg }, { status: 500 });
  }
}
