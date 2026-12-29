# Performance log — Lighthouse 100 without changing how it looks

Target filled in from this repo: Astro static site in `website/`, deployed at
https://lightmac.app (`site` in `astro.config.mjs`). Local measurement is a production
build served by `astro preview` on 127.0.0.1:4321; the homepage under test is `/en/`
(the root `/` is only the locale redirector). Key pages in the design lock: `/en/`,
`/en/about/`, `/en/articles/`, one article, `/en/folders/`, one folder page, `/en/safety/`
at 390x844 and 1440x900. Interactions that must keep working (`interactions.spec.ts`):
header language menu (open, Escape/outside-click close, pick remembered in
`localStorage`), home FAQ `<details>`, Safety "show places" `<details>`, download links.

How to run: `./lh.sh http://127.0.0.1:4321/en/` (median of 3, mobile + desktop, then the
mobile audit list). Design lock: `URL=http://127.0.0.1:4321 npx playwright test`.
`@playwright/test` 1.66.1 is in `devDependencies`; its lockfile entry is still pending
because `package-lock.json` has unrelated uncommitted changes — run `npm install` once
those land. Locally it is installed with `--no-save` to match.

## Baseline (2026-12-19, before any fix)

Local production build (`astro preview`), `/en/`:

| Run | Mobile score | LCP | FCP | TBT | CLS | Desktop score | LCP | FCP | TBT | CLS |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 1 | 100 | 0.9 s | 0.9 s | 0 ms | 0 | 100 | 0.3 s | 0.2 s | 0 ms | 0 |
| 2 | 100 | 1.7 s | 0.9 s | 0 ms | 0.004 | 100 | 0.3 s | 0.2 s | 0 ms | 0.001 |
| 3 | 100 | 1.7 s | 0.9 s | 0 ms | 0.004 | 100 | 0.3 s | 0.2 s | 0 ms | 0.001 |

Medians: mobile 100, desktop 100. Full report (all categories, local): performance,
accessibility, best-practices, seo and agentic-browsing all 100 on mobile and desktop.
Single mobile runs of the other key pages (local): all 100 (LCP 0.8–1.1 s, TBT 0).

Deployed https://lightmac.app/en/ (same `./lh.sh`, direct Lighthouse): mobile 100 x3
(LCP 1.6 s, FCP 1.0 s, TBT 0, CLS 0.004), desktop 100 x3 (LCP 0.4 s, FCP 0.3 s, TBT 0).
The PageSpeed Insights API route is unavailable here: unauthenticated requests return
429 `RESOURCE_EXHAUSTED` (shared quota), so the deployed check above stands in for it
until an API key exists.

