"use client";

import { memo, useEffect, useState } from "react";
import { Check, CheckCircle2, Copy, Eye, EyeOff, KeyRound, Monitor, ShieldCheck, Smartphone } from "lucide-react";
import { Switch } from "@/components/common/Switch";
import { Badge } from "@/components/ui/Badge";
import { Button } from "@/components/ui/Button";
import { Modal } from "@/components/ui/Modal";
import {
  supabaseSyncBridge,
  type SyncMfaEnrollment,
  type SyncMfaStatus,
} from "@/lib/supabase/syncBridge";
import { SETTINGS_INPUT_CLASS, type SettingsFormState } from "./settingsTypes";

function summarizeUserAgent(ua: string): string {
  if (!ua) return "Current Web Browser • Active now";
  const browser = ua.includes("Edg/")
    ? "Microsoft Edge"
    : ua.includes("Chrome/") && !ua.includes("Chromium")
    ? "Google Chrome"
    : ua.includes("Firefox/")
    ? "Mozilla Firefox"
    : ua.includes("Safari/") && !ua.includes("Chrome/")
    ? "Safari"
    : "Web Browser";
  const os = ua.includes("Windows")
    ? "Windows"
    : ua.includes("Mac OS X")
    ? "macOS"
    : ua.includes("Android")
    ? "Android"
    : ua.includes("iPhone") || ua.includes("iPad")
    ? "iOS"
    : ua.includes("Linux")
    ? "Linux"
    : "Desktop";
  return `${browser} on ${os} • Active session`;
}

interface SecurityTabProps {
  twoFactor: boolean;
  currentPassword: string;
  newPassword: string;
  confirmPassword: string;
  hasPassword?: boolean;
  otherSessionsActive: boolean;
  isDemoMode?: boolean;
  isLiveMfa?: boolean;
  mfaLoading?: boolean;
  mfaStatus?: SyncMfaStatus | null;
  isMaintenanceLocked?: boolean;
  onToggleTwoFactor: (val: boolean) => void;
  onRefreshMfa?: () => Promise<void> | void;
  onNotify?: (message: string, tone?: "success" | "danger") => void;
  onCurrentPasswordChange: (val: string) => void;
  onNewPasswordChange: (val: string) => void;
  onConfirmPasswordChange: (val: string) => void;
  onPasswordSubmit: (e: React.FormEvent) => void;
  onSignOutOtherSessions: () => void;
}

