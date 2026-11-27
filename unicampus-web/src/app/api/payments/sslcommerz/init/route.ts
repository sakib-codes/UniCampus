import { NextRequest, NextResponse } from "next/server";
import { checkRateLimit, getClientRateLimitKey } from "@/lib/scalability/rateLimiter";

export async function POST(req: NextRequest) {
  const storeId =
    process.env.SSLCOMMERZ_STORE_ID || process.env.SSLCZ_STORE_ID;
  const storePasswd =
    process.env.SSLCOMMERZ_STORE_PASSWD || process.env.SSLCZ_STORE_PASSWD;
  const isLive =
    (process.env.SSLCOMMERZ_IS_LIVE || process.env.SSLCZ_IS_LIVE) === "true";
  const hasCreds = Boolean(storeId && storePasswd);
  const isSandboxAllowed =
    process.env.NODE_ENV !== "production" ||
    process.env.ALLOW_SANDBOX_PAYMENTS === "true";

  try {
    const rl = await checkRateLimit(getClientRateLimitKey(req, "pay:sslcz:init"), {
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
      amount = 23500,
      invoiceId = "INV-2026-0622",
      invoiceUuid = "",
      existingPaymentId = "",
      studentProfileId = "",
      studentId = "",
      semesterName = "",
      studentName = "Sakib Ahmed",
      studentEmail = "sakib.cse@unicampus.edu",
    } = body;

    const numericAmount = Number(amount);
    if (!Number.isFinite(numericAmount) || numericAmount <= 0) {
      return NextResponse.json(
        { error: "Invalid payment amount." },
        { status: 400 }
      );
    }

    const sslczUrl = isLive
      ? "https://securepay.sslcommerz.com/gwprocess/v4/api.php"
      : "https://sandbox.sslcommerz.com/gwprocess/v4/api.php";

    const tran_id = `SSLCZ-${Date.now()}-${Math.floor(1000 + Math.random() * 9000)}`;

    if (hasCreds && storeId && storePasswd) {
      const origin = req.nextUrl.origin || "http://localhost:3000";
      const callbackUrl = new URL(`${origin}/api/payments/sslcommerz/callback`);
      if (invoiceUuid) callbackUrl.searchParams.set("invoiceUuid", String(invoiceUuid));
      if (existingPaymentId) {
        callbackUrl.searchParams.set("existingPaymentId", String(existingPaymentId));
      }

      const callbackStr = callbackUrl.toString();
      const params = new URLSearchParams();
      params.append("store_id", storeId);
      params.append("store_passwd", storePasswd);
      params.append("total_amount", String(numericAmount));
      params.append("currency", "BDT");
      params.append("tran_id", tran_id);
      params.append("success_url", callbackStr);
      params.append("fail_url", callbackStr);
      params.append("cancel_url", callbackStr);
      params.append("ipn_url", callbackStr);
      params.append("cus_name", String(studentName));
      params.append("cus_email", String(studentEmail));
      params.append("cus_add1", "Campus Academic Building");
      params.append("cus_city", "Dhaka");
      params.append("cus_postcode", "1216");
      params.append("cus_country", "Bangladesh");
      params.append("cus_phone", "+8801712904511");
      params.append("product_name", "Semester Tuition & Fees");
      params.append("product_category", "Education");
      params.append("product_profile", "general");
      params.append("shipping_method", "NO");
      params.append("num_of_item", "1");
      params.append("value_a", String(invoiceId || ""));
      params.append("value_b", String(studentProfileId || ""));
      params.append("value_c", String(studentId || ""));
      params.append("value_d", String(semesterName || ""));

      const initRes = await fetch(sslczUrl, {
        method: "POST",
        headers: {
          "Content-Type": "application/x-www-form-urlencoded",
        },
        body: params.toString(),
      });

      const initData = await initRes.json().catch(() => ({}));
      if (initRes.ok && initData.status === "SUCCESS" && initData.GatewayPageURL) {
        return NextResponse.json({
          gateway: "sslcommerz",
          mode: "live_sandbox",
          gatewayPageURL: initData.GatewayPageURL,
          redirectUrl: initData.GatewayPageURL,
          sessionkey: initData.sessionkey,
          tran_id,
          amount: numericAmount,
          invoiceId,
        });
      }

      return NextResponse.json(
        {
          error:
            initData.failedreason ||
            "SSLCommerz payment session initialization failed.",
        },
        { status: 502 }
      );
    }

    if (!isSandboxAllowed) {
      return NextResponse.json(
        {
          error:
            "SSLCommerz gateway credentials are not configured in production.",
        },
        { status: 503 }
      );
    }

    // Explicit interactive sandbox mode for local dev/non-production
    return NextResponse.json({
      gateway: "sslcommerz",
      mode: "interactive_demo",
      tran_id,
      paymentId: tran_id,
      amount: numericAmount,
      invoiceId,
    });
  } catch (err: unknown) {
    const msg =
      err instanceof Error ? err.message : "SSLCommerz init failed";
    return NextResponse.json(
      { error: msg },
      { status: hasCreds ? 502 : isSandboxAllowed ? 500 : 503 }
    );
  }
}
