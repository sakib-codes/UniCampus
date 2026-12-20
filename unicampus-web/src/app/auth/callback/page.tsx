"use client";

import React, { useCallback, useEffect, useRef, useState } from "react";
import { useRouter } from "next/navigation";
import {
  CheckCircle2,
  Clock,
  LogOut,
  RefreshCw,
  ShieldAlert,
  UserPlus,
} from "lucide-react";
import { getSupabaseClient } from "@/lib/supabase/client";
import { supabaseSyncBridge } from "@/lib/supabase/syncBridge";
import { notifySystem } from "@/lib/systemNotifications";
import { useAdminAuth } from "@/context/AdminAuthContext";
import { CampusLottie } from "@/components/common/CampusLottie";
import { Button } from "@/components/ui/Button";
import { Badge } from "@/components/ui/Badge";
import type { Profile } from "@/types/admin";

type CallbackViewState =
  | { kind: "loading"; message: string }
  | { kind: "not_found"; email: string; name: string }
  | { kind: "pending"; profile: Profile }
  | { kind: "rejected"; profile: Profile }
  | { kind: "suspended" };

function isIncompleteOAuthSkeletonProfile(profile: Profile): boolean {
  const status = profile.account_status || (profile.is_approved ? "active" : "pending");
  if (profile.is_approved || status !== "pending" || profile.role === "admin") {
    return false;
  }
  const hasText = (v: unknown) => typeof v === "string" && v.trim().length > 0;
  const hasObj = (v: unknown) =>
    Boolean(v && typeof v === "object" && Object.keys(v as Record<string, unknown>).length > 0);
  const hasArr = (v: unknown) => Array.isArray(v) && v.length > 0;

  return (
    !hasText(profile.department_id) &&
    !hasText(profile.student_id) &&
    !hasText(profile.teacher_code) &&
    !hasText(profile.date_of_birth) &&
    !hasText(profile.nid_or_birth_cert) &&
    !hasText(profile.present_address) &&
    !hasText(profile.father_name) &&
    !hasArr(profile.board_exams) &&
    !hasObj(profile.undergrad_dossier) &&
    !hasObj(profile.teacher_qualifications) &&
    !hasObj(profile.admission_payment)
  );
}

