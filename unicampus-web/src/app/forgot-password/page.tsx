"use client";

import React, { useEffect, useState } from "react";
import Link from "next/link";
import {
  AlertCircle,
  ArrowLeft,
  ArrowRight,
  CheckCircle2,
  Eye,
  EyeOff,
  KeyRound,
  Mail,
  ShieldCheck,
} from "lucide-react";
import { ThemeToggle } from "@/components/common/ThemeToggle";
import { Button, buttonVariants } from "@/components/ui/Button";
import { Collapse } from "@/components/ui/Collapse";
import { getSupabaseClient } from "@/lib/supabase/client";
import { supabaseSyncBridge } from "@/lib/supabase/syncBridge";

export default function ForgotPasswordPage() {
  const isLive = supabaseSyncBridge.isLive();
  const [step, setStep] = useState<1 | 2 | 3 | 4>(1);
  const [email, setEmail] = useState("");
  const [otp, setOtp] = useState("");
  const [newPassword, setNewPassword] = useState("");
  const [confirmPassword, setConfirmPassword] = useState("");
  const [showNewPassword, setShowNewPassword] = useState(false);
  const [showConfirmPassword, setShowConfirmPassword] = useState(false);
  const [errorMsg, setErrorMsg] = useState("");
  const [infoMsg, setInfoMsg] = useState("");
  const [isSubmitting, setIsSubmitting] = useState(false);

  const [isTempForced, setIsTempForced] = useState(false);

  // Detect Supabase PASSWORD_RECOVERY redirect session or forced temporary-password login
  useEffect(() => {
    const client = getSupabaseClient();
    if (!client) return;

    let cancelled = false;
    const { data: sub } = client.auth.onAuthStateChange((event, session) => {
      if (event === "PASSWORD_RECOVERY" && !cancelled) {
        if (session?.user?.email) setEmail(session.user.email);
        setStep(3);
      }
    });

    if (typeof window !== "undefined") {
      const params = new URLSearchParams(window.location.search);
      const hash = window.location.hash || "";
      const code = params.get("code");
      const isTemp = params.get("temp") === "1";
      const isRecoveryHint =
        params.get("recovery") === "1" ||
        params.get("type") === "recovery" ||
        isTemp ||
        hash.includes("type=recovery") ||
        Boolean(code);

      if (isRecoveryHint) {
        void (async () => {
          if (code) {
            try {
              await client.auth.exchangeCodeForSession(code);
            } catch {
              // Code may already be exchanged; fall through to getSession().
            } finally {
              if (!cancelled && typeof window !== "undefined") {
                const cleanUrl = isTemp ? "/forgot-password?temp=1" : "/forgot-password?recovery=1";
                window.history.replaceState({}, "", cleanUrl);
              }
            }
          }
          const { data } = await client.auth.getSession();
          if (!cancelled && data.session?.user?.email) {
            setEmail(data.session.user.email);
            if (isTemp) setIsTempForced(true);
            setStep(3);
          } else if (!cancelled && code) {
            setErrorMsg(
              "Your password reset link has expired or was already used. Please request a new link below."
            );
          }
        })();
      }
    }

    return () => {
      cancelled = true;
      sub.subscription.unsubscribe();
    };
  }, []);

  const handleRequestCode = async (e: React.FormEvent) => {
    e.preventDefault();
    setErrorMsg("");
    setInfoMsg("");
    const trimmedEmail = email.trim().toLowerCase();
    if (!trimmedEmail || !trimmedEmail.includes("@")) {
      setErrorMsg("Please enter a valid institutional email address.");
      return;
    }

    if (!isLive) {
      setStep(2);
      return;
    }

    const client = getSupabaseClient();
    if (!client) {
      setErrorMsg("Authentication service is currently unavailable.");
      return;
    }

    setIsSubmitting(true);
    try {
      const redirectTo =
        typeof window !== "undefined"
          ? `${window.location.origin}/forgot-password?recovery=1`
          : undefined;
      const { error } = await client.auth.resetPasswordForEmail(trimmedEmail, {
        redirectTo,
      });
      if (error) {
        setErrorMsg(error.message || "Unable to send recovery email. Please try again.");
        return;
      }
      setInfoMsg(
        "Check your inbox for the password reset link, or enter the 6-digit recovery token below."
      );
      setStep(2);
    } catch {
      setErrorMsg("Network error while requesting password recovery.");
    } finally {
      setIsSubmitting(false);
    }
  };

  const handleVerifyOtp = async (e: React.FormEvent) => {
    e.preventDefault();
    setErrorMsg("");
    const code = otp.trim();
    if (code.length < 6) {
      setErrorMsg("Please enter the 6-digit verification code sent to your email.");
      return;
    }

    if (!isLive) {
      if (code !== "482910") {
        setErrorMsg("Invalid sandbox code. Use 482910 in local preview mode.");
        return;
      }
      setStep(3);
      return;
    }

    const client = getSupabaseClient();
    if (!client) {
      setErrorMsg("Authentication service is currently unavailable.");
      return;
    }

    setIsSubmitting(true);
    try {
      const { error } = await client.auth.verifyOtp({
        email: email.trim().toLowerCase(),
        token: code,
        type: "recovery",
      });
      if (error) {
        setErrorMsg(
          error.message || "Invalid or expired recovery code. You can also click the email link directly."
        );
        return;
      }
      setStep(3);
    } catch {
      setErrorMsg("Failed to verify recovery code.");
    } finally {
      setIsSubmitting(false);
    }
  };

  const handleResetPassword = async (e: React.FormEvent) => {
    e.preventDefault();
    setErrorMsg("");
    if (newPassword.length < 6) {
      setErrorMsg("New password must be at least 6 characters.");
      return;
    }
    if (newPassword !== confirmPassword) {
      setErrorMsg("Passwords do not match.");
      return;
    }

    if (!isLive) {
      setStep(4);
      return;
    }

    const client = getSupabaseClient();
    if (!client) {
      setErrorMsg("Authentication service is currently unavailable.");
      return;
    }

    setIsSubmitting(true);
    try {
      const { error } = await client.auth.updateUser({
        password: newPassword,
        data: { must_change_password: false },
      });
      if (error) {
        setErrorMsg(
          error.message || "Recovery session expired. Please request a new reset email."
        );
        return;
      }
      await client.auth.signOut({ scope: "others" }).catch(() => {});
      setStep(4);
    } catch {
      setErrorMsg("Failed to update password. Please try again.");
    } finally {
      setIsSubmitting(false);
    }
  };

  return (
    <div className="min-h-dvh flex flex-col justify-between bg-canvas text-fg px-4 py-6 sm:p-10">
      {/* Top Bar */}
      <header className="w-full max-w-5xl mx-auto flex items-center justify-between">
        <Link href="/" className="inline-flex items-center gap-2.5">
          <div className="w-8 h-8 rounded-xl bg-brand text-on-brand flex items-center justify-center font-bold text-sm">
            U
          </div>
          <span className="font-semibold text-base text-fg tracking-tight">UniCampus</span>
        </Link>
        <ThemeToggle size="sm" />
      </header>

      {/* Main Card */}
      <main className="w-full max-w-md mx-auto my-8">
        <div className="rounded-2xl bg-surface border border-line p-6 sm:p-8 space-y-6">
          {step === 4 ? (
            <div className="text-center space-y-5">
              <div className="w-14 h-14 rounded-2xl bg-success-light text-success border border-success/30 flex items-center justify-center mx-auto">
                <CheckCircle2 className="w-7 h-7" />
              </div>
              <div className="space-y-1.5">
                <h1 className="text-xl sm:text-2xl font-semibold text-fg tracking-tight">
                  Password Reset Complete
                </h1>
                <p className="text-xs sm:text-sm text-fg-muted leading-relaxed">
                  Your password for <strong className="text-fg">{email || "your account"}</strong> has been updated. You can now sign in with your new credentials.
                </p>
              </div>
              <Link
                href="/login"
                className={buttonVariants({ variant: "primary", size: "lg", fullWidth: true })}
              >
                <span>Return to Sign In</span>
                <ArrowRight className="w-4 h-4" />
              </Link>
            </div>
          ) : (
            <>
              <div className="space-y-2">
                <div className="w-11 h-11 rounded-xl bg-brand-soft border border-brand/25 text-brand flex items-center justify-center">
                  <KeyRound className="w-5 h-5" />
                </div>
                <h1 className="text-xl sm:text-2xl font-semibold text-fg tracking-tight">
                  {step === 1
                    ? "Reset your password"
                    : step === 2
                    ? "Verify recovery email"
                    : "Choose a new password"}
                </h1>
                <p className="text-xs sm:text-sm text-fg-muted leading-relaxed">
                  {step === 1
                    ? "Enter your registered UniCampus email address to receive a password recovery link and code."
                    : step === 2
                    ? isLive
                      ? `We dispatched a recovery email to ${email}. Click the link in your inbox or enter the 6-digit token below.`
                      : `Preview mode: enter sandbox code 482910 to continue recovery for ${email}.`
                    : isTempForced
                    ? "You signed in with an administrator-issued temporary password. Choose your own permanent password to continue."
                    : "Create a strong new password for your institutional portal account."}
                </p>
              </div>

              {/* 3-Step Indicator */}
              <div className="grid grid-cols-3 gap-2">
                {[1, 2, 3].map((s) => (
                  <div
                    key={s}
                    className={`h-1.5 rounded-full transition-colors ${
                      s <= step ? "bg-brand" : "bg-surface-2"
                    }`}
                  />
                ))}
              </div>

              <Collapse open={Boolean(infoMsg)} suppressStackMargin spacingClassName="pt-3">
                <div className="p-3 rounded-xl bg-brand-soft/60 border border-brand/25 text-fg text-xs font-medium flex items-start gap-2.5">
                  <CheckCircle2 className="w-4 h-4 text-brand shrink-0 mt-0.5" aria-hidden="true" />
                  <span>{infoMsg}</span>
                </div>
              </Collapse>

              <Collapse open={Boolean(errorMsg)} suppressStackMargin spacingClassName="pt-3">
                <div
                  role="alert"
                  aria-live="polite"
                  className="p-3 rounded-xl bg-danger-light border border-danger/25 text-danger text-xs font-medium flex items-start gap-2.5"
                >
                  <AlertCircle className="w-4 h-4 shrink-0 mt-0.5" aria-hidden="true" />
                  <span>{errorMsg}</span>
                </div>
              </Collapse>

              {step === 1 && (
                <form onSubmit={handleRequestCode} className="space-y-4">
                  <div className="space-y-1.5">
                    <label htmlFor="reset-email" className="text-xs font-semibold text-fg block">
                      Institutional Email
                    </label>
                    <div className="relative">
                      <Mail className="w-4 h-4 text-fg-muted absolute left-3.5 top-1/2 -translate-y-1/2 pointer-events-none" />
                      <input
                        id="reset-email"
                        type="email"
                        required
                        value={email}
                        onChange={(e) => setEmail(e.target.value)}
                        placeholder="your.email@unicampus.edu"
                        className="w-full min-h-[44px] pl-10 pr-3.5 py-2.5 rounded-xl bg-surface-2 border border-line text-sm text-fg placeholder:text-fg-subtle focus:outline-none focus:border-brand focus:ring-2 focus:ring-brand/15 transition-colors duration-150"
                      />
                    </div>
                  </div>
                  <Button
                    type="submit"
                    variant="primary"
                    size="lg"
                    fullWidth
                    disabled={isSubmitting}
                    rightIcon={<ArrowRight className="w-4 h-4" />}
                  >
                    {isSubmitting ? "Sending Recovery Email..." : "Send Recovery Email"}
                  </Button>
                </form>
              )}

              {step === 2 && (
                <form onSubmit={handleVerifyOtp} className="space-y-4">
                  <div className="space-y-1.5">
                    <label htmlFor="reset-otp" className="text-xs font-semibold text-fg block">
                      6-Digit Recovery Code
                    </label>
                    <input
                      id="reset-otp"
                      type="text"
                      inputMode="numeric"
                      maxLength={6}
                      required
                      value={otp}
                      onChange={(e) => setOtp(e.target.value.replace(/\D/g, ""))}
                      placeholder="000000"
                      className="w-full min-h-[44px] px-3.5 py-2.5 rounded-xl bg-surface-2 border border-line text-center font-mono text-lg tracking-[0.35em] text-fg focus:outline-none focus:border-brand focus:ring-2 focus:ring-brand/15 transition-colors duration-150"
                    />
                  </div>
                  <div className="flex items-center gap-2.5">
                    <Button
                      type="button"
                      variant="secondary"
                      size="lg"
                      onClick={() => {
                        setErrorMsg("");
                        setStep(1);
                      }}
                      leftIcon={<ArrowLeft className="w-4 h-4" />}
                    >
                      Back
                    </Button>
                    <Button
                      type="submit"
                      variant="primary"
                      size="lg"
                      fullWidth
                      disabled={isSubmitting}
                      rightIcon={<ArrowRight className="w-4 h-4" />}
                    >
                      {isSubmitting ? "Verifying..." : "Verify Code"}
                    </Button>
                  </div>
                </form>
              )}

              {step === 3 && (
                <form onSubmit={handleResetPassword} autoComplete="off" className="space-y-4">
                  <div className="space-y-1.5">
                    <label htmlFor="new-pass" className="text-xs font-semibold text-fg block">
                      New Password
                    </label>
                    <div className="relative">
                      <input
                        id="new-pass"
                        name="new-password"
                        type={showNewPassword ? "text" : "password"}
                        autoComplete="new-password"
                        required
                        value={newPassword}
                        onChange={(e) => setNewPassword(e.target.value)}
                        placeholder="Minimum 6 characters"
                        className="w-full min-h-[44px] pl-3.5 pr-11 py-2.5 rounded-xl bg-surface-2 border border-line text-sm text-fg placeholder:text-fg-subtle focus:outline-none focus:border-brand focus:ring-2 focus:ring-brand/15 transition-colors duration-150"
                      />
                      <button
                        type="button"
                        onClick={() => setShowNewPassword((prev) => !prev)}
                        aria-label={showNewPassword ? "Hide new password" : "Show new password"}
                        className="absolute right-0 top-1/2 -translate-y-1/2 min-w-[44px] min-h-[44px] flex items-center justify-center text-fg-muted hover:text-fg cursor-pointer"
                      >
                        {showNewPassword ? <EyeOff className="w-4 h-4" /> : <Eye className="w-4 h-4" />}
                      </button>
                    </div>
                  </div>
                  <div className="space-y-1.5">
                    <label htmlFor="confirm-pass" className="text-xs font-semibold text-fg block">
                      Confirm New Password
                    </label>
                    <div className="relative">
                      <input
                        id="confirm-pass"
                        name="confirm-new-password"
                        type={showConfirmPassword ? "text" : "password"}
                        autoComplete="new-password"
                        required
                        value={confirmPassword}
                        onChange={(e) => setConfirmPassword(e.target.value)}
                        placeholder="Re-enter password"
                        className="w-full min-h-[44px] pl-3.5 pr-11 py-2.5 rounded-xl bg-surface-2 border border-line text-sm text-fg placeholder:text-fg-subtle focus:outline-none focus:border-brand focus:ring-2 focus:ring-brand/15 transition-colors duration-150"
                      />
                      <button
                        type="button"
                        onClick={() => setShowConfirmPassword((prev) => !prev)}
                        aria-label={showConfirmPassword ? "Hide confirm password" : "Show confirm password"}
                        className="absolute right-0 top-1/2 -translate-y-1/2 min-w-[44px] min-h-[44px] flex items-center justify-center text-fg-muted hover:text-fg cursor-pointer"
                      >
                        {showConfirmPassword ? <EyeOff className="w-4 h-4" /> : <Eye className="w-4 h-4" />}
                      </button>
                    </div>
                  </div>
                  <div className="p-3 rounded-xl bg-surface-2 border border-line flex items-start gap-2 text-xs text-fg-muted">
                    <ShieldCheck className="w-4 h-4 text-brand shrink-0 mt-0.5" />
                    <span>All other active sessions will be signed out once your password changes.</span>
                  </div>
                  <Button type="submit" variant="primary" size="lg" fullWidth disabled={isSubmitting}>
                    {isSubmitting ? "Updating Password..." : "Update Password"}
                  </Button>
                </form>
              )}

              <div className="pt-2 border-t border-line text-center">
                <Link
                  href="/login"
                  className="inline-flex items-center gap-1.5 text-xs font-semibold text-brand hover:underline"
                >
                  <ArrowLeft className="w-3.5 h-3.5" />
                  <span>Back to Sign In</span>
                </Link>
              </div>
            </>
          )}
        </div>
      </main>

      <footer className="text-center text-xs text-fg-subtle">
        Office of the Registrar · UniCampus Account Recovery
      </footer>
    </div>
  );
}
