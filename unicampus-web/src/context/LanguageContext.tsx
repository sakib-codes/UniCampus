"use client";

import React, {
  createContext,
  useCallback,
  useContext,
  useEffect,
  useMemo,
  useSyncExternalStore,
} from "react";
import {
  EN_DICT,
  LOCALE_STORAGE_KEY,
  LOCALE_UPDATED_EVENT,
  getDictionary,
  normalizeAppLocale,
  type AppLocale,
  type TranslationDictionary,
} from "@/lib/i18n";

export interface LanguageContextValue {
  locale: AppLocale;
  setLocale: (next: AppLocale) => void;
  toggleLocale: () => void;
  t: TranslationDictionary;
}

let activeLocale: AppLocale = "en";
let hydratedFromStorage = false;
const localeListeners = new Set<() => void>();

function notifyLocaleSubscribers() {
  for (const listener of localeListeners) {
    listener();
  }
}

function readStoredLocale(): AppLocale {
  if (typeof window === "undefined") return "en";
  try {
    return normalizeAppLocale(window.localStorage.getItem(LOCALE_STORAGE_KEY));
  } catch {
    return "en";
  }
}

function applyLocaleToDocument(locale: AppLocale) {
  if (typeof document !== "undefined") {
    document.documentElement.lang = locale;
  }
}

export function setGlobalLocale(next: AppLocale): void {
  const normalized = normalizeAppLocale(next);
  activeLocale = normalized;
  hydratedFromStorage = true;
  if (typeof window !== "undefined") {
    try {
      window.localStorage.setItem(LOCALE_STORAGE_KEY, normalized);
    } catch {
      // ignore storage errors
    }
    applyLocaleToDocument(normalized);
    window.dispatchEvent(
      new CustomEvent(LOCALE_UPDATED_EVENT, { detail: normalized })
    );
  }
  notifyLocaleSubscribers();
}

export function hydrateLocaleFromStorage(): AppLocale {
  if (typeof window === "undefined") return "en";
  const stored = readStoredLocale();
  hydratedFromStorage = true;
  if (stored !== activeLocale) {
    activeLocale = stored;
    applyLocaleToDocument(stored);
    notifyLocaleSubscribers();
  } else {
    applyLocaleToDocument(stored);
  }
  return stored;
}

export function resetLocaleStoreForTests(): void {
  activeLocale = "en";
  hydratedFromStorage = false;
  notifyLocaleSubscribers();
}

function subscribeLocale(callback: () => void): () => void {
  localeListeners.add(callback);
  if (typeof window !== "undefined") {
    const onCustom = (evt: Event) => {
      const detail = (evt as CustomEvent<AppLocale>).detail;
      const next = detail ? normalizeAppLocale(detail) : readStoredLocale();
      if (next !== activeLocale) {
        activeLocale = next;
        applyLocaleToDocument(next);
        notifyLocaleSubscribers();
      }
    };
    const onStorage = (evt: StorageEvent) => {
      if (evt.key && evt.key !== LOCALE_STORAGE_KEY) return;
      const next = readStoredLocale();
      if (next !== activeLocale) {
        activeLocale = next;
        applyLocaleToDocument(next);
        notifyLocaleSubscribers();
      }
    };
    window.addEventListener(LOCALE_UPDATED_EVENT, onCustom);
    window.addEventListener("storage", onStorage);
    return () => {
      localeListeners.delete(callback);
      window.removeEventListener(LOCALE_UPDATED_EVENT, onCustom);
      window.removeEventListener("storage", onStorage);
    };
  }
  return () => {
    localeListeners.delete(callback);
  };
}

function getClientLocaleSnapshot(): AppLocale {
  return activeLocale;
}

function getServerLocaleSnapshot(): AppLocale {
  return "en";
}

const LanguageContext = createContext<LanguageContextValue | null>(null);

export function LanguageProvider({
  children,
  initialLocale,
}: {
  children: React.ReactNode;
  initialLocale?: AppLocale;
}) {
  useEffect(() => {
    if (initialLocale) {
      setGlobalLocale(initialLocale);
      return;
    }
    if (!hydratedFromStorage) {
      hydrateLocaleFromStorage();
    }
  }, [initialLocale]);

  const locale = useSyncExternalStore(
    subscribeLocale,
    getClientLocaleSnapshot,
    getServerLocaleSnapshot
  );

  const setLocale = useCallback((next: AppLocale) => {
    setGlobalLocale(next);
  }, []);

  const toggleLocale = useCallback(() => {
    setGlobalLocale(activeLocale === "bn" ? "en" : "bn");
  }, []);

  const value = useMemo<LanguageContextValue>(
    () => ({
      locale,
      setLocale,
      toggleLocale,
      t: getDictionary(locale),
    }),
    [locale, setLocale, toggleLocale]
  );

  return (
    <LanguageContext.Provider value={value}>
      {children}
    </LanguageContext.Provider>
  );
}

/**
 * Fallback-safe language hook:
 * - Works seamlessly inside `<LanguageProvider>` AND standalone without editing `providers.tsx`
 *   (all consumers share the reactive `localStorage` + `LOCALE_UPDATED_EVENT` store).
 * - Safely defaults to `"en"` on SSR and in standalone Vitest tests.
 */
export function useLanguage(): LanguageContextValue {
  const ctx = useContext(LanguageContext);
  const storeLocale = useSyncExternalStore(
    subscribeLocale,
    getClientLocaleSnapshot,
    getServerLocaleSnapshot
  );

  useEffect(() => {
    if (!ctx && !hydratedFromStorage) {
      hydrateLocaleFromStorage();
    }
  }, [ctx]);

  const setLocale = useCallback((next: AppLocale) => {
    setGlobalLocale(next);
  }, []);

  const toggleLocale = useCallback(() => {
    setGlobalLocale(activeLocale === "bn" ? "en" : "bn");
  }, []);

  const fallback = useMemo<LanguageContextValue>(
    () => ({
      locale: storeLocale,
      setLocale,
      toggleLocale,
      t: storeLocale === "bn" ? getDictionary("bn") : EN_DICT,
    }),
    [storeLocale, setLocale, toggleLocale]
  );

  return ctx ?? fallback;
}