export default function AuthCallbackPage() {
  const router = useRouter();
  const { loginWithSupabaseProfile } = useAdminAuth();
  const [view, setView] = useState<CallbackViewState>({
    kind: "loading",
    message: "Completing Google sign-in…",
  });
  const [isRefreshing, setIsRefreshing] = useState(false);
  const hasRunInitialRef = useRef(false);
  const isEvaluatingRef = useRef(false);
  const hasRedirectedRef = useRef(false);

  const evaluateSession = useCallback(
    async (isManualRefresh = false) => {
      if (hasRedirectedRef.current || isEvaluatingRef.current) return;

      const client = getSupabaseClient();
      if (!client) {
        hasRedirectedRef.current = true;
        router.replace("/login");
        return;
      }

      isEvaluatingRef.current = true;
      if (isManualRefresh) setIsRefreshing(true);
      try {
        const params = new URLSearchParams(window.location.search);
        const hash = window.location.hash || "";
        const code = params.get("code");
        const isRecovery = params.get("type") === "recovery" || hash.includes("type=recovery");

        if (isRecovery) {
          if (code && !isManualRefresh) {
            try {
              await client.auth.exchangeCodeForSession(code);
            } catch {
              // Fall through to /forgot-password?recovery=1 so it can inspect the session.
            }
          }
          hasRedirectedRef.current = true;
          router.replace(`/forgot-password?recovery=1${hash}`);
          return;
        }

        if (code && !isManualRefresh) {
          try {
            await client.auth.exchangeCodeForSession(code);
          } catch {
            // Code may already have been exchanged on an earlier attempt/reload;
            // fall through to getUser() to verify whether a valid session exists.
          } finally {
            window.history.replaceState({}, "", "/auth/callback");
          }
        }

        const { data: userData, error: userErr } = await client.auth.getUser();
        const user = userData.user;

        if (userErr || !user) {
          hasRedirectedRef.current = true;
          router.replace("/login?oauth_error=session_failed");
          return;
        }

        const { data: profileById } = await client
          .from("profiles")
          .select("*")
          .eq("id", user.id)
          .maybeSingle();

        let profile = profileById as Profile | null;
        if (!profile && user.email) {
          const { data: profileByEmail } = await client
            .from("profiles")
            .select("*")
            .ilike("email", user.email)
            .maybeSingle();
          profile = profileByEmail as Profile | null;
        }

        if (!profile || isIncompleteOAuthSkeletonProfile(profile)) {
          const meta = (user.user_metadata || {}) as Record<string, string | undefined>;
          setView({
            kind: "not_found",
            email: (profile?.email || user.email || "").toLowerCase(),
            name: profile?.full_name || meta.full_name || meta.name || "",
          });
          return;
        }

        const accountStatus =
          profile.account_status || (profile.is_approved ? "active" : "pending");

        if (accountStatus === "rejected") {
          setView({ kind: "rejected", profile });
          return;
        }
        if (accountStatus === "suspended") {
          await client.auth.signOut();
          setView({ kind: "suspended" });
          return;
        }
        if (accountStatus === "pending" || !profile.is_approved) {
          setView({ kind: "pending", profile });
          return;
        }

        if (hasRedirectedRef.current) return;
        hasRedirectedRef.current = true;

        const portalLabel =
          profile.role === "admin"
            ? "Admin Console"
            : profile.role === "teacher"
            ? "Faculty Portal"
            : "Student Portal";
        const targetPath =
          profile.role === "admin"
            ? "/admin/dashboard"
            : profile.role === "teacher"
            ? "/teacher/dashboard"
            : "/dashboard";

        setView({ kind: "loading", message: `Opening ${portalLabel}…` });
        loginWithSupabaseProfile(profile);
        notifySystem({
          title: `Signed in to ${portalLabel}`,
          message: `Welcome back, ${profile.full_name || user.email || "Member"}.`,
          tone: "success",
        });
        router.replace(targetPath);
        window.setTimeout(() => {
          if (
            typeof window !== "undefined" &&
            window.location.pathname.startsWith("/auth/callback")
          ) {
            window.location.replace(targetPath);
          }
        }, 2500);
      } catch {
        hasRedirectedRef.current = true;
        router.replace("/login?oauth_error=unexpected");
      } finally {
        isEvaluatingRef.current = false;
        if (isManualRefresh) setIsRefreshing(false);
      }
    },
    [loginWithSupabaseProfile, router]
  );

  useEffect(() => {
    if (hasRunInitialRef.current) return;
    hasRunInitialRef.current = true;
    void evaluateSession(false);
  }, [evaluateSession]);

  const handleSignOutToLogin = async () => {
    const client = getSupabaseClient();
    if (client) await client.auth.signOut();
    router.replace("/login");
  };

  const handleTryAnotherGoogle = async () => {
    const client = getSupabaseClient();
    if (client) await client.auth.signOut();
    await supabaseSyncBridge.signInWithGoogle();
  };

  if (view.kind === "loading") {
    return (
      <div className="min-h-dvh flex items-center justify-center bg-canvas text-fg px-4">
        <div className="w-full max-w-[400px] p-8 rounded-[20px] bg-surface border border-line text-center space-y-3">
          <CampusLottie name="rocket" className="w-24 h-24 mx-auto" />
          <h1 className="text-lg font-semibold text-fg tracking-tight">
            Signing you in
          </h1>
          <p className="text-xs sm:text-sm text-fg-muted">{view.message}</p>
        </div>
      </div>
    );
  }

  return (
    <div className="min-h-dvh flex items-center justify-center bg-canvas text-fg px-4 py-8">
      <div className="w-full max-w-[440px] p-6 sm:p-7 rounded-[20px] bg-surface border border-line space-y-5">
        {view.kind === "not_found" && (
          <>
            <div className="space-y-2 text-center">
              <div className="w-12 h-12 rounded-2xl bg-brand-soft text-brand flex items-center justify-center mx-auto">
                <UserPlus className="w-6 h-6" />
              </div>
              <h1 className="text-xl font-semibold text-fg tracking-tight">
                No account found
              </h1>
              <p className="text-xs sm:text-sm text-fg-muted leading-relaxed">
                We couldn&apos;t find a UniCampus account for{" "}
                <strong className="text-fg font-semibold">{view.email}</strong>.
                Create a new account or switch to another Google account.
              </p>
            </div>

            <div className="space-y-2.5 pt-1">
              <Button
                type="button"
                variant="primary"
                size="md"
                className="w-full h-11 rounded-xl"
                onClick={() => router.replace("/register?oauth=google")}
              >
                Continue to Registration
              </Button>
              <Button
                type="button"
                variant="secondary"
                size="md"
                className="w-full h-11 rounded-xl"
                onClick={handleTryAnotherGoogle}
              >
                Try another Google account
              </Button>
              <button
                type="button"
                onClick={handleSignOutToLogin}
                className="w-full min-h-[40px] text-xs font-medium text-fg-muted hover:text-fg transition-colors cursor-pointer"
              >
                Back to Sign In
              </button>
            </div>
          </>
        )}

        {view.kind === "pending" && (
          <>
            <div className="space-y-2 text-center">
              <div className="w-12 h-12 rounded-2xl bg-warning-light text-warning flex items-center justify-center mx-auto">
                <Clock className="w-6 h-6" />
              </div>
              <div className="flex justify-center">
                <Badge variant="warning">Pending Admin Approval</Badge>
              </div>
              <h1 className="text-xl font-semibold text-fg tracking-tight">
                Waiting for verification
              </h1>
              <p className="text-xs sm:text-sm text-fg-muted leading-relaxed">
                Your application is under review by your Department or Central
                Admin. You&apos;ll get full portal access once approved.
              </p>
            </div>

            <div className="p-3.5 rounded-xl bg-surface-2 border border-line space-y-1.5 text-xs">
              <div className="flex justify-between gap-2">
                <span className="text-fg-muted">Applicant</span>
                <strong className="text-fg truncate">{view.profile.full_name}</strong>
              </div>
              <div className="flex justify-between gap-2">
                <span className="text-fg-muted">Academic ID</span>
                <strong className="font-mono text-brand">
                  {view.profile.student_id || view.profile.teacher_code || "Pending"}
                </strong>
              </div>
              <div className="flex justify-between gap-2">
                <span className="text-fg-muted">Email</span>
                <span className="text-fg truncate">{view.profile.email}</span>
              </div>
            </div>

            <div className="space-y-2.5">
              <Button
                type="button"
                variant="primary"
                size="md"
                loading={isRefreshing}
                disabled={isRefreshing}
                leftIcon={<RefreshCw className="w-4 h-4" />}
                className="w-full h-11 rounded-xl"
                onClick={() => void evaluateSession(true)}
              >
                Refresh Status
              </Button>
              <Button
                type="button"
                variant="secondary"
                size="md"
                leftIcon={<LogOut className="w-4 h-4" />}
                className="w-full h-11 rounded-xl"
                onClick={handleSignOutToLogin}
              >
                Sign Out
              </Button>
            </div>
          </>
        )}

        {view.kind === "rejected" && (
          <>
            <div className="space-y-2 text-center">
              <div className="w-12 h-12 rounded-2xl bg-danger-light text-danger flex items-center justify-center mx-auto">
                <ShieldAlert className="w-6 h-6" />
              </div>
              <div className="flex justify-center">
                <Badge variant="danger">Application Declined</Badge>
              </div>
              <h1 className="text-xl font-semibold text-fg tracking-tight">
                Action required
              </h1>
              <p className="text-xs sm:text-sm text-fg-muted leading-relaxed">
                An administrator reviewed your application and requested
                corrections before approval.
              </p>
            </div>

            <div className="p-3.5 rounded-xl bg-danger-light/60 border border-danger/25 space-y-1 text-xs">
              <span className="text-[11px] font-semibold uppercase tracking-wider text-danger block">
                Admin Note
              </span>
              <p className="text-fg font-medium leading-relaxed">
                {view.profile.rejection_reason ||
                  "Please review your submitted details and documents."}
              </p>
            </div>

            <div className="space-y-2.5">
              <Button
                type="button"
                variant="primary"
                size="md"
                leftIcon={<CheckCircle2 className="w-4 h-4" />}
                className="w-full h-11 rounded-xl"
                onClick={() =>
                  router.replace("/register?mode=reapply&oauth=google")
                }
              >
                Fix &amp; Re-apply
              </Button>
              <Button
                type="button"
                variant="secondary"
                size="md"
                leftIcon={<LogOut className="w-4 h-4" />}
                className="w-full h-11 rounded-xl"
                onClick={handleSignOutToLogin}
              >
                Sign Out
              </Button>
            </div>
          </>
        )}

        {view.kind === "suspended" && (
          <>
            <div className="space-y-2 text-center">
              <div className="w-12 h-12 rounded-2xl bg-danger-light text-danger flex items-center justify-center mx-auto">
                <ShieldAlert className="w-6 h-6" />
              </div>
              <h1 className="text-xl font-semibold text-fg tracking-tight">
                Account suspended
              </h1>
              <p className="text-xs sm:text-sm text-fg-muted leading-relaxed">
                This account is currently suspended. Please contact the
                Registrar office for assistance.
              </p>
            </div>
            <Button
              type="button"
              variant="secondary"
              size="md"
              className="w-full h-11 rounded-xl"
              onClick={() => router.replace("/login")}
            >
              Back to Sign In
            </Button>
          </>
        )}
      </div>
    </div>
  );
}
