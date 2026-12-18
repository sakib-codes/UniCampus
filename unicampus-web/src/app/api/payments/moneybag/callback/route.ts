import { NextRequest, NextResponse } from "next/server";
import {
  getMoneybagConfig,
  verifyMoneybagTransaction,
} from "@/lib/payments/moneybag";
import { checkRateLimit, getClientRateLimitKey } from "@/lib/scalability/rateLimiter";
import { isSupabaseConfigured } from "@/lib/supabase/client";
import { settleVerifiedStudentPayment } from "@/lib/supabase/paymentSettlement";

export async function GET(req: NextRequest) {
  return handleCallback(req);
}

export async function POST(req: NextRequest) {
  return handleCallback(req);
}

const FAILED_STATUSES = new Set([
  "FAILED",
  "CANCELLED",
  "CANCELED",
  "EXPIRED",
  "REJECTED",
  "REVERSED",
]);

async function handleCallback(req: NextRequest) {
  try {
    const rl = await checkRateLimit(
      getClientRateLimitKey(req, "pay:moneybag:callback"),
      {
        capacity: 25,
        refillPerSecond: 1,
      }
    );
    if (!rl.allowed) {
      return NextResponse.json(
        { error: "Too many gateway callbacks." },
        { status: 429, headers: rl.headers }
      );
    }

    const { searchParams } = new URL(req.url);
    let outcome = (searchParams.get("outcome") || "").trim().toLowerCase();
    let transactionId =
      searchParams.get("transaction_id")?.trim() ||
      searchParams.get("tran_id")?.trim() ||
      searchParams.get("trx_id")?.trim() ||
      searchParams.get("txid")?.trim() ||
      "";
    const expectedOrderId = searchParams.get("order_id")?.trim() || "";
    const invoiceUuid = searchParams.get("inv")?.trim() || "";
    const existingPaymentId = searchParams.get("pid")?.trim() || "";
    const studentProfileId = searchParams.get("uid")?.trim() || "";
    const invoiceNo = searchParams.get("no")?.trim() || "";
    const studentId = searchParams.get("sid")?.trim() || "";

    if (req.method === "POST") {
      const contentType = req.headers.get("content-type") || "";
      if (
        contentType.includes("application/x-www-form-urlencoded") ||
        contentType.includes("multipart/form-data")
      ) {
        const formData = await req.formData();
        if (!transactionId) {
          transactionId =
            formData.get("transaction_id")?.toString().trim() ||
            formData.get("tran_id")?.toString().trim() ||
            "";
        }
        if (!outcome) {
          outcome = formData.get("status")?.toString().trim().toLowerCase() || "";
        }
      } else {
        const json = (await req.json().catch(() => ({}))) as Record<string, unknown>;
        if (!transactionId && typeof json.transaction_id === "string") {
          transactionId = json.transaction_id.trim();
        }
        if (!outcome && typeof json.status === "string") {
          outcome = json.status.trim().toLowerCase();
        }
      }
    }

    if (outcome === "cancel" || outcome === "cancelled" || outcome === "canceled") {
      const cancelUrl = new URL("/payments", req.url);
      cancelUrl.searchParams.set("status", "CANCELLED");
      if (expectedOrderId) cancelUrl.searchParams.set("order_id", expectedOrderId);
      return NextResponse.redirect(cancelUrl.toString(), 303);
    }

    if (outcome === "fail" || outcome === "failed" || !transactionId) {
      const failUrl = new URL("/payments", req.url);
      failUrl.searchParams.set("status", "FAILED");
      if (expectedOrderId) failUrl.searchParams.set("order_id", expectedOrderId);
      return NextResponse.redirect(failUrl.toString(), 303);
    }

    const config = getMoneybagConfig();
    if (!config) {
      return NextResponse.redirect(
        new URL("/payments?status=FAILED", req.url).toString(),
        303
      );
    }

    // Never trust redirect query params as payment proof — verify server-side with Moneybag.
    const verified = await verifyMoneybagTransaction(config, transactionId);

    if (
      !verified.verified ||
      FAILED_STATUSES.has(verified.status) ||
      !Number.isFinite(verified.amount) ||
      verified.amount <= 0
    ) {
      return NextResponse.redirect(
        new URL("/payments?status=FAILED", req.url).toString(),
        303
      );
    }

    if (expectedOrderId && verified.orderId && verified.orderId !== expectedOrderId) {
      return NextResponse.redirect(
        new URL("/payments?status=FAILED", req.url).toString(),
        303
      );
    }

    if (isSupabaseConfigured() && process.env.SUPABASE_SERVICE_ROLE_KEY) {
      await settleVerifiedStudentPayment({
        transactionId: verified.transactionId,
        gateway: "Moneybag",
        amount: verified.amount,
        invoiceUuid: invoiceUuid || null,
        invoiceNo: invoiceNo || null,
        existingPaymentId: existingPaymentId || null,
        studentProfileId: studentProfileId || null,
        studentId: studentId || null,
      });
    }

    const redirectUrl = new URL("/payments", req.url);
    redirectUrl.searchParams.set("status", "VALID");
    redirectUrl.searchParams.set("tran_id", verified.transactionId);
    redirectUrl.searchParams.set("gateway", "moneybag");
    redirectUrl.searchParams.set("amount", String(verified.amount));
    if (invoiceNo) redirectUrl.searchParams.set("invoice_no", invoiceNo);

    return NextResponse.redirect(redirectUrl.toString(), 303);
  } catch {
    return NextResponse.redirect(
      new URL("/payments?status=FAILED", req.url).toString(),
      303
    );
  }
}
