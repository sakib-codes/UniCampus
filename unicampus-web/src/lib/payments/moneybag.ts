import crypto from "crypto";

export interface MoneybagConfig {
  baseUrl: string;
  merchantId: string;
  apiKey: string;
  webhookSecret: string;
  isSandbox: boolean;
}

export function getMoneybagConfig(): MoneybagConfig | null {
  const apiKey = process.env.MONEYBAG_API_KEY?.trim() || "";
  if (!apiKey) return null;

  const baseUrl = (
    process.env.MONEYBAG_BASE_URL?.trim() || "https://sandbox.api.moneybag.com.bd"
  ).replace(/\/+$/, "");

  return {
    baseUrl,
    merchantId: process.env.MONEYBAG_MERCHANT_ID?.trim() || "",
    apiKey,
    webhookSecret: process.env.MONEYBAG_WEBHOOK_SECRET?.trim() || "",
    isSandbox: baseUrl.toLowerCase().includes("sandbox"),
  };
}

export interface MoneybagCheckoutCreateInput {
  orderId: string;
  amount: number;
  currency?: string;
  description: string;
  successUrl: string;
  cancelUrl: string;
  failUrl: string;
  ipnUrl?: string;
  customer: {
    name: string;
    email: string;
    phone: string;
    address?: string;
    city?: string;
    country?: string;
    postcode?: string;
  };
  metadata?: Record<string, unknown>;
}

export interface MoneybagCheckoutCreateResult {
  checkoutUrl: string;
  sessionId: string;
  expiresAt: string;
}

export async function createMoneybagCheckoutSession(
  config: MoneybagConfig,
  input: MoneybagCheckoutCreateInput
): Promise<MoneybagCheckoutCreateResult> {
  const res = await fetch(`${config.baseUrl}/api/v2/payments/checkout`, {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      Accept: "application/json",
      "X-Merchant-API-Key": config.apiKey,
    },
    body: JSON.stringify({
      order_id: input.orderId,
      currency: input.currency || "BDT",
      order_amount: input.amount.toFixed(2),
      order_description: input.description.slice(0, 255),
      success_url: input.successUrl.slice(0, 255),
      cancel_url: input.cancelUrl.slice(0, 255),
      fail_url: input.failUrl.slice(0, 255),
      ...(input.ipnUrl ? { ipn_url: input.ipnUrl } : {}),
      checkout_source: "WEBSITE_CHECKOUT",
      customer: {
        name: input.customer.name.slice(0, 255) || "UniCampus Student",
        email: input.customer.email.slice(0, 100) || "student@unicampus.edu.bd",
        phone: input.customer.phone || "+8801700000000",
        address: input.customer.address || "Campus Academic Building",
        city: input.customer.city || "Dhaka",
        country: input.customer.country || "Bangladesh",
        postcode: input.customer.postcode || "1216",
      },
      ...(input.metadata ? { metadata: input.metadata } : {}),
    }),
  });

  const payload = (await res.json().catch(() => ({}))) as {
    success?: boolean;
    message?: string;
    detail?: unknown;
    data?: {
      checkout_url?: string;
      session_id?: string;
      expires_at?: string;
    };
  };

  if (!res.ok || !payload.success || !payload.data?.checkout_url) {
    const detailMsg =
      typeof payload.detail === "string"
        ? payload.detail
        : payload.message || `Moneybag checkout failed (${res.status})`;
    throw new Error(detailMsg);
  }

  return {
    checkoutUrl: payload.data.checkout_url,
    sessionId: payload.data.session_id || "",
    expiresAt: payload.data.expires_at || "",
  };
}

export interface MoneybagVerifyResult {
  transactionId: string;
  orderId: string;
  verified: boolean;
  status: string;
  amount: number;
  currency: string;
  chargeAmount: number;
  paymentMethod: string;
  paymentReferenceId: string;
}

export async function verifyMoneybagTransaction(
  config: MoneybagConfig,
  transactionId: string
): Promise<MoneybagVerifyResult> {
  const cleanId = transactionId.trim();
  const res = await fetch(
    `${config.baseUrl}/api/v2/payments/verify/${encodeURIComponent(cleanId)}`,
    {
      method: "GET",
      headers: {
        Accept: "application/json",
        "X-Merchant-API-Key": config.apiKey,
      },
    }
  );

  const payload = (await res.json().catch(() => ({}))) as {
    success?: boolean;
    message?: string;
    data?: {
      transaction_id?: string;
      order_id?: string;
      verified?: boolean;
      status?: string;
      amount?: string | number;
      currency?: string;
      charge_amount?: string | number;
      payment_method?: string;
      payment_reference_id?: string;
    };
  };

  if (!res.ok || !payload.success || !payload.data) {
    throw new Error(
      payload.message || `Moneybag verification failed (${res.status})`
    );
  }

  const d = payload.data;
  return {
    transactionId: String(d.transaction_id || cleanId),
    orderId: String(d.order_id || ""),
    verified: Boolean(d.verified),
    status: String(d.status || "").toUpperCase(),
    amount: Number(d.amount || 0),
    currency: String(d.currency || "BDT"),
    chargeAmount: Number(d.charge_amount || 0),
    paymentMethod: String(d.payment_method || "Moneybag"),
    paymentReferenceId: String(d.payment_reference_id || ""),
  };
}

export function verifyMoneybagWebhookSignature(params: {
  rawBody: string;
  signatureHeader: string | null;
  timestampHeader: string | null;
  secret: string;
  toleranceSeconds?: number;
}): { valid: boolean; reason?: string } {
  const {
    rawBody,
    signatureHeader,
    timestampHeader,
    secret,
    toleranceSeconds = 300,
  } = params;

  if (!signatureHeader || !timestampHeader) {
    return { valid: false, reason: "Missing webhook signature or timestamp header." };
  }

  const timestampSec = Number(timestampHeader);
  if (!Number.isFinite(timestampSec)) {
    return { valid: false, reason: "Invalid webhook timestamp." };
  }

  const nowSec = Math.floor(Date.now() / 1000);
  if (Math.abs(nowSec - timestampSec) > toleranceSeconds) {
    return { valid: false, reason: "Stale webhook timestamp." };
  }

  const expectedHex = crypto
    .createHmac("sha256", secret)
    .update(`${timestampHeader}.${rawBody}`)
    .digest("hex");
  const expectedSig = `sha256=${expectedHex}`;

  const a = Buffer.from(signatureHeader.trim());
  const b = Buffer.from(expectedSig);
  if (a.length !== b.length || !crypto.timingSafeEqual(a, b)) {
    return { valid: false, reason: "Webhook signature mismatch." };
  }

  return { valid: true };
}
