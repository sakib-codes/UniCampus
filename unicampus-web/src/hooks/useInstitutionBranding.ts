"use client";

import { useEffect, useState } from "react";
import {
  ADMIN_SETTINGS_UPDATED_EVENT,
  DEFAULT_ADMIN_SETTINGS,
  readAdminSettings,
} from "@/lib/adminSettings";
import {
  getInstitutionBranding,
  type InstitutionBranding,
} from "@/lib/programTerminology";

/**
 * Reactive institutional white-label branding hook.
 * Subscribes once to ADMIN_SETTINGS_UPDATED_EVENT & storage events so pages
 * never duplicate branding state/effect boilerplate.
 */
export function useInstitutionBranding(): InstitutionBranding {
  const [branding, setBranding] = useState<InstitutionBranding>(() =>
    getInstitutionBranding(DEFAULT_ADMIN_SETTINGS)
  );

  useEffect(() => {
    const sync = () => {
      setBranding(getInstitutionBranding(readAdminSettings()));
    };
    queueMicrotask(sync);
    window.addEventListener(ADMIN_SETTINGS_UPDATED_EVENT, sync);
    window.addEventListener("storage", sync);
    return () => {
      window.removeEventListener(ADMIN_SETTINGS_UPDATED_EVENT, sync);
      window.removeEventListener("storage", sync);
    };
  }, []);

  return branding;
}
