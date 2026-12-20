"use client";

import React, { useEffect, useRef, useState } from "react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { motion, useReducedMotion } from "framer-motion";
import { 
  AlertCircle,
  Eye, 
  EyeOff, 
  ArrowRight
} from "lucide-react";
import { useAdminAuth } from "@/context/AdminAuthContext";
import { resolveLoginPortalFromRoleParam } from "@/lib/routeAccess";
import {
  ADMIN_SETTINGS_UPDATED_EVENT,
  hydrateAdminSettingsFromSupabase,
  readAdminSettings,
} from "@/lib/adminSettings";
import {
  DEFAULT_INSTITUTION_BRANDING,
  getInstitutionBranding,
  type InstitutionBranding,
} from "@/lib/programTerminology";
import { adminService } from "@/lib/services/adminService";
import { notifySystem } from "@/lib/systemNotifications";
import { supabaseSyncBridge } from "@/lib/supabase/syncBridge";
import { ThemeToggle } from "@/components/common/ThemeToggle";
import { CampusLottie } from "@/components/common/CampusLottie";
import { Button } from "@/components/ui/Button";
import { Collapse } from "@/components/ui/Collapse";
import { Modal } from "@/components/ui/Modal";

type PortalType = "student" | "faculty" | "admin";

function formatAuthError(raw: string): { message: string; isCredentialError: boolean } {
  const lower = raw.toLowerCase();
  if (
    lower.includes("invalid login credentials") ||
    lower.includes("invalid credentials") ||
    lower.includes("wrong password") ||
    lower.includes("user not found")
  ) {
    return {
      message: "Incorrect email or password. Double-check your credentials or reset your password.",
      isCredentialError: true,
    };
  }
  if (lower.includes("email not confirmed")) {
    return {
      message: "Please verify your email address from the confirmation link before signing in.",
      isCredentialError: false,
    };
  }
  if (lower.includes("too many requests") || lower.includes("rate limit")) {
    return {
      message: "Too many sign-in attempts. Please wait a moment before trying again.",
      isCredentialError: false,
    };
  }
  return { message: raw, isCredentialError: false };
}

