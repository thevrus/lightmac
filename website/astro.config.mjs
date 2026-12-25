// @ts-check
import { existsSync, readFileSync } from "node:fs";
import { defineConfig } from "astro/config";
import sitemap from "@astrojs/sitemap";
import tailwindcss from "@tailwindcss/vite";


/*
  Multilingual since the locale folders landed: every language is prefixed (/en/, /uk/, /zh-cn/, ...),
  so old unprefixed URLs redirect to English, and src/pages/index.astro sends each visitor to their
  own language first. Keep the locale list in sync with src/i18n/locales.ts. No i18n.fallback:
  every route exists in every locale, and fallback generation collided with the literal
  locale routes at build time (Astro would not render them), so a future English-only page
  404s in other locales until it is translated instead of silently serving English.
*/
/** @param {string} url An article's or folder page's own date, so search engines see when it last changed. */
function lastChanged(url) {
  const [, locale, kind, slug] = new URL(url).pathname.split("/");
  if (!slug || (kind !== "articles" && kind !== "folders")) return undefined;
  const file = new URL(`./src/content/${kind}/${locale === "en" ? "" : `${locale}/`}${slug}.md`, import.meta.url);
  if (!existsSync(file)) return undefined;
  const text = readFileSync(file, "utf8");
  return (/^updated: (\S+)/m.exec(text) ?? /^date: (\S+)/m.exec(text))?.[1];
}

/* Articles that were taken down: their old addresses land on that language's list. */
const GONE = [
  "lightmac-or-cleanmymac",
  "lightmac-or-daisydisk",
  "lightmac-or-mole",
  "lightmac-or-poo",
  "lightmac-or-mangodisk",
  "four-mac-cleaners-measured-on-one-machine",
  "what-mac-cleaners-would-delete-a-test",
];
// The same list as `i18n.locales` below.
const GONE_IN = ["en", "uk", "zh-cn", "zh-tw", "ja", "ko", "fr", "de", "it", "es", "pt", "nl"];
const goneArticles = Object.fromEntries(
  GONE.flatMap((slug) => [
    // The unprefixed address from before the language folders.
    [`/articles/${slug}`, "/en/articles/"],
    // These two were only ever written in English.
    ...(["lightmac-or-poo", "lightmac-or-mangodisk"].includes(slug) ? ["en"] : GONE_IN).map((lang) => [`/${lang}/articles/${slug}`, `/${lang}/articles/`]),
  ]),
);

export default defineConfig({
  site: "https://lightmac.app",
  output: "static",
  trailingSlash: "always",

  // Inline project CSS instead of sending it as render-blocking files (see PERF.md).
  build: {
    inlineStylesheets: "always",
  },

  i18n: {
    defaultLocale: "en",
    locales: [
      "en",
      "uk",
      { path: "zh-cn", codes: ["zh-CN", "zh-Hans", "zh-SG"] },
      { path: "zh-tw", codes: ["zh-TW", "zh-Hant", "zh-HK", "zh-MO"] },
      "ja",
      "ko",
      "fr",
      "de",
      "it",
      "es",
      "pt",
      "nl",
    ],
    routing: {
      prefixDefaultLocale: true,
    },
  },

  redirects: {
    "/about": "/en/about/",
    "/privacy": "/en/privacy/",
    "/terms": "/en/terms/",
    "/cookies": "/en/cookies/",
    "/safety": "/en/safety/",
    "/articles": "/en/articles/",
    "/articles/[slug]": "/en/articles/[slug]",
    "/folders": "/en/folders/",
    "/folders/[slug]": "/en/folders/[slug]",
    ...goneArticles,
  },

  markdown: {
    shikiConfig: {
      // The pages are white; the ground and plain text come from global.css.
      theme: "github-light",
    },
  },

  integrations: [
    sitemap({
      // The root page only redirects by language; /en/ is the homepage search should index.
      filter: (page) => page !== "https://lightmac.app/",
      serialize: (item) => ({ ...item, lastmod: lastChanged(item.url) }),
      i18n: {
        defaultLocale: "en",
        locales: {
          // The codes Document.astro prints as hreflang: src/i18n/locales.ts.
          en: "en",
          uk: "uk",
          "zh-cn": "zh-CN",
          "zh-tw": "zh-TW",
          ja: "ja",
          ko: "ko",
          fr: "fr",
          de: "de",
          it: "it",
          es: "es",
          pt: "pt",
          nl: "nl",
        },
      },
    }),
  ],

  vite: {
    plugins: [tailwindcss()],
  },

});