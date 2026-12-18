import { NextRequest, NextResponse } from "next/server";
import crypto from "crypto";
import { checkRateLimit, getClientRateLimitKey } from "@/lib/scalability/rateLimiter";
import { getSupabaseServerClient, isSupabaseConfigured } from "@/lib/supabase/client";

export interface OtpMemoryRecord {
  channel: "email" | "phone";
  target: string;
  codeHash: string;
  expiresAt: number;
  attempts: number;
  maxAttempts: number;
  verified: boolean;
}

// Shared in-memory OTP store for local/sandbox fallback when SUPABASE_SERVICE_ROLE_KEY or SMS gateway is unset
const globalForOtp = globalThis as unknown as {
  __unicampusOtpStore?: Map<string, OtpMemoryRecord>;
};

export const otpMemoryStore: Map<string, OtpMemoryRecord> =
  globalForOtp.__unicampusOtpStore ?? new Map<string, OtpMemoryRecord>();

if (!globalForOtp.__unicampusOtpStore) {
  globalForOtp.__unicampusOtpStore = otpMemoryStore;
}

export function hashOtp(channel: string, target: string, code: string): string {
  const secret = process.env.SUPABASE_SERVICE_ROLE_KEY || "unicampus-otp-salt-v1";
  return crypto
    .createHash("sha256")
    .update(`${channel}:${target}:${code}:${secret}`)
    .digest("hex");
}

export function normalizeTarget(channel: "email" | "phone", raw: string): string {
  if (channel === "email") {
    return raw.trim().toLowerCase();
  }
  const digits = raw.replace(/[^\d+]/g, "");
  if (digits.startsWith("+8800")) return `+880${digits.slice(5)}`;
  if (digits.startsWith("+880")) return digits;
  if (digits.startsWith("8800")) return `+880${digits.slice(4)}`;
  if (digits.startsWith("880")) return `+${digits}`;
  if (digits.startsWith("01") && digits.length === 11) return `+88${digits}`;
  return digits.startsWith("+") ? digits : `+${digits}`;
}

export function createSignedOtpToken(
  channel: string,
  target: string,
  codeHash: string,
  expiresAtMs: number
): string {
  const secret = process.env.SUPABASE_SERVICE_ROLE_KEY || "unicampus-otp-salt-v1";
  const payload = Buffer.from(
    `${channel}|${target}|${codeHash}|${expiresAtMs}`,
    "utf8"
  ).toString("base64url");
  const sig = crypto
    .createHmac("sha256", secret)
    .update(payload)
    .digest("base64url");
  return `${payload}.${sig}`;
}

export function verifySignedOtpToken(
  token: string,
  channel: string,
  target: string,
  candidateHash: string
): { valid: boolean; expired?: boolean; wrongCode?: boolean } {
  const parts = token.split(".");
  if (parts.length !== 2) return { valid: false };
  const [payload, sig] = parts;
  if (!payload || !sig) return { valid: false };

  const secret = process.env.SUPABASE_SERVICE_ROLE_KEY || "unicampus-otp-salt-v1";
  const expectedSig = crypto
    .createHmac("sha256", secret)
    .update(payload)
    .digest("base64url");

  const sigBuf = Buffer.from(sig);
  const expBuf = Buffer.from(expectedSig);
  if (sigBuf.length !== expBuf.length || !crypto.timingSafeEqual(sigBuf, expBuf)) {
    return { valid: false };
  }

  const decoded = Buffer.from(payload, "base64url").toString("utf8");
  const [tokChannel, tokTarget, tokHash, tokExpStr] = decoded.split("|");
  const tokExp = Number(tokExpStr);
  if (
    tokChannel !== channel ||
    tokTarget !== target ||
    !tokHash ||
    !Number.isFinite(tokExp)
  ) {
    return { valid: false };
  }

  if (Date.now() > tokExp) {
    return { valid: false, expired: true };
  }
  if (tokHash !== candidateHash) {
    return { valid: false, wrongCode: true };
  }
  return { valid: true };
}

