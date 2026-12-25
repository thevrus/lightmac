/*
  Every language the site ships, in switcher order (the reference menu's order, Ukrainian after English).
  `path` is the URL prefix and the folder name under src/pages/; `code` is the BCP 47 tag Astro reports
  as Astro.currentLocale and that Intl formatters take. Keep in sync with `i18n.locales` in astro.config.mjs.
  This file has no imports on purpose: the root redirector's inline script mirrors detectLocalePath below.
*/

export interface LocaleInfo {
  /** URL prefix and folder name, e.g. "uk", "zh-cn". */
  path: string;
  /** BCP 47 tag, e.g. "uk", "zh-CN". */
  code: string;
  /** The language's own name for itself, as shown in the switcher. */
  label: string;
  /** og:locale value, e.g. "uk_UA". */
  ogLocale: string;
}

export const LOCALES: LocaleInfo[] = [
  { path: "en", code: "en", label: "English", ogLocale: "en_US" },
  { path: "uk", code: "uk", label: "Українська", ogLocale: "uk_UA" },
  { path: "zh-cn", code: "zh-CN", label: "简体中文", ogLocale: "zh_CN" },
  { path: "zh-tw", code: "zh-TW", label: "繁體中文", ogLocale: "zh_TW" },
  { path: "ja", code: "ja", label: "日本語", ogLocale: "ja_JP" },
  { path: "ko", code: "ko", label: "한국어", ogLocale: "ko_KR" },
  { path: "fr", code: "fr", label: "Français", ogLocale: "fr_FR" },
  { path: "de", code: "de", label: "Deutsch", ogLocale: "de_DE" },
  { path: "it", code: "it", label: "Italiano", ogLocale: "it_IT" },
  { path: "es", code: "es", label: "Español", ogLocale: "es_ES" },
  { path: "pt", code: "pt", label: "Português", ogLocale: "pt_PT" },
  { path: "nl", code: "nl", label: "Nederlands", ogLocale: "nl_NL" },
];

export const DEFAULT_LOCALE: LocaleInfo = LOCALES[0];

/** localStorage key holding the visitor's own pick, written by the switcher and read by the root redirector. */
export const LANG_STORAGE_KEY = "lightmac-lang";

export function localeByPath(path: string): LocaleInfo {
  return LOCALES.find((l) => l.path === path) ?? DEFAULT_LOCALE;
}

export function localeByCode(code: string | undefined): LocaleInfo {
  return LOCALES.find((l) => l.code === code) ?? DEFAULT_LOCALE;
}

/**
 * Pick a locale path from browser language tags (navigator.languages order):
 * exact path, then primary subtag ("de-DE" -> "de"). Chinese splits on script or region:
 * Hant script or TW/HK/MO -> traditional, everything else (Hans, CN, SG, bare zh) -> simplified.
 * Falls back to the default locale. Pure, so the root redirector and tests share the logic.
 */
export function detectLocalePath(languages: readonly string[] | undefined | null): string {
  if (!languages) return DEFAULT_LOCALE.path;
  for (const raw of languages) {
    const tag = raw.toLowerCase().replace(/_/g, "-");
    if (!tag) continue;
    if (tag === "zh" || tag.startsWith("zh-")) {
      const parts = tag.split("-");
      const traditional =
        parts.includes("hant") || parts.some((p) => ["tw", "hk", "mo"].includes(p));
      return traditional ? "zh-tw" : "zh-cn";
    }
    if (LOCALES.some((l) => l.path === tag)) return tag;
    const primary = tag.split("-")[0];
    if (LOCALES.some((l) => l.path === primary)) return primary;
  }
  return DEFAULT_LOCALE.path;
}
