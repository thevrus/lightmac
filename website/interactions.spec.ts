import { test, expect } from "@playwright/test";

// The interactions that must keep working while performance changes land:
// header language menu, home FAQ, Safety "show places", download links.

test.use({ baseURL: process.env.URL ?? "http://127.0.0.1:4321" });

test("language menu opens, Escape closes, pick is remembered", async ({ page }) => {
  await page.goto("/en/");
  await page.locator("details.lang-menu summary").click();
  await expect(page.locator("details.lang-menu")).toHaveAttribute("open", "");
  await page.keyboard.press("Escape");
  await expect(page.locator("details.lang-menu")).not.toHaveAttribute("open", "");
  await expect(page.locator("details.lang-menu summary")).toBeFocused();

  await page.locator("details.lang-menu summary").click();
  await page.locator('[data-lang-link="uk"]').click();
  await expect(page).toHaveURL(/\/uk\/$/);
  const picked = await page.evaluate(() => localStorage.getItem("lightmac-lang"));
  expect(picked).toBe("uk");
});

test("language menu closes on outside click", async ({ page }) => {
  await page.goto("/en/about/");
  await page.locator("details.lang-menu summary").click();
  await expect(page.locator("details.lang-menu")).toHaveAttribute("open", "");
  await page.mouse.click(10, 400);
  await expect(page.locator("details.lang-menu")).not.toHaveAttribute("open", "");
});

test("home FAQ details open", async ({ page }) => {
  await page.goto("/en/");
  const first = page.locator("details.qa").first();
  await first.locator("summary").click();
  await expect(first).toHaveAttribute("open", "");
});

test("safety show-places details open", async ({ page }) => {
  await page.goto("/en/safety/");
  const first = page.locator("details").first();
  await first.locator("summary").click();
  await expect(first).toHaveAttribute("open", "");
});