export const SecurityTab = memo(function SecurityTab({
  twoFactor,
  currentPassword,
  newPassword,
  confirmPassword,
  hasPassword = true,
  otherSessionsActive,
  isDemoMode = false,
  isLiveMfa = false,
  mfaLoading = false,
  mfaStatus = null,
  isMaintenanceLocked = false,
  onToggleTwoFactor,
  onRefreshMfa,
  onNotify,
  onCurrentPasswordChange,
  onNewPasswordChange,
  onConfirmPasswordChange,
  onPasswordSubmit,
  onSignOutOtherSessions,
}: SecurityTabProps) {
  const [browserSummary, setBrowserSummary] = useState("Current Web Browser • Active now");
  const [showCurrentPw, setShowCurrentPw] = useState(false);
  const [showNewPw, setShowNewPw] = useState(false);
  const [showConfirmPw, setShowConfirmPw] = useState(false);

  // Live TOTP enrollment modal state
  const [enrollModalOpen, setEnrollModalOpen] = useState(false);
  const [enrolling, setEnrolling] = useState(false);
  const [enrollment, setEnrollment] = useState<SyncMfaEnrollment | null>(null);
  const [enrollCode, setEnrollCode] = useState("");
  const [enrollError, setEnrollError] = useState<string | null>(null);
  const [verifyingEnroll, setVerifyingEnroll] = useState(false);
  const [copiedSecret, setCopiedSecret] = useState(false);

  // Live TOTP unenroll confirmation modal state
  const [disableModalOpen, setDisableModalOpen] = useState(false);
  const [disableCode, setDisableCode] = useState("");
  const [disableRequiresCode, setDisableRequiresCode] = useState(false);
  const [disableError, setDisableError] = useState<string | null>(null);
  const [unenrolling, setUnenrolling] = useState(false);

  useEffect(() => {
    if (typeof navigator === "undefined") return;
    const summary = summarizeUserAgent(navigator.userAgent);
    queueMicrotask(() => setBrowserSummary(summary));
  }, []);

  const handleTwoFactorSwitch = async (nextVal: boolean) => {
    if (isMaintenanceLocked) return;

    if (!isLiveMfa) {
      onToggleTwoFactor(nextVal);
      return;
    }

    if (nextVal) {
      setEnrollError(null);
      setEnrollCode("");
      setEnrollment(null);
      setEnrollModalOpen(true);
      setEnrolling(true);
      const res = await supabaseSyncBridge.enrollTotpFactor("UniCampus Authenticator");
      setEnrolling(false);
      if (!res.ok || !res.enrollment) {
        const msg = res.error || "Could not start authenticator enrollment.";
        setEnrollError(msg);
        onNotify?.(msg, "danger");
        return;
      }
      setEnrollment(res.enrollment);
    } else {
      setDisableError(null);
      setDisableCode("");
      setDisableRequiresCode(mfaStatus?.aal !== "aal2");
      setDisableModalOpen(true);
    }
  };

  const handleVerifyEnrollment = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!enrollment) return;
    setVerifyingEnroll(true);
    setEnrollError(null);
    const res = await supabaseSyncBridge.verifyTotpFactor(enrollment.factorId, enrollCode);
    setVerifyingEnroll(false);
    if (!res.ok) {
      setEnrollError(res.error || "Invalid 6-digit verification code.");
      return;
    }
    setEnrollModalOpen(false);
    setEnrollment(null);
    setEnrollCode("");
    onToggleTwoFactor(true);
    await onRefreshMfa?.();
    onNotify?.("Authenticator 2FA verified and enabled on your account.", "success");
  };

  const handleConfirmUnenroll = async (e: React.FormEvent) => {
    e.preventDefault();
    const factorId = mfaStatus?.verifiedFactorId;
    if (!factorId) {
      setDisableModalOpen(false);
      onToggleTwoFactor(false);
      return;
    }
    setUnenrolling(true);
    setDisableError(null);
    const res = await supabaseSyncBridge.unenrollTotpFactor(
      factorId,
      disableRequiresCode ? disableCode : undefined
    );
    setUnenrolling(false);
    if (!res.ok) {
      if (res.requiresCode) setDisableRequiresCode(true);
      setDisableError(res.error || "Could not disable two-factor authentication.");
      return;
    }
    setDisableModalOpen(false);
    setDisableCode("");
    onToggleTwoFactor(false);
    await onRefreshMfa?.();
    onNotify?.("Two-factor authentication has been disabled.", "success");
  };

  const handleCopySecret = async () => {
    if (!enrollment?.secret || typeof navigator === "undefined" || !navigator.clipboard) return;
    await navigator.clipboard.writeText(enrollment.secret).catch(() => {});
    setCopiedSecret(true);
    setTimeout(() => setCopiedSecret(false), 1500);
  };

  return (
    <div className="space-y-5 max-w-3xl">
      {/* Two-Factor Authentication */}
      <div className="rounded-2xl bg-surface border border-line p-6 space-y-4">
        <div className="flex flex-wrap items-center justify-between gap-2">
          <h2 className="text-base font-semibold text-fg">
            Security &amp; Account Access
          </h2>
          {isLiveMfa ? (
            <Badge variant={twoFactor ? "success" : "neutral"}>
              {mfaLoading ? "Checking…" : twoFactor ? "TOTP Active" : "Disabled"}
            </Badge>
          ) : (
            <Badge variant="warning">Demo Mode</Badge>
          )}
        </div>

        <div className="flex items-center justify-between gap-4 p-4 rounded-xl bg-canvas border border-line">
          <div className="space-y-0.5">
            <h3 className="text-sm font-medium text-fg">
              Two-Factor Authentication (2FA)
            </h3>
            <p className="text-xs text-fg-muted">
              {isLiveMfa
                ? "Protect your account using any TOTP authenticator app (Google Authenticator, 1Password, Authy)."
                : "Secure your institutional portal with authenticator OTP verification."}
            </p>
          </div>
          <Switch
            checked={twoFactor}
            onChange={(val) => void handleTwoFactorSwitch(val)}
            disabled={isMaintenanceLocked || (isLiveMfa && mfaLoading)}
            ariaLabel="Toggle two-factor authentication"
          />
        </div>

        <div className="flex items-center justify-between gap-3 flex-wrap p-4 rounded-xl bg-canvas border border-line">
          <div className="space-y-0.5 min-w-0">
            <h3 className="text-sm font-medium text-fg">
              Institutional Session
            </h3>
            <p className="text-xs text-fg-muted">
              {isLiveMfa && mfaStatus?.aal === "aal2"
                ? "Verified at AAL2 with active TOTP authenticator challenge."
                : "Signed in with your verified UniCampus institutional credentials."}
            </p>
          </div>
          <Badge variant="success">Verified</Badge>
        </div>
      </div>

      {/* Set / Change Password Form */}
      <form
        onSubmit={onPasswordSubmit}
        className="rounded-2xl bg-surface border border-line p-6 space-y-4"
      >
        <div className="space-y-1">
          <div className="flex items-center justify-between gap-2 flex-wrap">
            <div className="flex items-center gap-2">
              <KeyRound className="w-4 h-4 text-brand" />
              <h2 className="text-base font-semibold text-fg">
                {hasPassword ? "Change Password" : "Set Account Password"}
              </h2>
            </div>
            {!hasPassword && (
              <Badge variant="neutral">Not set yet</Badge>
            )}
          </div>
          <p className="text-xs text-fg-muted">
            {hasPassword
              ? "Confirm your current password, then enter your new password twice."
              : "You signed in with a linked account. Add a password so you can also sign in with your email."}
          </p>
        </div>

        <div className="grid grid-cols-1 sm:grid-cols-2 gap-4">
          {hasPassword && (
            <div className="space-y-1.5 sm:col-span-2">
              <label
                htmlFor="settings-current-password"
                className="block text-xs font-medium text-fg"
              >
                Current Password
              </label>
              <div className="relative">
                <input
                  id="settings-current-password"
                  type={showCurrentPw ? "text" : "password"}
                  disabled={isMaintenanceLocked}
                  value={currentPassword}
                  onChange={(e) => onCurrentPasswordChange(e.target.value)}
                  placeholder="Enter current password"
                  className={`${SETTINGS_INPUT_CLASS} pr-11`}
                />
                <button
                  type="button"
                  onClick={() => setShowCurrentPw((prev) => !prev)}
                  className="absolute right-0 top-1/2 -translate-y-1/2 min-w-[44px] min-h-[44px] flex items-center justify-center text-fg-muted hover:text-fg cursor-pointer"
                  aria-label={showCurrentPw ? "Hide current password" : "Show current password"}
                >
                  {showCurrentPw ? <EyeOff className="w-4 h-4" /> : <Eye className="w-4 h-4" />}
                </button>
              </div>
            </div>
          )}

          <div className="space-y-1.5">
            <label
              htmlFor="settings-new-password"
              className="block text-xs font-medium text-fg"
            >
              New Password
            </label>
            <div className="relative">
              <input
                id="settings-new-password"
                type={showNewPw ? "text" : "password"}
                disabled={isMaintenanceLocked}
                value={newPassword}
                onChange={(e) => onNewPasswordChange(e.target.value)}
                placeholder="Minimum 8 characters"
                className={`${SETTINGS_INPUT_CLASS} pr-11`}
              />
              <button
                type="button"
                onClick={() => setShowNewPw((prev) => !prev)}
                className="absolute right-0 top-1/2 -translate-y-1/2 min-w-[44px] min-h-[44px] flex items-center justify-center text-fg-muted hover:text-fg cursor-pointer"
                aria-label={showNewPw ? "Hide new password" : "Show new password"}
              >
                {showNewPw ? <EyeOff className="w-4 h-4" /> : <Eye className="w-4 h-4" />}
              </button>
            </div>
          </div>

          <div className="space-y-1.5">
            <label
              htmlFor="settings-confirm-password"
              className="block text-xs font-medium text-fg"
            >
              Confirm New Password
            </label>
            <div className="relative">
              <input
                id="settings-confirm-password"
                type={showConfirmPw ? "text" : "password"}
                disabled={isMaintenanceLocked}
                value={confirmPassword}
                onChange={(e) => onConfirmPasswordChange(e.target.value)}
                placeholder="Re-enter new password"
                className={`${SETTINGS_INPUT_CLASS} pr-11`}
              />
              <button
                type="button"
                onClick={() => setShowConfirmPw((prev) => !prev)}
                className="absolute right-0 top-1/2 -translate-y-1/2 min-w-[44px] min-h-[44px] flex items-center justify-center text-fg-muted hover:text-fg cursor-pointer"
                aria-label={showConfirmPw ? "Hide confirm password" : "Show confirm password"}
              >
                {showConfirmPw ? <EyeOff className="w-4 h-4" /> : <Eye className="w-4 h-4" />}
              </button>
            </div>
            {confirmPassword.length > 0 && newPassword !== confirmPassword && (
              <p className="text-xs text-danger">
                New password entries do not match yet.
              </p>
            )}
          </div>
        </div>

        {/* Rule checklist shown upfront */}
        <ul className="flex flex-wrap gap-x-4 gap-y-1.5 text-xs pt-0.5">
          {[
            { label: "8+ characters", ok: newPassword.length >= 8 },
            { label: "At least one number", ok: /\d/.test(newPassword) },
            { label: "One capital letter", ok: /[A-Z]/.test(newPassword) },
          ].map((rule) => (
            <li
              key={rule.label}
              className={`inline-flex items-center gap-1.5 ${
                rule.ok ? "text-success" : "text-fg-muted"
              }`}
            >
              <CheckCircle2 className="w-3.5 h-3.5 shrink-0" />
              <span>{rule.label}</span>
            </li>
          ))}
        </ul>

        <div className="flex justify-end pt-2">
          <Button type="submit" variant="primary" size="sm" disabled={isMaintenanceLocked}>
            {hasPassword ? "Update Password" : "Set Password"}
          </Button>
        </div>
      </form>

      {/* Active Sessions */}
      <div className="rounded-2xl bg-surface border border-line p-6 space-y-4">
        <div className="flex flex-wrap items-center justify-between gap-3">
          <div>
            <h2 className="text-base font-semibold text-fg">Active Sessions</h2>
            <p className="text-xs text-fg-muted mt-0.5">
              Devices currently signed in to your UniCampus account.
            </p>
          </div>
          {otherSessionsActive && (
            <Button
              variant="secondary"
              size="sm"
              disabled={isMaintenanceLocked}
              onClick={onSignOutOtherSessions}
            >
              Sign out other sessions
            </Button>
          )}
        </div>

        <div className="space-y-2.5">
          <div className="flex items-center justify-between gap-3 p-3.5 rounded-xl bg-canvas border border-line">
            <div className="flex items-center gap-3 min-w-0">
              <div className="w-9 h-9 rounded-xl bg-surface-2 border border-line flex items-center justify-center text-brand shrink-0">
                <Monitor className="w-4 h-4" />
              </div>
              <div className="min-w-0">
                <p className="text-sm font-medium text-fg truncate">
                  Current Browser Session
                </p>
                <p className="text-xs text-fg-muted truncate">{browserSummary}</p>
              </div>
            </div>
            <Badge variant="success">Current</Badge>
          </div>

          {otherSessionsActive && (
            <div className="flex items-center justify-between gap-3 p-3.5 rounded-xl bg-canvas border border-line">
              <div className="flex items-center gap-3 min-w-0">
                <div className="w-9 h-9 rounded-xl bg-surface-2 border border-line flex items-center justify-center text-fg-muted shrink-0">
                  <Smartphone className="w-4 h-4" />
                </div>
                <div className="min-w-0">
                  <p className="text-sm font-medium text-fg truncate">
                    Other Active Sessions
                  </p>
                  <p className="text-xs text-fg-muted">
                    {isDemoMode
                      ? "Preview: additional browser or device logins"
                      : "Other browsers or devices signed in via Supabase Auth"}
                  </p>
                </div>
              </div>
              <Badge variant="neutral">Revocable</Badge>
            </div>
          )}
        </div>
      </div>

      {/* Modal 1: Enroll TOTP Authenticator */}
      <Modal
        open={enrollModalOpen}
        onClose={() => {
          if (!verifyingEnroll) setEnrollModalOpen(false);
        }}
        size="sm"
        title={
          <div className="flex items-center gap-2.5">
            <div className="w-8 h-8 rounded-xl bg-brand-soft text-brand flex items-center justify-center shrink-0">
              <ShieldCheck className="w-4 h-4" aria-hidden="true" />
            </div>
            <span>Enable Authenticator 2FA</span>
          </div>
        }
        description="Scan the QR code with your authenticator app and enter the 6-digit code."
      >
        {enrolling ? (
          <div className="py-10 flex flex-col items-center justify-center gap-2 text-xs text-fg-muted">
            <div className="w-6 h-6 rounded-full border-2 border-brand border-t-transparent animate-spin" />
            <span>Generating TOTP authenticator secret…</span>
          </div>
        ) : (
          <form onSubmit={(e) => void handleVerifyEnrollment(e)} className="space-y-4">
            {enrollment && (
              <>
                <div className="flex justify-center p-4 rounded-2xl bg-canvas border border-line">
                  {/* eslint-disable-next-line @next/next/no-img-element */}
                  <img
                    src={enrollment.qrCodeDataUrl}
                    alt="TOTP Authenticator QR Code"
                    width={192}
                    height={192}
                    className="w-48 h-48 rounded-lg"
                  />
                </div>

                <div className="p-3 rounded-xl bg-surface-2 border border-line space-y-1">
                  <div className="flex items-center justify-between gap-2">
                    <span className="text-xs font-medium text-fg-muted">
                      Manual Setup Key
                    </span>
                    <button
                      type="button"
                      onClick={() => void handleCopySecret()}
                      className="min-h-[44px] px-2 inline-flex items-center gap-1 text-xs font-semibold text-brand hover:underline cursor-pointer"
                    >
                      {copiedSecret ? (
                        <>
                          <Check className="w-3.5 h-3.5" />
                          Copied
                        </>
                      ) : (
                        <>
                          <Copy className="w-3.5 h-3.5" />
                          Copy Key
                        </>
                      )}
                    </button>
                  </div>
                  <p className="font-mono text-xs text-fg break-all select-all">
                    {enrollment.secret}
                  </p>
                </div>

                <div className="space-y-1.5">
                  <label
                    htmlFor="mfa-enroll-code"
                    className="block text-xs font-semibold text-fg"
                  >
                    6-Digit Verification Code
                  </label>
                  <input
                    id="mfa-enroll-code"
                    type="text"
                    inputMode="numeric"
                    autoComplete="one-time-code"
                    maxLength={6}
                    required
                    value={enrollCode}
                    onChange={(e) => setEnrollCode(e.target.value.replace(/\D/g, ""))}
                    placeholder="123456"
                    className="w-full min-h-[44px] px-3.5 py-2 rounded-xl bg-canvas border border-line text-sm font-mono tracking-widest text-fg focus:outline-none focus:border-brand focus:ring-2 focus:ring-brand/15"
                  />
                </div>
              </>
            )}

            {enrollError && (
              <div
                role="alert"
                className="p-3 rounded-xl bg-danger-light border border-danger/25 text-xs text-danger"
              >
                {enrollError}
              </div>
            )}

            <div className="flex items-center justify-end gap-2 pt-1">
              <Button
                type="button"
                variant="ghost"
                size="sm"
                className="min-h-[44px]"
                disabled={verifyingEnroll}
                onClick={() => setEnrollModalOpen(false)}
              >
                Cancel
              </Button>
              <Button
                type="submit"
                variant="primary"
                size="sm"
                className="min-h-[44px]"
                disabled={!enrollment || verifyingEnroll || enrollCode.length !== 6}
              >
                {verifyingEnroll ? "Verifying…" : "Verify & Enable"}
              </Button>
            </div>
          </form>
        )}
      </Modal>

      {/* Modal 2: Disable TOTP Authenticator */}
      <Modal
        open={disableModalOpen}
        onClose={() => {
          if (!unenrolling) setDisableModalOpen(false);
        }}
        size="sm"
        title="Disable Two-Factor Authentication"
        description="Removing your authenticator factor lowers account protection to password-only sign-in."
      >
        <form onSubmit={(e) => void handleConfirmUnenroll(e)} className="space-y-4">
          {disableRequiresCode && (
            <div className="space-y-1.5">
              <label
                htmlFor="mfa-disable-code"
                className="block text-xs font-semibold text-fg"
              >
                Confirm 6-Digit Authenticator Code
              </label>
              <input
                id="mfa-disable-code"
                type="text"
                inputMode="numeric"
                autoComplete="one-time-code"
                maxLength={6}
                required
                value={disableCode}
                onChange={(e) => setDisableCode(e.target.value.replace(/\D/g, ""))}
                placeholder="123456"
                className="w-full min-h-[44px] px-3.5 py-2 rounded-xl bg-canvas border border-line text-sm font-mono tracking-widest text-fg focus:outline-none focus:border-brand focus:ring-2 focus:ring-brand/15"
              />
              <p className="text-xs text-fg-muted">
                Supabase requires an active AAL2 verification code before removing a verified TOTP factor.
              </p>
            </div>
          )}

          {disableError && (
            <div
              role="alert"
              className="p-3 rounded-xl bg-danger-light border border-danger/25 text-xs text-danger"
            >
              {disableError}
            </div>
          )}

          <div className="flex items-center justify-end gap-2 pt-1">
            <Button
              type="button"
              variant="ghost"
              size="sm"
              className="min-h-[44px]"
              disabled={unenrolling}
              onClick={() => setDisableModalOpen(false)}
            >
              Keep 2FA Active
            </Button>
            <Button
              type="submit"
              variant="danger"
              size="sm"
              className="min-h-[44px]"
              disabled={unenrolling || (disableRequiresCode && disableCode.length !== 6)}
            >
              {unenrolling ? "Disabling…" : "Disable 2FA"}
            </Button>
          </div>
        </form>
      </Modal>
    </div>
  );
});

export type { SettingsFormState };