Audits below 1.0 at baseline, biggest estimated savings first: `render-blocking-insight`
(two stylesheets, ~300 ms FCP/LCP locally, ~100 ms deployed), `image-delivery-insight`
(hero `studio.webp` 29 KB file for a ~1154 px display, ~22 KB wasted; some app icons),
`network-dependency-tree-insight` (child of the CSS chain; no preconnect candidates).
Deployed-only extras at 0 estimated savings: `cache-insight` (assets already
`max-age=14400`; the flagged script is Cloudflare's own beacon) and
`legacy-javascript-insight` (same beacon). Zero-savings audits are left alone.

Design lock: 14 snapshots recorded, then re-run green without `--update-snapshots`.
Nothing is masked: the mascot and hero app demo animate in JS but both stand still
under `prefers-reduced-motion`, which the lock emulates — the still pose is the
shipped no-script/reduce-motion state. One harness fix was needed to record the
baseline at all: Chrome skips some lazy app-icon loads scrolled past quickly on
home @ 390 (their load events never fire), so the spec pulls each pending image
into view before shooting. Interactions spec: 5/5 green at baseline.

## Stack research (Astro 7.5.2 from `package-lock.json`, Tailwind 4.3.5)

- CSS: `build.inlineStylesheets` exists exactly for the render-blocking audit —
  `'always'` inlines project styles into `<style>` tags, `'auto'` (default) only
  inlines stylesheets under Vite's 4 KB `assetsInlineLimit`. Ours are 30 KB + 9 KB
  raw, so they ship as blocking files on every page.
  <https://docs.astro.build/en/reference/configuration-reference/#buildinlinestylesheets>
  Trade-off to watch: inlined CSS repeats in every HTML response instead of being
  cacheable across pages; deployed HTML is `max-age=0, must-revalidate` anyway.
- Images: Astro's `<Image>`/`<Picture>` generate responsive `srcset` only for assets
  under `src/`; files in `public/` are copied verbatim
  (<https://docs.astro.build/en/guides/images/>). The hero plate lives in
  `public/hero/` and `AppScreen.astro`'s script depends on those exact URLs and swaps
  the `<source>` `srcset` when the demo plays — moving to `<Picture>` would have to
  preserve that behaviour, so generated `srcset` variants in `public/hero/` are the
  lower-risk route if this audit is tackled.
- Fonts (superseded 2026-12-22 by Allo, 2026-12-27 by Inter, see the loop log): system stacks only (`--font-sans`/`--font-serif`/`--font-mono` in
  `src/styles/global.css`), no `@font-face` anywhere — nothing to self-host or preload.
- Scripts: processed Astro scripts (Mascot, AppScreen, LanguageMenu) with TBT 0 ms in
  every baseline run; no bundling or deferral work is evidenced. The root redirector's
  inline script is untouched by design (it must run before first paint).

## Loop log

One fix at a time; each entry is a commit (`perf: <fix> (mobile X->Y)`) when kept,
or a revert when it fails the design lock, an interaction, or the keep test
(median or the targeted metric clearly improves, nothing regresses).

- `perf: inline stylesheets (mobile 100->100)` — `build.inlineStylesheets: "always"`.
  Render-blocking and network-dependency-tree audits gone; mobile LCP 1.7 s -> 0.8 s
  on the slow baseline runs (all three runs 0.8 s), FCP 0.9 -> 0.8 s, CLS 0.004 -> 0,
  desktop unchanged (0.3 s LCP). Design lock + interactions green, medians stay 100.
- `perf: responsive hero image (mobile 100->100)` — `studio.webp` srcset with
  828/1200/1600w WebP variants (q90, generated by `scripts/hero-render/render.sh`),
  `sizes` mirroring `.hero-shot`. Hero item gone from `image-delivery-insight`
  (29 KB -> 13 KB at desktop width, 8 KB on phones); LCP/FCP unchanged at 0.8 s.
  Design lock + interactions green.
- App-icon WebP (`<picture>` + lossless 112w, 529 KB -> 307 KB total) tried and
  reverted: the icons themselves are pixel-identical, but the home @ 390 lock shot
  fails because the mobile apps strip lands at its designed initial position
  (`scrollLeft=0`) instead of the scrolled-by-one-card position the baseline shot
  captured. Root cause is the spec, not the design: its `scrollIntoView` image
  wait perturbs the strip's horizontal scroll, and which icons are still pending
  depends on load timing (PNGs landed identically four runs running; WebP didn't).
  Unblocking needs a decision: reset the strip in the spec and re-record the one
  home @ 390 baseline shot — the prompt forbids updating the baseline on my own.
  Until then the icons stay PNG; they are lazy and below the fold (0 ms savings).
- `perf: resize dock icons (mobile 100->100)` — `public/hero/dock-*.webp` 128px ->
  64px (PIL LANCZOS, WebP q90; displayed at 16–32 CSS px, so 64px is still 2x at
  the largest hero width). Dock items gone from `image-delivery-insight`
  (~8 KB saved on the homepage); design lock + interactions green.

## Summary

Scores before -> after (local production build, `/en/`, median of 3): mobile
100 -> 100 (LCP 0.9/1.7/1.7 s -> 0.8/0.8/0.8 s, FCP 0.9 -> 0.8 s, TBT 0, CLS
0.004 -> 0), desktop 100 -> 100 (LCP 0.3 s throughout). The medians were already
100 at baseline, locally and measured directly against the deployed site
(mobile LCP 1.6 s deployed vs 0.8 s local — origin latency the score absorbed);
what the loop bought is margin: the render-blocking and network-tree audits are
gone on every page (Safety now fails no audit at all), and the hero and dock
items left `image-delivery-insight`. All other categories (accessibility,
best-practices, seo, agentic-browsing) stay 100/100, design lock (14 shots) and
interactions (5 tests) green after every kept fix. Nothing was masked in the
lock; the mascot/demo still pose comes from `prefers-reduced-motion`, a shipped
state.

Kept fixes: inline stylesheets (mobile LCP 1.7 s -> 0.8 s on the slow runs),
responsive hero image (29 KB -> 13 KB desktop / 8 KB phone), dock icons
128px -> 64px (~8 KB). Reverted: app-icon WebP (see Loop log).

Deployed gap: the fixes are committed on local `main` but not pushed or
deployed, so lightmac.app still serves the baseline build (itself 100/100 by
direct Lighthouse). The PageSpeed Insights API could not be consulted — it
returns 429 quota-exceeded without an API key — so there is no official PSI
pair to report yet.

Open blockers, in cost order:

1. App-icon WebP needs your call: reset the apps strip in `design-lock.spec.ts`
   and re-record the single home @ 390 baseline shot (the one the spec itself
   perturbed). Gain: ~220 KB off the homepage's lazy icons and a clean
   `image-delivery-insight`. Until then icons stay PNG (0 ms metric cost).
2. A PageSpeed API key would replace the direct-Lighthouse deployed check with
   the official `strategy=mobile|desktop` scores.
3. `npm install` once the unrelated uncommitted `package-lock.json` changes
   land, so `@playwright/test` gets its lockfile entry.
- `Allo` (owner, 2026-12-22): the first web font. The 385 KB variable file is cut to 117 KB Latin (every page,
  preloaded) and 75 KB Cyrillic (Ukrainian only) by `scripts/make-fonts.sh`; `font-display: swap` over Arial at
  Allo's metrics keeps CLS at 0. Lighthouse after: mobile 100 x3 (LCP 1.6 s, FCP 0.8 s, CLS 0), desktop 100 x3 (LCP 0.4 s).
- `Inter` (owner, 2026-12-27) in place of Allo: 43 KB Latin and 19 KB Cyrillic, with Arial at Inter's metrics as the fallback. Lighthouse not rerun yet.