export default function LoginPage() {
  const router = useRouter();
  const prefersReducedMotion = useReducedMotion();
  const passwordInputRef = useRef<HTMLInputElement>(null);
  const { loginAsStudent, loginAsFaculty, loginAsAdmin, loginAsDeptAdmin, loginWithSupabaseProfile } = useAdminAuth();

  const isLiveMode = supabaseSyncBridge.isLive();
  const [branding, setBranding] = useState<InstitutionBranding>(DEFAULT_INSTITUTION_BRANDING);
  const [activePortal, setActivePortal] = useState<PortalType>("student");
  const [emailOrId, setEmailOrId] = useState("");
  const [password, setPassword] = useState("");
  const [showPassword, setShowPassword] = useState(false);
  const [isLoading, setIsLoading] = useState(false);
  const [isGoogleLoading, setIsGoogleLoading] = useState(false);
  const [redirectingPortal, setRedirectingPortal] = useState<{
    label: string;
    userName: string;
  } | null>(null);
  const redirectFallbackTimerRef = useRef<number | null>(null);
  const [authError, setAuthError] = useState<string | null>(null);
  const [isCredentialError, setIsCredentialError] = useState(false);
  const [helpModalOpen, setHelpModalOpen] = useState(false);

  // Hydrate white-label institution branding (works pre-auth)
  useEffect(() => {
    const syncBranding = () => {
      setBranding(getInstitutionBranding(readAdminSettings()));
    };
    queueMicrotask(syncBranding);
    void hydrateAdminSettingsFromSupabase().then((settings) => {
      setBranding(getInstitutionBranding(settings));
    });
    window.addEventListener(ADMIN_SETTINGS_UPDATED_EVENT, syncBranding);
    return () => {
      window.removeEventListener(ADMIN_SETTINGS_UPDATED_EVENT, syncBranding);
    };
  }, []);

  // Cleanup portal redirect fallback timer on unmount
  useEffect(() => {
    return () => {
      if (redirectFallbackTimerRef.current !== null) {
        window.clearTimeout(redirectFallbackTimerRef.current);
        redirectFallbackTimerRef.current = null;
      }
    };
  }, []);

  const beginPortalRedirect = (href: string, label: string, userName: string) => {
    setRedirectingPortal({ label, userName });
    if (redirectFallbackTimerRef.current !== null) {
      window.clearTimeout(redirectFallbackTimerRef.current);
    }
    redirectFallbackTimerRef.current = window.setTimeout(() => {
      redirectFallbackTimerRef.current = null;
      setRedirectingPortal(null);
      setIsLoading(false);
    }, 8000);
    if (isLiveMode && typeof window !== "undefined") {
      // Clean document navigation carries fresh Supabase SSR cookies and bypasses
      // any cached unauthenticated proxy redirect in Next.js App Router.
      window.location.replace(href);
      return;
    }
    router.replace(href);
  };

  // Reset loading spinners when returning via browser Back button (bfcache)
  useEffect(() => {
    const resetSpinners = () => {
      setIsLoading(false);
      setIsGoogleLoading(false);
    };
    const onPageShow = () => {
      resetSpinners();
      setRedirectingPortal(null);
    };
    const onVisibility = () => {
      if (document.visibilityState === "visible") {
        resetSpinners();
      }
    };
    window.addEventListener("pageshow", onPageShow);
    document.addEventListener("visibilitychange", onVisibility);
    return () => {
      window.removeEventListener("pageshow", onPageShow);
      document.removeEventListener("visibilitychange", onVisibility);
    };
  }, []);
  useEffect(() => {
    if (typeof window === "undefined") return;
    const params = new URLSearchParams(window.location.search);
    const rolePortal = resolveLoginPortalFromRoleParam(params.get("role"));
    const oauthStatus = params.get("oauth_status");
    const oauthError = params.get("oauth_error");
    const reason = params.get("reason");
    queueMicrotask(() => {
      if (rolePortal) {
        setActivePortal(rolePortal);
      }
      if (oauthStatus === "pending") {
        setAuthError(
          "Your Google account is registered and pending verification by your Department Admin or Central Admin."
        );
      } else if (oauthStatus === "rejected") {
        setAuthError(
          `Application rejected: "${reason || "Please review admin feedback"}".`
        );
      } else if (oauthStatus === "suspended") {
        setAuthError("This account is currently suspended. Contact the Registrar office.");
      } else if (oauthError) {
        setAuthError("Could not complete Google Sign-In. Please try again.");
      }
    });
  }, []);

  const handlePortalSwitch = (portal: PortalType) => {
    setActivePortal(portal);
    setAuthError(null);
    setIsCredentialError(false);
  };

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    setAuthError(null);
    setIsCredentialError(false);
    setIsLoading(true);

    const trimmedId = emailOrId.trim();
    const isDemoCredential = false;

    // In Live Mode, ALWAYS authenticate credentials against Supabase Auth first
    if (isLiveMode) {
      if (!trimmedId.includes("@")) {
        setIsLoading(false);
        setAuthError("Please enter your institutional email address to sign in.");
        setIsCredentialError(true);
        return;
      }

      const result = await supabaseSyncBridge.signInWithPassword(trimmedId, password);
      if (result.profile) {
        const status =
          result.profile.account_status ||
          (result.profile.is_approved ? "active" : "pending");
        if (status === "rejected") {
          await supabaseSyncBridge.signOut();
          setIsLoading(false);
          setAuthError(
            `Your registration was not approved: "${result.profile.rejection_reason || "Please review admin feedback"}". Use Register → Check Status to correct and re-apply.`
          );
          return;
        }
        if (status === "pending" || !result.profile.is_approved) {
          await supabaseSyncBridge.signOut();
          setIsLoading(false);
          setAuthError(
            "Your institutional account is still pending verification by Academic Administration."
          );
          return;
        }
        if (status === "suspended") {
          await supabaseSyncBridge.signOut();
          setIsLoading(false);
          setAuthError("This account is currently suspended. Contact the Registrar office.");
          return;
        }

        loginWithSupabaseProfile(result.profile);
        const displayName = result.profile.full_name || trimmedId;

        // If an Admin issued a temporary password, force the user to choose a new permanent password
        if (result.mustChangePassword) {
          notifySystem({
            title: "Temporary Password Used",
            message: "Please create a new permanent password to secure your account.",
            tone: "warning",
            durationMs: 5500,
          });
          beginPortalRedirect(
            "/forgot-password?recovery=1&temp=1",
            "Security Setup",
            displayName
          );
          return;
        }

        const portalLabel =
          result.profile.role === "admin"
            ? "Admin Console"
            : result.profile.role === "teacher"
            ? "Faculty Portal"
            : "Student Portal";
        const targetHref =
          result.profile.role === "admin"
            ? "/admin/dashboard"
            : result.profile.role === "teacher"
            ? "/teacher/dashboard"
            : "/dashboard";
        notifySystem({
          title: `Signed in to ${portalLabel}`,
          message: `Welcome back, ${displayName}.`,
          tone: "success",
        });
        beginPortalRedirect(targetHref, portalLabel, displayName);
        return;
      }

      setIsLoading(false);
      const formatted = formatAuthError(result.error || "Invalid login credentials");
      setAuthError(formatted.message);
      setIsCredentialError(formatted.isCredentialError);
      if (formatted.isCredentialError) {
        requestAnimationFrame(() => {
          passwordInputRef.current?.focus();
          passwordInputRef.current?.select();
        });
      }
      return;
    }

    // Offline/Demo Mode: check locally registered applicant status
    if (!isDemoCredential) {
      const localMatch = adminService.getProfileByEmail(trimmedId);
      if (localMatch) {
        const localStatus =
          localMatch.account_status || (localMatch.is_approved ? "active" : "pending");
        if (localStatus === "rejected") {
          setIsLoading(false);
          setAuthError(
            `Application rejected: "${localMatch.rejection_reason || "Please review admin feedback"}". Open Register → Check Status to correct and re-apply.`
          );
          return;
        }
        if (localStatus === "pending" || !localMatch.is_approved) {
          setIsLoading(false);
          setAuthError(
            "Your registration and admission payment proof are pending verification by your Department Admin or Central Admin."
          );
          return;
        }
        if (localStatus === "suspended") {
          setIsLoading(false);
          setAuthError("This account is currently suspended. Contact the Registrar office.");
          return;
        }

        loginWithSupabaseProfile(localMatch);
        const localDisplayName = localMatch.full_name || trimmedId;
        const localPortalLabel =
          localMatch.role === "admin"
            ? "Admin Console"
            : localMatch.role === "teacher"
            ? "Faculty Portal"
            : "Student Portal";
        const localTargetHref =
          localMatch.role === "admin"
            ? "/admin/dashboard"
            : localMatch.role === "teacher"
            ? "/teacher/dashboard"
            : "/dashboard";
        notifySystem({
          title: `Signed in to ${localPortalLabel}`,
          message: `Welcome back, ${localDisplayName}.`,
          tone: "success",
        });
        beginPortalRedirect(localTargetHref, localPortalLabel, localDisplayName);
        return;
      }
    }

    // Instant demo portal sign-in (works offline & preserves E2E flows)
    setTimeout(() => {
      if (activePortal === "student") {
        loginAsStudent();
        notifySystem({
          title: "Signed in to Student Portal",
          message: "Welcome back.",
          tone: "success",
        });
        beginPortalRedirect("/dashboard", "Student Portal", trimmedId || "Student");
      } else if (activePortal === "faculty") {
        loginAsFaculty();
        notifySystem({
          title: "Signed in to Faculty Portal",
          message: "Welcome back.",
          tone: "success",
        });
        beginPortalRedirect("/teacher/dashboard", "Faculty Portal", trimmedId || "Faculty");
      } else {
        const deptMatch = trimmedId.match(/^(cse|eee|bba)\.admin@/i);
        if (deptMatch) {
          loginAsDeptAdmin(`dept-${deptMatch[1].toLowerCase()}`);
          notifySystem({
            title: "Signed in to Department Admin Console",
            message: `Scoped to ${deptMatch[1].toUpperCase()} Department.`,
            tone: "success",
          });
          beginPortalRedirect(
            "/admin/dashboard",
            "Department Admin Console",
            `${deptMatch[1].toUpperCase()} Admin`
          );
        } else {
          loginAsAdmin();
          notifySystem({
            title: "Signed in to Admin Console",
            message: "Central Administration session is active.",
            tone: "success",
          });
          beginPortalRedirect("/admin/dashboard", "Admin Console", trimmedId || "Admin");
        }
      }
    }, 350);
  };

  const handleSSOLogin = async (provider: "google" | "microsoft") => {
    setAuthError(null);
    if (provider === "google") {
      setIsGoogleLoading(true);
    } else {
      setIsLoading(true);
    }

    if (provider === "google" && supabaseSyncBridge.isLive()) {
      const { error } = await supabaseSyncBridge.signInWithGoogle();
      if (error) {
        setIsGoogleLoading(false);
        setAuthError(
          error.toLowerCase().includes("provider")
            ? "Google OAuth is not enabled yet in your Supabase Dashboard (Authentication → Providers → Google)."
            : error
        );
      }
      return;
    }

    if (supabaseSyncBridge.isLive()) {
      setIsLoading(false);
      setAuthError("Microsoft 365 SSO is not configured yet. Please sign in with Email or Google.");
      return;
    }

    setTimeout(() => {
      setIsLoading(false);
      if (activePortal === "student") {
        loginAsStudent();
        router.push("/dashboard");
      } else if (activePortal === "faculty") {
        loginAsFaculty();
        router.push("/teacher/dashboard");
      } else {
        loginAsAdmin();
        router.push("/admin/dashboard");
      }
    }, 400);
  };

  return (
    <div className="min-h-dvh flex flex-col justify-between bg-canvas text-fg px-4 py-5 sm:py-7">
      {/* Top Header */}
      <header className="max-w-[440px] w-full mx-auto flex items-center justify-between gap-3">
        <Link href="/" className="inline-flex items-center gap-2.5 min-h-[44px] min-w-0 group">
          {/* eslint-disable-next-line @next/next/no-img-element */}
          <img
            src={branding.logoUrl || "/images/unicampus_logo.png"}
            alt={branding.name}
            className="w-8 h-8 rounded-xl object-contain shrink-0"
          />
          <span className="font-semibold text-base text-fg tracking-tight truncate">
            {branding.name}
          </span>
        </Link>
        <div className="h-11 w-11 rounded-xl bg-surface border border-line flex items-center justify-center shrink-0">
          <ThemeToggle />
        </div>
      </header>

      {/* Centered Sign-In Card */}
      <main className="w-full max-w-[440px] mx-auto my-auto py-5">
        <div className="p-6 sm:p-8 rounded-[20px] bg-surface border border-line shadow-sm space-y-5">
          <div className="space-y-1 text-center">
            <CampusLottie
              name={activePortal === "faculty" ? "teacher" : activePortal === "admin" ? "routine" : "rocket"}
              className="w-16 h-16 mx-auto"
            />
            <h1 className="text-xl sm:text-2xl font-semibold text-fg tracking-tight">
              Sign in to {branding.name}
            </h1>
            {branding.tagline && (
              <p className="text-[13px] text-fg-muted">
                {branding.tagline}
              </p>
            )}
          </div>

          {/* Demo Quick-Fill Switcher (offline sandbox only — hidden in live Supabase mode) */}
          {!isLiveMode && (
          <div className="space-y-2">
            <div className="grid grid-cols-3 gap-1 p-1 rounded-xl bg-surface-2 border border-line">
              {(
                [
                  { id: "student" as const, label: "Student" },
                  { id: "faculty" as const, label: "Faculty" },
                  { id: "admin" as const, label: "Admin" },
                ] as const
              ).map((item) => {
                const isActive = activePortal === item.id;
                return (
                  <button
                    key={item.id}
                    type="button"
                    onClick={() => handlePortalSwitch(item.id)}
                    className={`relative min-h-[38px] rounded-lg text-xs font-semibold transition-colors cursor-pointer focus:outline-none z-10 ${
                      isActive ? "text-fg" : "text-fg-muted hover:text-fg"
                    }`}
                  >
                    {isActive && (
                      <motion.div
                        layoutId="login-portal-tab"
                        transition={
                          prefersReducedMotion
                            ? { duration: 0 }
                            : { duration: 0.16, ease: [0.22, 1, 0.36, 1] }
                        }
                        className="absolute inset-0 bg-surface border border-line rounded-lg shadow-2xs -z-10"
                      />
                    )}
                    {item.label}
                  </button>
                );
              })}
            </div>
          </div>
          )}

          {/* Sign In Form */}
          <form onSubmit={handleSubmit} className="space-y-4">
            <div className="space-y-1.5">
              <label htmlFor="login-identifier" className="text-xs font-semibold text-fg block">
                {isLiveMode ? "Institutional Email" : "Institutional ID or Email"}
              </label>
              <input
                id="login-identifier"
                type={isLiveMode ? "email" : "text"}
                autoComplete="email"
                required
                aria-invalid={isCredentialError || undefined}
                aria-describedby={authError ? "login-error" : undefined}
                value={emailOrId}
                onChange={(e) => {
                  setEmailOrId(e.target.value);
                  if (authError) {
                    setAuthError(null);
                    setIsCredentialError(false);
                  }
                }}
                placeholder="you@institution.edu"
                className={`w-full h-11 px-3.5 rounded-xl bg-surface border text-sm text-fg placeholder:text-fg-subtle focus:outline-none focus:ring-2 transition-colors ${
                  isCredentialError
                    ? "border-danger focus:border-danger focus:ring-danger/15"
                    : "border-line focus:border-brand focus:ring-brand/15"
                }`}
              />
            </div>

            <div className="space-y-1.5">
              <div className="flex items-center justify-between text-xs">
                <label htmlFor="login-password" className="font-semibold text-fg">Password</label>
                <Link
                  href="/forgot-password"
                  className="text-brand hover:underline font-medium"
                >
                  Forgot password?
                </Link>
              </div>
              <div className="relative">
                <input
                  ref={passwordInputRef}
                  id="login-password"
                  type={showPassword ? "text" : "password"}
                  autoComplete="current-password"
                  required
                  aria-invalid={isCredentialError || undefined}
                  aria-describedby={authError ? "login-error" : undefined}
                  value={password}
                  onChange={(e) => {
                    setPassword(e.target.value);
                    if (authError) {
                      setAuthError(null);
                      setIsCredentialError(false);
                    }
                  }}
                  placeholder="Enter your password"
                  className={`w-full h-11 pl-3.5 pr-11 rounded-xl bg-surface border text-sm text-fg placeholder:text-fg-subtle focus:outline-none focus:ring-2 transition-colors font-sans ${
                    isCredentialError
                      ? "border-danger focus:border-danger focus:ring-danger/15"
                      : "border-line focus:border-brand focus:ring-brand/15"
                  }`}
                />
                <button
                  type="button"
                  onClick={() => setShowPassword(!showPassword)}
                  className="absolute right-0 top-1/2 -translate-y-1/2 min-w-[44px] min-h-[44px] flex items-center justify-center text-fg-muted hover:text-fg cursor-pointer"
                  aria-label={showPassword ? "Hide password" : "Show password"}
                >
                  {showPassword ? <EyeOff className="w-4 h-4" /> : <Eye className="w-4 h-4" />}
                </button>
              </div>
            </div>

            {/* Inline Auth Error Feedback — smooth height & opacity expansion directly beneath credential fields */}
            <Collapse open={Boolean(authError)} suppressStackMargin spacingClassName="pt-3">
              {authError && (
                <div
                  id="login-error"
                  role="alert"
                  aria-live="polite"
                  className="p-3 rounded-xl bg-danger-light border border-danger/25 text-xs text-danger leading-relaxed flex items-start gap-2.5"
                >
                  <AlertCircle className="w-4 h-4 shrink-0 mt-0.5" aria-hidden="true" />
                  <div className="min-w-0 space-y-1">
                    <p className="font-medium">{authError}</p>
                    {(authError.toLowerCase().includes("rejected") ||
                      authError.toLowerCase().includes("declined") ||
                      authError.toLowerCase().includes("pending")) && (
                      <div className="mt-2">
                        <Link
                          href={
                            authError.toLowerCase().includes("rejected") ||
                            authError.toLowerCase().includes("declined")
                              ? "/register?mode=reapply"
                              : "/register"
                          }
                          className="inline-flex items-center gap-1 text-xs font-semibold text-brand hover:underline"
                        >
                          {authError.toLowerCase().includes("rejected") ||
                          authError.toLowerCase().includes("declined")
                            ? "Fix & Re-apply →"
                            : "Check Application Status →"}
                        </Link>
                      </div>
                    )}
                    {isCredentialError && (
                      <Link
                        href="/forgot-password"
                        className="inline-block font-semibold text-danger underline underline-offset-2 hover:opacity-80"
                      >
                        Reset your password →
                      </Link>
                    )}
                  </div>
                </div>
              )}
            </Collapse>

            {/* Submit Button - Matched h-11 Primary CTA */}
            <Button
              type="submit"
              variant="primary"
              size="lg"
              fullWidth
              loading={isLoading}
              disabled={isLoading || isGoogleLoading}
              className="h-11 rounded-xl"
              rightIcon={<ArrowRight className="w-4 h-4" />}
            >
              Sign in
            </Button>
          </form>

          {/* SSO Separator */}
          <div className="relative">
            <div className="absolute inset-0 flex items-center">
              <div className="w-full border-t border-line" />
            </div>
            <div className="relative flex justify-center text-xs">
              <span className="px-3 bg-surface text-fg-muted">or continue with</span>
            </div>
          </div>

          {/* SSO Options — Matched h-11 & rounded-xl */}
          <div className={isLiveMode ? "grid grid-cols-1" : "grid grid-cols-2 gap-3"}>
            <button
              type="button"
              onClick={() => handleSSOLogin("google")}
              disabled={isLoading || isGoogleLoading}
              className="w-full h-11 px-3.5 rounded-xl bg-surface hover:bg-surface-2 border border-line text-sm font-medium text-fg flex items-center justify-center gap-2.5 transition-colors cursor-pointer whitespace-nowrap disabled:opacity-60 disabled:cursor-not-allowed"
            >
              {isGoogleLoading ? (
                <span
                  className="w-4 h-4 rounded-full border-2 border-fg/25 border-t-fg animate-spin shrink-0"
                  aria-hidden="true"
                />
              ) : (
                <svg className="w-4 h-4 shrink-0" viewBox="0 0 24 24">
                <path
                  fill="#4285F4"
                  d="M22.56 12.25c0-.78-.07-1.53-.2-2.25H12v4.26h5.92c-.26 1.37-1.04 2.53-2.21 3.31v2.77h3.57c.08-1.92 3.28-4.74 3.28-8.09z"
                />
                <path
                  fill="#34A853"
                  d="M12 23c2.97 0 5.46-.98 7.28-2.66l-3.57-2.77c-.98.66-2.23 1.06-3.71 1.06-2.86 0-5.29-1.93-6.16-4.53H2.18v2.84C3.99 20.53 7.7 23 12 23z"
                />
                <path
                  fill="#FBBC05"
                  d="M5.84 14.09c-.22-.66-.35-1.36-.35-2.09s.13-1.43.35-2.09V7.06H2.18C1.43 8.55 1 10.22 1 12s.43 3.45 1.18 4.94l2.85-2.22.81-.63z"
                />
                <path
                  fill="#EA4335"
                  d="M12 5.38c1.62 0 3.06.56 4.21 1.64l3.15-3.15C17.45 2.09 14.97 1 12 1 7.7 1 3.99 3.47 2.18 7.06l3.66 2.84c.87-2.6 3.3-4.52 6.16-4.52z"
                />
              </svg>
              )}
              <span>{isLiveMode ? "Continue with Google" : "Google"}</span>
            </button>

            {!isLiveMode && (
              <button
                type="button"
                onClick={() => handleSSOLogin("microsoft")}
                disabled={isLoading}
                className="w-full h-11 px-3.5 rounded-xl bg-surface hover:bg-surface-2 border border-line text-sm font-medium text-fg flex items-center justify-center gap-2.5 transition-colors cursor-pointer whitespace-nowrap"
              >
                <svg className="w-4 h-4 shrink-0" viewBox="0 0 23 23">
                  <path fill="#f35325" d="M1 1h10v10H1z" />
                  <path fill="#81bc06" d="M12 1h10v10H12z" />
                  <path fill="#05a6f0" d="M1 12h10v10H1z" />
                  <path fill="#ffba08" d="M12 12h10v10H12z" />
                </svg>
                <span>Microsoft</span>
              </button>
            )}
          </div>

          <div className="pt-1 flex flex-wrap items-center justify-center gap-x-1.5 gap-y-1 text-center text-xs text-fg-muted">
            <span>New to {branding.name}?</span>
            <Link
              href="/register"
              className="text-brand font-semibold hover:underline whitespace-nowrap"
            >
              Create account
            </Link>
            <span className="text-fg-subtle">•</span>
            <Link
              href="/guardian"
              className="text-fg-muted hover:text-brand font-medium hover:underline whitespace-nowrap"
            >
              Parent / Guardian Portal
            </Link>
          </div>
        </div>
      </main>

      {/* Bottom Support Link */}
      <footer className="max-w-md w-full mx-auto flex flex-wrap items-center justify-center gap-x-1.5 gap-y-1 text-center text-xs text-fg-subtle">
        <span>Need IT assistance?</span>
        <button
          type="button"
          onClick={() => setHelpModalOpen(true)}
          className="text-fg-muted hover:text-fg underline cursor-pointer whitespace-nowrap"
        >
          Contact Campus Helpdesk
        </button>
      </footer>

      {/* CAMPUS DIRECTORY / IT HELPDESK MODAL */}
      <Modal
        open={helpModalOpen}
        onClose={() => setHelpModalOpen(false)}
        title="Campus Support & Directory"
        description="Official contacts for technical assistance and account issues."
        size="md"
        footer={
          <Button
            variant="primary"
            size="sm"
            onClick={() => setHelpModalOpen(false)}
          >
            Close Directory
          </Button>
        }
      >
        <div className="space-y-3 py-2 text-xs">
          <div className="p-3.5 rounded-xl bg-surface-2 border border-line space-y-1">
            <p className="font-semibold text-fg">Campus IT Operations Center</p>
            <p className="text-fg-muted">
              Central academic portal systems are operational. For urgent issues, contact the campus operations desk.
            </p>
          </div>

          <div className="space-y-2 text-xs">
            <div className="flex flex-col sm:flex-row sm:justify-between sm:items-center gap-0.5 sm:gap-2 py-1.5 border-b border-line">
              <span className="text-fg-muted">Direct Hotline</span>
              <span className="font-sans tabular-nums font-semibold text-fg">+880 (2) 9834-5500</span>
            </div>
            <div className="flex flex-col sm:flex-row sm:justify-between sm:items-center gap-0.5 sm:gap-2 py-1.5 border-b border-line">
              <span className="text-fg-muted">Emergency Escalation</span>
              <span className="font-sans font-semibold text-fg break-all">security@unicampus.edu</span>
            </div>
            <div className="flex flex-col sm:flex-row sm:justify-between sm:items-center gap-0.5 sm:gap-2 py-1.5">
              <span className="text-fg-muted">IT Operations Office</span>
              <span className="font-semibold text-fg">Block B, Level 3, Room 304</span>
            </div>
          </div>
        </div>
      </Modal>

      {/* Full-screen Calm Campus Transition Overlay after sign-in */}
      {redirectingPortal && (
        <div
          role="status"
          aria-live="polite"
          className="fixed inset-0 z-50 flex items-center justify-center bg-canvas px-4"
        >
          <div className="w-full max-w-[360px] rounded-[20px] bg-surface border border-line p-8 flex flex-col items-center text-center gap-4">
            {/* eslint-disable-next-line @next/next/no-img-element */}
            <img
              src={branding.logoUrl || "/images/unicampus_logo.png"}
              alt={branding.name}
              className="w-12 h-12 rounded-2xl object-contain"
            />
            <div
              className={`w-7 h-7 rounded-full border-2 border-brand/25 border-t-brand ${
                prefersReducedMotion ? "" : "animate-spin"
              }`}
              aria-hidden="true"
            />
            <div className="space-y-1">
              <p className="text-[15px] font-semibold text-fg tracking-tight">
                Opening {redirectingPortal.label}...
              </p>
              <p className="text-[13px] text-fg-muted">
                Preparing your workspace, {redirectingPortal.userName}
              </p>
            </div>
          </div>
        </div>
      )}
    </div>
  );
}