test("every download button has a real link, or says it is coming soon", async ({ page }) => {
  await page.goto("/en/");
  const buttons = await page
    .locator(".capsule")
    .evaluateAll((els) => els.map((e) => ({ href: e.getAttribute("href"), text: e.textContent?.trim() })));
  expect(buttons.length).toBeGreaterThan(0);
  for (const { href, text } of buttons) {
    if (href === null) expect(text).toBe("Coming soon");
    else expect(href).toMatch(/^https?:\/\//);
  }
});

test("arriving by the root redirect: a saved pick wins, and the mark is cleared", async ({ page }) => {
  await page.goto("/en/?ref=x#auto");
  await expect(page).toHaveURL(/\/en\/\?ref=x$/);
  await page.evaluate(() => localStorage.setItem("lightmac-lang", "uk"));
  await page.goto("/de/?ref=x#auto");
  await expect(page).toHaveURL(/\/uk\/\?ref=x$/);
  // A link to a language is not a redirect: it stays.
  await page.goto("/fr/");
  await expect(page).toHaveURL(/\/fr\/$/);
});

for (const reducedMotion of ["no-preference", "reduce"] as const)
  test(`hero demo: Clean, then Undo, by mouse and by keyboard (${reducedMotion})`, async ({ page }) => {
    await page.emulateMedia({ reducedMotion });
    await page.goto("/en/");
    const demo = page.locator(".app-screen");
    const clean = demo.getByRole("button", { name: "Clean", exact: true });
    const undo = demo.getByRole("button", { name: "Undo" });
    await demo.scrollIntoViewIfNeeded();
    if (reducedMotion === "no-preference") {
      await expect(demo).toHaveAttribute("data-step", "scanning");
      await demo.locator(".app-ball").click();
    }
    await expect(demo).toHaveAttribute("data-step", "found");
    await clean.click();
    await expect(demo.locator(".app-head")).toContainText("moved to the Trash");
    await undo.click();
    await expect(demo.locator(".app-head")).toHaveText(/57\.2 GB\s+can go safely/);
    await clean.focus();
    await page.keyboard.press("Enter");
    await expect(undo).toBeFocused();
    await page.keyboard.press("Enter");
    await expect(clean).toBeFocused();
    // The visitor took over: the film never comes back to press anything itself.
    await page.waitForTimeout(4000);
    await expect(demo).toHaveAttribute("data-step", "found");
  });

test("hero demo: left alone it plays once and waits with Clean ready", async ({ page }) => {
  await page.goto("/en/");
  const demo = page.locator(".app-screen");
  await demo.scrollIntoViewIfNeeded();
  await expect(demo).toHaveAttribute("data-step", "cleaned", { timeout: 15000 });
  await expect(demo).toHaveAttribute("data-step", "found", { timeout: 8000 });
  await expect(demo.getByRole("button", { name: "Clean", exact: true })).toBeVisible();
});

test("hero demo: Scan again scans, and every sidebar link has its section", async ({ page }) => {
  await page.goto("/en/");
  const demo = page.locator(".app-screen");
  await demo.scrollIntoViewIfNeeded();
  await demo.locator(".app-ball").click();
  await demo.getByRole("button", { name: "Scan again" }).click();
  await expect(demo).toHaveAttribute("data-step", "scanning");
  await expect(demo).toHaveAttribute("data-step", "found", { timeout: 6000 });
  for (const [name, id] of [["Uninstall", "apps"], ["System Data", "space"], ["Status", "status"]]) {
    await demo.getByRole("link", { name }).click();
    await expect(page.locator(`#${id}`)).toBeInViewport();
  }
});

test("hero demo: no buttons without a script, and the spinner speaks the page's language", async ({ browser, baseURL }) => {
  const page = await browser.newPage({ javaScriptEnabled: false, baseURL });
  await page.goto("/de/");
  await expect(page.locator(".app-screen").getByRole("button")).toHaveCount(0);
  await expect(page.locator(".app-spinner")).toHaveText("Wird durchsucht");
  await page.close();
});

test("hero demo: a finger gets 44 px on a phone", async ({ page }) => {
  await page.setViewportSize({ width: 390, height: 844 });
  await page.emulateMedia({ reducedMotion: "reduce" });
  await page.goto("/en/");
  // Walks up and down from each control's middle while the point still lands on it.
  const heights = () =>
    page.locator(".app-screen :is(a, button)").evaluateAll((els) =>
      els.filter((e) => e.getClientRects().length).map((e) => {
        e.scrollIntoView({ block: "center" });
        const r = e.getBoundingClientRect();
        const x = r.x + r.width / 2;
        const step = 0.25;
        let a = r.y + r.height / 2, b = a;
        while (e.contains(document.elementFromPoint(x, a - step))) a -= step;
        while (e.contains(document.elementFromPoint(x, b + step))) b += step;
        return { name: e.textContent, px: b - a };
      }),
    );
  const found = await heights();
  // See what's included, Scan again, Clean: the sidebar is put away on a phone.
  expect(found.length).toBe(3);
  await page.locator(".app-primary").click();
  const cleaned = await heights();
  expect(cleaned.length).toBe(1);
  // Half a pixel for the walk's own rounding.
  for (const t of [...found, ...cleaned]) expect(t.px, t.name ?? "").toBeGreaterThanOrEqual(43.5);
});

test("hero demo: a press during the film ends the film", async ({ page }) => {
  await page.goto("/en/");
  const demo = page.locator(".app-screen");
  await demo.scrollIntoViewIfNeeded();
  // The film's own pointer is on its way to Clean; the visitor is faster.
  await expect(demo).toHaveAttribute("data-pointer", "aim", { timeout: 10000 });
  await demo.locator(".app-primary").dispatchEvent("click");
  await expect(demo).toHaveAttribute("data-step", "cleaned");
  await page.waitForTimeout(5000);
  await expect(demo).toHaveAttribute("data-step", "cleaned");
});

test("hero demo: the film presses nothing while the visitor is on the button", async ({ page }) => {
  await page.goto("/en/");
  const demo = page.locator(".app-screen");
  await demo.scrollIntoViewIfNeeded();
  await expect(demo).toHaveAttribute("data-step", "found", { timeout: 10000 });
  await demo.locator(".app-primary").hover();
  await page.waitForTimeout(6000);
  await expect(demo).toHaveAttribute("data-step", "found");
  await expect(demo).not.toHaveAttribute("data-pointer");
});

test("hero demo: the keyboard keeps its place when the film cleans", async ({ page }) => {
  await page.goto("/en/");
  const demo = page.locator(".app-screen");
  await demo.scrollIntoViewIfNeeded();
  await expect(demo).toHaveAttribute("data-step", "cleaning", { timeout: 12000 });
  await demo.locator(".app-primary").focus();
  await expect(demo.getByRole("button", { name: "Undo" })).toBeFocused({ timeout: 6000 });
});
