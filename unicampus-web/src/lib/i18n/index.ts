import {
  BN_DICT,
  DICTIONARIES,
  EN_DICT,
  type AppLocale,
  type TranslationDictionary,
} from "./dictionaries";

export {
  BN_DICT,
  DICTIONARIES,
  EN_DICT,
  type AppLocale,
  type TranslationDictionary,
};

export const LOCALE_STORAGE_KEY = "unicampus:locale";
export const LOCALE_UPDATED_EVENT = "unicampus:locale-updated";

export function normalizeAppLocale(raw: unknown): AppLocale {
  return raw === "bn" ? "bn" : "en";
}

export function getDictionary(locale: AppLocale): TranslationDictionary {
  return DICTIONARIES[locale] ?? EN_DICT;
}

export function translatePortalTitle(title: string, locale: AppLocale): string {
  if (locale !== "bn") return title;
  return BN_DICT.nav.titles[title] ?? title;
}

export function translateSection(section: string, locale: AppLocale): string {
  if (locale !== "bn") return section;
  return BN_DICT.nav.sections[section] ?? section;
}
