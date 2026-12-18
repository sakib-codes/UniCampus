import { NextRequest, NextResponse } from "next/server";
import {
  createMoneybagCheckoutSession,
  getMoneybagConfig,
} from "@/lib/payments/moneybag";
import { checkRateLimit, getClientRateLimitKey } from "@/lib/scalability/rateLimiter";

export async function POST(req: NextRequest) {
  const config = getMoneybagConfig();
  const isSandboxAllowed =
    process.env.NODE_ENV !== "production" ||
    process.env.ALLOW_SANDBOX_PAYMENTS === "true";

  try {
    const rl = await checkRateLimit(getClientRateLimitKey(req, "pay:moneybag:init"), {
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
      amount = 0,
      invoiceId = "",
      invoiceUuid = "",
      existingPaymentId = "",
      studentProfileId = "",
      studentId = "",
      semesterName = "",
      departmentName = "",
      studentName = "UniCampus Student",
      studentEmail = "student@unicampus.edu.bd",
      studentPhone = "+8801700000000",
      source = "web",
    } = body as Record<string, unknown>;
    const isMobileClient = source === "mobile";

    const numericAmount = Number(amount);
    if (!Number.isFinite(numericAmount) || numericAmount < 10 || numericAmount > 1000000) {
      return NextResponse.json(
        { error: "Moneybag requires a payment amount between ৳10 and ৳1,000,000 BDT." },
        { status: 400 }
      );
    }

    // 10..36 chars per Moneybag OrderRequest contract
    const orderId = `MB-${Date.now()}-${Math.floor(1000 + Math.random() * 9000)}`;

    if (config) {
      const forwardedHost = req.headers.get("x-forwarded-host")?.split(",")[0]?.trim();
      const hostHeader = req.headers.get("host")?.trim();
      const proto =
        req.headers.get("x-forwarded-proto")?.split(",")[0]?.trim() ||
        req.nextUrl.protocol.replace(/:$/, "") ||
        "http";
      const resolvedHost = forwardedHost || hostHeader;
      const origin = resolvedHost
        ? `${proto}://${resolvedHost}`
        : req.nextUrl.origin || "http://localhost:3000";
      const buildCallbackUrl = (outcome: "success" | "cancel" | "fail") => {
        const url = new URL(`${origin}/api/payments/moneybag/callback`);
        url.searchParams.set("outcome", outcome);
        url.searchParams.set("order_id", orderId);
        if (isMobileClient) {
          url.searchParams.set("src", "mobile");
        }
        if (outcome === "success") {
          if (typeof invoiceUuid === "string" && invoiceUuid.trim()) {
            url.searchParams.set("inv", invoiceUuid.trim());
          }
          if (typeof existingPaymentId === "string" && existingPaymentId.trim()) {
            url.searchParams.set("pid", existingPaymentId.trim());
          }
          if (typeof studentProfileId === "string" && studentProfileId.trim()) {
            url.searchParams.set("uid", studentProfileId.trim());
          }
          if (
            url.toString().length < 210 &&
            typeof invoiceId === "string" &&
            invoiceId.trim()
          ) {
            url.searchParams.set("no", invoiceId.trim());
          }
          if (
            url.toString().length < 225 &&
            typeof studentId === "string" &&
            studentId.trim()
          ) {
            url.searchParams.set("sid", studentId.trim());
          }
        }
        return url.toString();
      };

      const cleanEmail =
        typeof studentEmail === "string" && studentEmail.includes("@")
          ? studentEmail.trim()
          : "student@unicampus.edu.bd";
      const cleanPhone =
        typeof studentPhone === "string" && studentPhone.trim().length >= 8
          ? studentPhone.trim()
          : "+8801700000000";
      const cleanName =
        typeof studentName === "string" && studentName.trim()
          ? studentName.trim()
          : "UniCampus Student";

      const session = await createMoneybagCheckoutSession(config, {
        orderId,
        amount: numericAmount,
        currency: "BDT",
        description: `UniCampus Fee${invoiceId ? ` (${String(invoiceId)})` : ""}`,
        successUrl: buildCallbackUrl("success"),
        cancelUrl: buildCallbackUrl("cancel"),
        failUrl: buildCallbackUrl("fail"),
        ipnUrl: `${origin}/api/payments/moneybag/webhook`,
        customer: {
          name: cleanName,
          email: cleanEmail,
          phone: cleanPhone,
        },
        metadata: {
          invoice_no: String(invoiceId || ""),
          invoice_uuid: String(invoiceUuid || ""),
          existing_payment_id: String(existingPaymentId || ""),
          student_profile_id: String(studentProfileId || ""),
          student_id: String(studentId || ""),
          semester_name: String(semesterName || ""),
          department_name: String(departmentName || ""),
          merchant_id: config.merchantId || undefined,
        },
      });

      return NextResponse.json({
        gateway: "moneybag",
        mode: "live_sandbox",
        redirectUrl: session.checkoutUrl,
        checkoutUrl: session.checkoutUrl,
        sessionId: session.sessionId,
        expiresAt: session.expiresAt,
        paymentId: orderId,
        tran_id: orderId,
        amount: numericAmount,
        invoiceId: String(invoiceId || ""),
      });
    }

    if (!isSandboxAllowed) {
      return NextResponse.json(
        { error: "Moneybag gateway credentials are not configured in production." },
        { status: 503 }
      );
    }

    return NextResponse.json({
      gateway: "moneybag",
      mode: "interactive_demo",
      paymentId: orderId,
      tran_id: orderId,
      amount: numericAmount,
      invoiceId: String(invoiceId || ""),
    });
  } catch (err: unknown) {
    const msg =
      err instanceof Error ? err.message : "Moneybag checkout initialization failed.";
    return NextResponse.json(
      { error: msg },
      { status: config ? 502 : isSandboxAllowed ? 500 : 503 }
    );
  }
}
