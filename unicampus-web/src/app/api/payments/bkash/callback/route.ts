import { NextRequest, NextResponse } from "next/server";
import { checkRateLimit, getClientRateLimitKey } from "@/lib/scalability/rateLimiter";
import { settleVerifiedStudentPayment } from "@/lib/supabase/paymentSettlement";

export async function GET(req: NextRequest) {
  try {
    const rl = await checkRateLimit(getClientRateLimitKey(req, "pay:bkash:callback"), {
      capacity: 25,
      refillPerSecond: 1,
    });
    if (!rl.allowed) {
      return NextResponse.json(
        { error: "Too many gateway callbacks." },
        { status: 429, headers: rl.headers }
      );
    }

    const { searchParams } = new URL(req.url);
    const paymentID = searchParams.get("paymentID")?.trim() || "";
    const status = (searchParams.get("status")?.trim() || "").toLowerCase();
    const invoiceNo = searchParams.get("invoiceNo")?.trim() || "";
    const invoiceUuid = searchParams.get("invoiceUuid")?.trim() || "";
    const existingPaymentId = searchParams.get("existingPaymentId")?.trim() || "";
    const studentProfileId = searchParams.get("studentProfileId")?.trim() || "";
    const studentId = searchParams.get("studentId")?.trim() || "";
    const semesterName = searchParams.get("semesterName")?.trim() || "";
    const fallbackAmount = Number(searchParams.get("amount") || 0);

    if (status !== "success" || !paymentID) {
      const failStatus = status === "cancel" ? "CANCELLED" : "FAILED";
      const failUrl = new URL(`/payments?status=${failStatus}`, req.url);
      return NextResponse.redirect(failUrl.toString(), 303);
    }

    const baseUrl =
      process.env.BKASH_BASE_URL ||
      "https://tokenized.sandbox.bka.sh/v1.2.0-beta";
    const appKey = process.env.BKASH_APP_KEY;
    const appSecret = process.env.BKASH_APP_SECRET;
    const username = process.env.BKASH_USERNAME;
    const password = process.env.BKASH_PASSWORD;

    if (!appKey || !appSecret || !username || !password) {
      const unconfiguredUrl = new URL("/payments?status=FAILED", req.url);
      return NextResponse.redirect(unconfiguredUrl.toString(), 303);
    }

    // 1. Grant Token
    const tokenRes = await fetch(`${baseUrl}/tokenized/checkout/token/grant`, {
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
    });

    const tokenData = await tokenRes.json().catch(() => ({}));
    if (!tokenRes.ok || !tokenData.id_token) {
      const errUrl = new URL("/payments?status=FAILED", req.url);
      return NextResponse.redirect(errUrl.toString(), 303);
    }

    // 2. Execute Payment & Verify statusCode === "0000"
    const execRes = await fetch(`${baseUrl}/tokenized/checkout/execute`, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        Accept: "application/json",
        Authorization: tokenData.id_token,
        "X-APP-Key": appKey,
      },
      body: JSON.stringify({ paymentID }),
    });

    const execData = await execRes.json().catch(() => ({}));
    if (!execRes.ok || execData.statusCode !== "0000") {
      const failUrl = new URL("/payments?status=FAILED", req.url);
      return NextResponse.redirect(failUrl.toString(), 303);
    }

    const trxID = String(execData.trxID || paymentID);
    const verifiedAmount = Number(execData.amount || fallbackAmount || 0);
    if (!Number.isFinite(verifiedAmount) || verifiedAmount <= 0) {
      const failUrl = new URL("/payments?status=FAILED", req.url);
      return NextResponse.redirect(failUrl.toString(), 303);
    }

    const verifiedInvoiceNo =
      typeof execData.merchantInvoiceNumber === "string" &&
      execData.merchantInvoiceNumber.trim()
        ? execData.merchantInvoiceNumber.trim()
        : invoiceNo || null;

    // 3. Authoritative server-side settlement via service_role
    await settleVerifiedStudentPayment({
      transactionId: trxID,
      gateway: "bKash",
      amount: verifiedAmount,
      invoiceUuid: invoiceUuid || null,
      invoiceNo: verifiedInvoiceNo,
      existingPaymentId: existingPaymentId || null,
      studentProfileId: studentProfileId || null,
      studentId: studentId || null,
      semesterName: semesterName || null,
    });

    const successUrl = new URL("/payments", req.url);
    successUrl.searchParams.set("status", "VALID");
    successUrl.searchParams.set("tran_id", trxID);
    return NextResponse.redirect(successUrl.toString(), 303);
  } catch {
    const errUrl = new URL("/payments?status=FAILED", req.url);
    return NextResponse.redirect(errUrl.toString(), 303);
  }
}
