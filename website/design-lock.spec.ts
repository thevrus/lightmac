import { test, expect } from "@playwright/test";

// Design lock: every key page, phone and desktop width. A failing shot means a
// change altered how the site looks. Baselines are recorded with --update-snapshots
// and never loosened, updated or deleted after that without the owner's word
// (re-recorded 2026-12-27 for the tiled home page and Inter, owner).
//
// The mascot (Mascot.astro) and the hero app demo (AppScreen.astro) animate in JS
// (blinking/gaze, a Scan -> Clean -> Undo loop swapping the hero plate). Both stand
// still under prefers-reduced-motion by design, so the lock emulates that instead
// of masking pixels: the still pose is the shipped no-script/reduce-motion state.

test.use({ baseURL: process.env.URL ?? "http://127.0.0.1:4321" });

const PAGES = [
  "/en/",
  "/en/about/",
  "/en/articles/",
  "/en/articles/what-a-mac-cleaner-must-never-delete/",
  "/en/folders/",
  "/en/folders/xcode-deriveddata/",
  "/en/safety/",
];
const VIEWPORTS = [
  { width: 390, height: 844 },
  { width: 1440, height: 900 },
];

for (const path of PAGES)
  for (const vp of VIEWPORTS) {
    test(`${path} @ ${vp.width}`, async ({ page }) => {
      await page.setViewportSize(vp);
      await page.emulateMedia({ reducedMotion: "reduce" });
      await page.goto(path, { waitUntil: "networkidle" });
      // Scroll to trigger lazy content, then wait for fonts and images.
      await page.evaluate(async () => {
        for (let y = 0; y < document.body.scrollHeight; y += 400) {
          window.scrollTo(0, y);
          await new Promise((r) => setTimeout(r, 100));
        }
        // Wait for fonts and images while still at the bottom: Chrome skips some
        // lazy loads scrolled past quickly (home @ 390: one apps row never loads,
        // at the bottom or back at the top), so pull each straggler into view.
        await document.fonts.ready;
        // A lazy image that is not displayed at this width never loads: wait only for those that are.
        const shown = () => [...document.images].filter((i) => i.getClientRects().length > 0);
        for (let round = 0; round < 10; round++) {
          const pending = shown().filter((i) => !i.complete);
          if (!pending.length) break;
          pending.forEach((i) => i.scrollIntoView());
          await new Promise((r) => setTimeout(r, 150));
        }
        await Promise.all(
          shown().map((i) =>
            i.complete ? Promise.resolve() : new Promise((r) => { i.onload = i.onerror = r; }),
          ),
        );
        window.scrollTo(0, 0);
        await new Promise((r) => setTimeout(r, 100));
      });
      await expect(page).toHaveScreenshot({ fullPage: true, animations: "disabled", maxDiffPixelRatio: 0.001 });
    });
  }
