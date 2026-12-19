import { NextRequest, NextResponse } from "next/server";
import {
  getMoneybagConfig,
  verifyMoneybagTransaction,
  verifyMoneybagWebhookSignature,
} from "@/lib/payments/moneybag";
import { isSupabaseConfigured } from "@/lib/supabase/client";
import {
  settleVerifiedIdCardReissuePayment,
  settleVerifiedStudentPayment,
} from "@/lib/supabase/paymentSettlement";

// Bounded in-memory event ID deduplication for webhook retries
const processedEventIds = new Set<string>();
const MAX_TRACKED_EVENTS = 1000;

function trackEventId(eventId: string) {
  if (processedEventIds.size >= MAX_TRACKED_EVENTS) {
    const first = processedEventIds.values().next().value;
    if (first) processedEventIds.delete(first);
  }
  processedEventIds.add(eventId);
}

export async function POST(req: NextRequest) {
  const config = getMoneybagConfig();
  if (!config || !config.webhookSecret) {
    return NextResponse.json(
      { error: "Moneybag webhook secret is not configured." },
      { status: 503 }
    );
  }

  // Capture unmodified raw body before JSON parsing
  const rawBody = await req.text();
  const signature = req.headers.get("x-webhook-signature");
  const timestamp = req.headers.get("x-webhook-timestamp");
  const eventType = req.headers.get("x-webhook-event-type") || "";
  const eventId = req.headers.get("x-webhook-event-id") || "";

  const sigCheck = verifyMoneybagWebhookSignature({
    rawBody,
    signatureHeader: signature,
    timestampHeader: timestamp,
    secret: config.webhookSecret,
  });

  if (!sigCheck.valid) {
    return NextResponse.json(
      { error: sigCheck.reason || "Invalid webhook signature." },
      { status: 401 }
    );
  }

  if (eventId && processedEventIds.has(eventId)) {
    return NextResponse.json({ received: true, deduplicated: true });
  }

  let payload: Record<string, unknown> = {};
  try {
    payload = JSON.parse(rawBody) as Record<string, unknown>;
  } catch {
    return NextResponse.json({ error: "Invalid JSON payload." }, { status: 400 });
  }

  if (eventId) {
    trackEventId(eventId);
  }

  const data =
    payload.data && typeof payload.data === "object"
      ? (payload.data as Record<string, unknown>)
      : payload;

  const transactionId =
    typeof data.transaction_id === "string" ? data.transaction_id.trim() : "";

  const normalizedType = eventType.toLowerCase();
  const isPaymentSuccessEvent =
    normalizedType.includes("payment.success") ||
    normalizedType.includes("payment.completed") ||
    normalizedType.includes("payment.verified");

  if (!isPaymentSuccessEvent || !transactionId) {
    // Unknown or non-settlement events are acknowledged cleanly per Moneybag contract
    return NextResponse.json({ received: true, ignored: true });
  }

  try {
    const verified = await verifyMoneybagTransaction(config, transactionId);
    if (!verified.verified || verified.amount <= 0) {
      return NextResponse.json({ received: true, verified: false });
    }

    const metadata =
      data.metadata && typeof data.metadata === "object"
        ? (data.metadata as Record<string, unknown>)
        : {};

    if (isSupabaseConfigured() && process.env.SUPABASE_SERVICE_ROLE_KEY) {
      const idCardRequestId =
        typeof metadata.id_card_request_id === "string"
          ? metadata.id_card_request_id.trim()
          : "";
      if (idCardRequestId) {
        await settleVerifiedIdCardReissuePayment({
          idCardRequestId,
          transactionId: verified.transactionId,
          amount: verified.amount,
          gateway: "Moneybag",
        });
      } else {
        await settleVerifiedStudentPayment({
          transactionId: verified.transactionId,
          gateway: "Moneybag",
          amount: verified.amount,
          invoiceUuid:
            typeof metadata.invoice_uuid === "string" ? metadata.invoice_uuid : null,
          invoiceNo:
            typeof metadata.invoice_no === "string" ? metadata.invoice_no : null,
          existingPaymentId:
            typeof metadata.existing_payment_id === "string"
              ? metadata.existing_payment_id
              : null,
          studentProfileId:
            typeof metadata.student_profile_id === "string"
              ? metadata.student_profile_id
              : null,
          studentId:
            typeof metadata.student_id === "string" ? metadata.student_id : null,
          semesterName:
            typeof metadata.semester_name === "string" ? metadata.semester_name : null,
          departmentName:
            typeof metadata.department_name === "string"
              ? metadata.department_name
              : null,
        });
      }
    }

    return NextResponse.json({ received: true, verified: true });
  } catch (err) {
    return NextResponse.json(
      {
        error:
          err instanceof Error ? err.message : "Failed to reconcile Moneybag webhook.",
      },
      { status: 500 }
    );
  }
}
