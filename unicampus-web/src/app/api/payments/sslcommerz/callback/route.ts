import { NextRequest, NextResponse } from "next/server";
import { checkRateLimit, getClientRateLimitKey } from "@/lib/scalability/rateLimiter";
import { settleVerifiedStudentPayment } from "@/lib/supabase/paymentSettlement";

export async function POST(req: NextRequest) {
  return handleCallback(req);
}

export async function GET(req: NextRequest) {
  return handleCallback(req);
}

async function handleCallback(req: NextRequest) {
  try {
    const rl = await checkRateLimit(getClientRateLimitKey(req, "pay:sslcz:callback"), {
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
    let status = "FAILED";
    let tran_id = "";
    let val_id = "";
    let callbackAmount = 0;
    let valueA = searchParams.get("invoiceNo")?.trim() || "";
    let valueB = searchParams.get("studentProfileId")?.trim() || "";
    let valueC = searchParams.get("studentId")?.trim() || "";
    let valueD = searchParams.get("semesterName")?.trim() || "";
    const invoiceUuid = searchParams.get("invoiceUuid")?.trim() || "";
    const existingPaymentId = searchParams.get("existingPaymentId")?.trim() || "";

    if (req.method === "POST") {
      const contentType = req.headers.get("content-type") || "";
      if (contentType.includes("application/x-www-form-urlencoded") || contentType.includes("multipart/form-data")) {
        const formData = await req.formData();
        status = formData.get("status")?.toString().trim() || "FAILED";
        tran_id = formData.get("tran_id")?.toString().trim() || "";
        val_id = formData.get("val_id")?.toString().trim() || "";
        callbackAmount = Number(formData.get("amount")?.toString() || 0);
        valueA = formData.get("value_a")?.toString().trim() || valueA;
        valueB = formData.get("value_b")?.toString().trim() || valueB;
        valueC = formData.get("value_c")?.toString().trim() || valueC;
        valueD = formData.get("value_d")?.toString().trim() || valueD;
      } else {
        const json = await req.json().catch(() => ({}));
        status = typeof json.status === "string" ? json.status.trim() : "FAILED";
        tran_id = typeof json.tran_id === "string" ? json.tran_id.trim() : "";
        val_id = typeof json.val_id === "string" ? json.val_id.trim() : "";
        callbackAmount = Number(json.amount || 0);
        valueA = typeof json.value_a === "string" ? json.value_a.trim() : valueA;
        valueB = typeof json.value_b === "string" ? json.value_b.trim() : valueB;
        valueC = typeof json.value_c === "string" ? json.value_c.trim() : valueC;
        valueD = typeof json.value_d === "string" ? json.value_d.trim() : valueD;
      }
    } else {
      status = searchParams.get("status")?.trim() || "FAILED";
      tran_id = searchParams.get("tran_id")?.trim() || "";
      val_id = searchParams.get("val_id")?.trim() || "";
      callbackAmount = Number(searchParams.get("amount") || 0);
      valueA = searchParams.get("value_a")?.trim() || valueA;
      valueB = searchParams.get("value_b")?.trim() || valueB;
      valueC = searchParams.get("value_c")?.trim() || valueC;
      valueD = searchParams.get("value_d")?.trim() || valueD;
    }

    const upperStatus = status.toUpperCase();
    if (upperStatus === "CANCELLED" || upperStatus === "CANCEL") {
      return NextResponse.redirect(
        new URL("/payments?status=CANCELLED", req.url).toString(),
        303
      );
    }

    if (
      (upperStatus !== "VALID" && upperStatus !== "VALIDATED") ||
      !val_id ||
      !tran_id
    ) {
      return NextResponse.redirect(
        new URL("/payments?status=FAILED", req.url).toString(),
        303
      );
    }

    const storeId =
      process.env.SSLCOMMERZ_STORE_ID || process.env.SSLCZ_STORE_ID;
    const storePasswd =
      process.env.SSLCOMMERZ_STORE_PASSWD || process.env.SSLCZ_STORE_PASSWD;
    const isLive =
      (process.env.SSLCOMMERZ_IS_LIVE || process.env.SSLCZ_IS_LIVE) === "true";

    if (!storeId || !storePasswd) {
      return NextResponse.redirect(
        new URL("/payments?status=FAILED", req.url).toString(),
        303
      );
    }

    const validatorBase = isLive
      ? "https://securepay.sslcommerz.com/validatorserverAPI.php"
      : "https://sandbox.sslcommerz.com/validatorserverAPI.php";
    const validatorUrl = new URL(validatorBase);
    validatorUrl.searchParams.set("val_id", val_id);
    validatorUrl.searchParams.set("store_id", storeId);
    validatorUrl.searchParams.set("store_passwd", storePasswd);
    validatorUrl.searchParams.set("format", "json");

    const valRes = await fetch(validatorUrl.toString(), { method: "GET" });
    const valData = await valRes.json().catch(() => ({}));
    const validatedStatus = String(valData.status || "").toUpperCase();
    const validatedTranId = String(valData.tran_id || "").trim();

    if (
      !valRes.ok ||
      (validatedStatus !== "VALID" && validatedStatus !== "VALIDATED") ||
      validatedTranId !== tran_id
    ) {
      return NextResponse.redirect(
        new URL("/payments?status=FAILED", req.url).toString(),
        303
      );
    }

    const hasValidatedAmount =
      valData.amount !== undefined &&
      valData.amount !== null &&
      String(valData.amount).trim() !== "";
    const validatedAmount = hasValidatedAmount ? Number(valData.amount) : callbackAmount;

    if (
      hasValidatedAmount &&
      callbackAmount > 0 &&
      Math.abs(validatedAmount - callbackAmount) > 1
    ) {
      return NextResponse.redirect(
        new URL("/payments?status=FAILED", req.url).toString(),
        303
      );
    }

    if (!Number.isFinite(validatedAmount) || validatedAmount <= 0) {
      return NextResponse.redirect(
        new URL("/payments?status=FAILED", req.url).toString(),
        303
      );
    }

    await settleVerifiedStudentPayment({
      transactionId: tran_id,
      gateway: "SSLCommerz",
      amount: validatedAmount,
      invoiceUuid: invoiceUuid || null,
      invoiceNo: valueA || null,
      existingPaymentId: existingPaymentId || null,
      studentProfileId: valueB || null,
      studentId: valueC || null,
      semesterName: valueD || null,
    });

    const redirectUrl = new URL("/payments", req.url);
    redirectUrl.searchParams.set("status", "VALID");
    redirectUrl.searchParams.set("tran_id", tran_id);
    redirectUrl.searchParams.set("val_id", val_id);

    return NextResponse.redirect(redirectUrl.toString(), 303);
  } catch {
    const fallbackUrl = new URL("/payments?status=FAILED", req.url);
    return NextResponse.redirect(fallbackUrl.toString(), 303);
  }
}
