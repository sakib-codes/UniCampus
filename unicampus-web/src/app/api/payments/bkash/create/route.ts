import { NextRequest, NextResponse } from "next/server";
import { checkRateLimit, getClientRateLimitKey } from "@/lib/scalability/rateLimiter";

export async function POST(req: NextRequest) {
  const baseUrl =
    process.env.BKASH_BASE_URL ||
    "https://tokenized.sandbox.bka.sh/v1.2.0-beta";
  const appKey = process.env.BKASH_APP_KEY;
  const appSecret = process.env.BKASH_APP_SECRET;
  const username = process.env.BKASH_USERNAME;
  const password = process.env.BKASH_PASSWORD;
  const hasCreds = Boolean(appKey && appSecret && username && password);
  const isSandboxAllowed =
    process.env.NODE_ENV !== "production" ||
    process.env.ALLOW_SANDBOX_PAYMENTS === "true";

  try {
    const rl = await checkRateLimit(getClientRateLimitKey(req, "pay:bkash:create"), {
      capacity: 15,
      refillPerSecond: 0.5,
    });
    if (!rl.allowed) {
      return NextResponse.json(
        { error: "Too many payment attempts. Please wait a moment and retry." },
        { status: 429, headers: rl.headers }
      );
    }

    const body = await req.json().catch(() => ({}));
    const {
      invoiceId = "INV-2026-0622",
      invoiceUuid = "",
      existingPaymentId = "",
      amount = 23500,
      payerReference = "01770771960",
      studentProfileId = "",
      studentId = "",
      semesterName = "",
    } = body;

    const numericAmount = Number(amount);
    if (!Number.isFinite(numericAmount) || numericAmount <= 0) {
      return NextResponse.json(
        { error: "Invalid payment amount." },
        { status: 400 }
      );
    }

    if (hasCreds && appKey && appSecret && username && password) {
      // 1. Grant Token
      const tokenRes = await fetch(
        `${baseUrl}/tokenized/checkout/token/grant`,
        {
          method: "POST",
          headers: {
            "Content-Type": "application/json",
            Accept: "application/json",
            username,
            password,
          },
          body: JSON.stringify({
            app_key: appKey,
            app_secret: appSecret,
          }),
        }
      );

      const tokenData = await tokenRes.json().catch(() => ({}));
      if (!tokenRes.ok || !tokenData.id_token) {
        return NextResponse.json(
          {
            error: tokenData.statusMessage || "Failed to grant bKash token",
          },
          { status: 502 }
        );
      }

      // 2. Create Checkout Session with callback metadata
      const origin = req.nextUrl.origin || "http://localhost:3000";
      const callbackUrl = new URL(`${origin}/api/payments/bkash/callback`);
      callbackUrl.searchParams.set("invoiceNo", String(invoiceId));
      if (invoiceUuid) callbackUrl.searchParams.set("invoiceUuid", String(invoiceUuid));
      if (existingPaymentId) {
        callbackUrl.searchParams.set("existingPaymentId", String(existingPaymentId));
      }
      if (studentProfileId) {
        callbackUrl.searchParams.set("studentProfileId", String(studentProfileId));
      }
      if (studentId) callbackUrl.searchParams.set("studentId", String(studentId));
      if (semesterName) callbackUrl.searchParams.set("semesterName", String(semesterName));
      callbackUrl.searchParams.set("amount", String(numericAmount));

      const createRes = await fetch(`${baseUrl}/tokenized/checkout/create`, {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          Accept: "application/json",
          Authorization: tokenData.id_token,
          "X-APP-Key": appKey,
        },
        body: JSON.stringify({
          mode: "0011",
          payerReference: payerReference || "01770771960",
          callbackURL: callbackUrl.toString(),
          amount: String(numericAmount),
          currency: "BDT",
          intent: "sale",
          merchantInvoiceNumber: invoiceId,
        }),
      });

      const createData = await createRes.json().catch(() => ({}));
      if (createRes.ok && createData.paymentID && createData.bkashURL) {
        return NextResponse.json({
          gateway: "bkash",
          mode: "live_sandbox",
          paymentID: createData.paymentID,
          bkashURL: createData.bkashURL,
          redirectUrl: createData.bkashURL,
          amount: numericAmount,
          invoiceId,
        });
      }

      return NextResponse.json(
        {
          error:
            createData.statusMessage ||
            "Failed to create bKash tokenized checkout session.",
        },
        { status: 502 }
      );
    }

    if (!isSandboxAllowed) {
      return NextResponse.json(
        {
          error:
            "bKash gateway credentials are not configured in production.",
        },
        { status: 503 }
      );
    }

    // Explicit interactive sandbox mode for local dev/non-production
    const paymentId = `TR-BKASH-${Date.now()}`;
    return NextResponse.json({
      gateway: "bkash",
      mode: "interactive_demo",
      paymentID: paymentId,
      paymentId,
      amount: numericAmount,
      invoiceId,
    });
  } catch (err: unknown) {
    const msg =
      err instanceof Error ? err.message : "Internal Server Error";
    return NextResponse.json(
      { error: msg },
      { status: hasCreds ? 502 : isSandboxAllowed ? 500 : 503 }
    );
  }
}
