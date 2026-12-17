"use client";

import React, { useEffect } from "react";
import { usePathname, useRouter } from "next/navigation";
import { useAdminAuth } from "@/context/AdminAuthContext";
import { InlineSpinner } from "@/components/ui/Skeleton";
import { resolveCrossRoleRedirect } from "@/lib/routeAccess";

export function StudentRoleGate({ children }: { children: React.ReactNode }) {
  const router = useRouter();
  const pathname = usePathname();
  const { currentUser, isLoaded, isDemoMode } = useAdminAuth();

  const redirectTarget =
    isLoaded && currentUser
      ? resolveCrossRoleRedirect(pathname, currentUser.role)
      : null;

  useEffect(() => {
    if (!isLoaded) return;
    if (!isDemoMode && !currentUser) {
      const next = pathname ? `?next=${encodeURIComponent(pathname)}` : "";
      router.replace(`/login${next}`);
      return;
    }
    if (redirectTarget) {
      router.replace(redirectTarget);
    }
  }, [isLoaded, isDemoMode, currentUser, pathname, redirectTarget, router]);

  if (!isLoaded || (!isDemoMode && !currentUser) || Boolean(redirectTarget)) {
    return (
      <div className="fixed inset-0 z-50 flex flex-col items-center justify-center gap-3 bg-canvas p-6">
        <InlineSpinner size="lg" label="Verifying session" />
      </div>
    );
  }

  return <>{children}</>;
}
