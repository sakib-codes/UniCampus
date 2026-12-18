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
    const isMobile = (searchParams.get("src") || "").trim().toLowerCase() === "mobile";
    const buildRedirect = (
      status: string,
      extra?: Record<string, string | undefined>
    ) => {
      if (!isMobile) {
        const target = new URL("/payments", req.url);
        target.searchParams.set("status", status);
        if (extra) {
          for (const [key, val] of Object.entries(extra)) {
            if (val) target.searchParams.set(key, val);
          }
        }
        return NextResponse.redirect(target.toString(), 303);
      }

      const qs = new URLSearchParams({ status });
      if (extra) {
        for (const [key, val] of Object.entries(extra)) {
          if (val) qs.set(key, val);
        }
      }
      const query = qs.toString();
      const deepLink = `unicampus://payments?${query}`;
      const androidIntent = `intent://payments?${query}#Intent;scheme=unicampus;package=com.unicampus.apps;end`;
      const isOk = status === "VALID";
      const isCancelled = status === "CANCELLED";
      const heading = isOk
        ? "Payment Successful"
        : isCancelled
        ? "Payment Cancelled"
        : "Payment Failed";
      const subtitle = isOk
        ? "Your payment has been verified. Returning you to UniCampus..."
        : isCancelled
        ? "Your payment was cancelled. You can return to UniCampus now."
        : "We could not verify this payment. Please return to UniCampus and try again.";
      const accent = isOk ? "#12A150" : isCancelled ? "#B45309" : "#E5484D";

      const html = `<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width,initial-scale=1" />
  <title>${heading} | UniCampus</title>
  <style>
    body{margin:0;min-height:100dvh;display:flex;align-items:center;justify-content:center;background:#F5F5FA;font-family:-apple-system,BlinkMacSystemFont,"Inter",sans-serif;color:#14141B;padding:24px;box-sizing:border-box}
    .card{width:100%;max-width:380px;background:#fff;border:1px solid #E7E7F0;border-radius:20px;padding:28px 24px;text-align:center}
    .dot{width:48px;height:48px;border-radius:14px;background:${accent}18;color:${accent};display:inline-flex;align-items:center;justify-content:center;font-size:22px;font-weight:700;margin-bottom:14px}
    h1{margin:0 0 8px;font-size:20px;font-weight:600;letter-spacing:-0.02em}
    p{margin:0 0 22px;font-size:14px;line-height:1.5;color:#6B6E80}
    .btn{display:inline-flex;align-items:center;justify-content:center;width:100%;min-height:48px;border-radius:12px;background:#605BFF;color:#fff;font-size:15px;font-weight:600;text-decoration:none;box-sizing:border-box}
  </style>
</head>
<body>
  <div class="card">
    <div class="dot">${isOk ? "✓" : "!"}</div>
    <h1>${heading}</h1>
    <p>${subtitle}</p>
    <a id="open-app" class="btn" href="${deepLink}">Open UniCampus App</a>
  </div>
  <script>
    (function(){
      var isAndroid = /Android/i.test(navigator.userAgent || "");
      var target = isAndroid ? ${JSON.stringify(androidIntent)} : ${JSON.stringify(deepLink)};
      var btn = document.getElementById("open-app");
      if (btn) btn.setAttribute("href", target);
      window.location.replace(target);
    })();
  </script>
</body>
</html>`;

      return new NextResponse(html, {
        status: 200,
        headers: { "content-type": "text/html; charset=utf-8" },
      });
    };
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
      return buildRedirect("CANCELLED", { order_id: expectedOrderId || undefined });
    }

    if (outcome === "fail" || outcome === "failed" || !transactionId) {
      return buildRedirect("FAILED", { order_id: expectedOrderId || undefined });
    }

    const config = getMoneybagConfig();
    if (!config) {
      return buildRedirect("FAILED");
    }

    // Never trust redirect query params as payment proof — verify server-side with Moneybag.
    const verified = await verifyMoneybagTransaction(config, transactionId);

    if (
      !verified.verified ||
      FAILED_STATUSES.has(verified.status) ||
      !Number.isFinite(verified.amount) ||
      verified.amount <= 0
    ) {
      return buildRedirect("FAILED");
    }

    if (expectedOrderId && verified.orderId && verified.orderId !== expectedOrderId) {
      return buildRedirect("FAILED");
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

    return buildRedirect("VALID", {
      tran_id: verified.transactionId,
      gateway: "moneybag",
      amount: String(verified.amount),
      invoice_no: invoiceNo || undefined,
    });
  } catch {
    return NextResponse.redirect(
      new URL("/payments?status=FAILED", req.url).toString(),
      303
    );
  }
}