export async function POST(req: NextRequest) {
  try {
    const rl = await checkRateLimit(getClientRateLimitKey(req, "auth:otp:send"), {
      capacity: 8,
      refillPerSecond: 0.15,
    });
    if (!rl.allowed) {
      return NextResponse.json(
        { error: "Too many verification code requests. Please wait a minute and try again." },
        { status: 429, headers: rl.headers }
      );
    }

    const body = await req.json().catch(() => ({}));
    const channel = body.channel === "phone" ? "phone" : body.channel === "email" ? "email" : null;
    const rawTarget = typeof body.target === "string" ? body.target.trim() : "";

    if (!channel || !rawTarget) {
      return NextResponse.json(
        { error: "Valid channel ('email' or 'phone') and target are required." },
        { status: 400 }
      );
    }

    const target = normalizeTarget(channel, rawTarget);
    if (channel === "email" && !target.includes("@")) {
      return NextResponse.json({ error: "Please provide a valid email address." }, { status: 400 });
    }
    if (channel === "phone" && target.replace(/\D/g, "").length < 10) {
      return NextResponse.json({ error: "Please provide a valid mobile number." }, { status: 400 });
    }

    // Generate cryptographically random 6-digit OTP
    const code = String(crypto.randomInt(100000, 999999));
    const codeHash = hashOtp(channel, target, code);
    const expiresAtMs = Date.now() + 5 * 60 * 1000; // 5 minutes
    const storeKey = `${channel}:${target}`;

    // Store in memory fallback ledger
    otpMemoryStore.set(storeKey, {
      channel,
      target,
      codeHash,
      expiresAt: expiresAtMs,
      attempts: 0,
      maxAttempts: 5,
      verified: false,
    });

    const isSandboxAllowed =
      process.env.NODE_ENV !== "production" ||
      process.env.ALLOW_SANDBOX_OTP === "true";

    let deliveryMode:
      | "email-provider"
      | "supabase-email"
      | "supabase-sms"
      | "sandbox-preview" = "sandbox-preview";

    const serverClient = isSupabaseConfigured() ? getSupabaseServerClient() : null;

    // Persist hashed OTP in Postgres when service role key is present
    if (serverClient && process.env.SUPABASE_SERVICE_ROLE_KEY) {
      const { error: insertErr } = await serverClient
        .from("verification_otps")
        .insert({
          channel,
          target,
          code_hash: codeHash,
          expires_at: new Date(expiresAtMs).toISOString(),
        });
      if (insertErr) {
        console.error("[OTP] Failed to persist verification_otps:", insertErr.message);
      }
    }

    // Attempt live email OTP delivery
    if (channel === "email") {
      if (process.env.RESEND_API_KEY) {
        try {
          const fromEmail =
            process.env.OTP_FROM_EMAIL || "UniCampus <onboarding@resend.dev>";
          const resendRes = await fetch("https://api.resend.com/emails", {
            method: "POST",
            headers: {
              Authorization: `Bearer ${process.env.RESEND_API_KEY}`,
              "Content-Type": "application/json",
            },
            body: JSON.stringify({
              from: fromEmail,
              to: [target],
              subject: "Your UniCampus verification code",
              text: `Your UniCampus verification code is ${code}. It expires in 5 minutes.`,
              html: `<p>Your UniCampus verification code is <strong style="font-size:18px;letter-spacing:2px;">${code}</strong>.</p><p>This code expires in 5 minutes.</p>`,
            }),
          });
          if (resendRes.ok) {
            deliveryMode = "email-provider";
          } else {
            const errBody = await resendRes.text().catch(() => "");
            console.error(
              `[OTP] Resend delivery failed (${resendRes.status}):`,
              errBody || resendRes.statusText
            );
          }
        } catch (resendErr) {
          console.error(
            "[OTP] Resend request error:",
            resendErr instanceof Error ? resendErr.message : resendErr
          );
        }
      } else if (serverClient && body.existingUserOnly === true) {
        // Only invoke Supabase signInWithOtp(shouldCreateUser: false) for existing users
        const { error: otpErr } = await serverClient.auth.signInWithOtp({
          email: target,
          options: { shouldCreateUser: false },
        });
        if (!otpErr) {
          deliveryMode = "supabase-email";
        }
      }
    }

    // Attempt live Supabase Auth Phone OTP (when SMS provider is enabled in Supabase)
    if (
      channel === "phone" &&
      serverClient &&
      process.env.SUPABASE_SMS_ENABLED === "true"
    ) {
      const { error: smsErr } = await serverClient.auth.signInWithOtp({
        phone: target,
      });
      if (!smsErr) {
        deliveryMode = "supabase-sms";
      }
    }

    if (deliveryMode === "sandbox-preview" && !isSandboxAllowed) {
      otpMemoryStore.delete(storeKey);
      return NextResponse.json(
        { error: "Verification email/SMS provider is not configured in production." },
        { status: 503, headers: rl.headers }
      );
    }

    const otpToken = createSignedOtpToken(channel, target, codeHash, expiresAtMs);

    return NextResponse.json(
      {
        sent: true,
        channel,
        target,
        expiresInSeconds: 300,
        deliveryMode,
        otpToken,
        sandboxCode:
          deliveryMode === "sandbox-preview" && isSandboxAllowed ? code : undefined,
      },
      { status: 200, headers: rl.headers }
    );
  } catch (err) {
    return NextResponse.json(
      { error: err instanceof Error ? err.message : "Failed to send verification code." },
      { status: 500 }
    );
  }
}
