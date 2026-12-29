/** Checks the built pages: `astro build` succeeds with a dead link or a cut-off title, and both ship silently. */
import { readdir, readFile } from "node:fs/promises";
import { join } from "node:path";
import { fileURLToPath } from "node:url";

const DIST = fileURLToPath(new URL("../dist/", import.meta.url));
const files = (await readdir(DIST, { recursive: true })).map((f) => f.replaceAll("\\", "/"));
const built = new Set(files);
const errors = [];
const decode = (s) => s.replace(/&#(\d+);/g, (_, n) => String.fromCodePoint(n)).replace(/&quot;/g, '"').replace(/&lt;/g, "<").replace(/&gt;/g, ">").replace(/&amp;/g, "&");
const pageFile = (path) => (path.endsWith("/") ? `${path}index.html` : path).replace(/^\//, "");

const locs = new Set();
for (const f of files.filter((f) => /^sitemap-\d+\.xml$/.test(f)))
  for (const [, loc] of (await readFile(join(DIST, f), "utf8")).matchAll(/<loc>([^<]+)<\/loc>/g)) locs.add(decodeURI(new URL(loc).pathname));

let pages = 0;
for (const file of files.filter((f) => f.endsWith("index.html"))) {
  const html = await readFile(join(DIST, file), "utf8");
  if (/http-equiv="refresh"/i.test(html) || file === "index.html") continue; // redirects
  pages++;
  const page = `/${file.replace(/index\.html$/, "")}`;
  for (const [, href] of html.matchAll(/(?:href|src)="(\/[^"#?]*)/g))
    if (!href.startsWith("//") && !built.has(pageFile(decodeURI(href)))) errors.push(`${page}: broken link ${href}`);

  for (const [, attributes, inner] of html.matchAll(/<a\s([^>]*)>([\s\S]*?)<\/a>/g))
    if (!/aria-label="[^"]/.test(attributes) && !/alt="[^"]/.test(inner) && !inner.replace(/<[^>]*>/g, "").trim())
      errors.push(`${page}: link without text (${attributes})`);

  const title = decode(html.match(/<title>([^<]*)/)?.[1] ?? "");
  const description = decode(html.match(/<meta name="description" content="([^"]*)/)?.[1] ?? "");
  if (!title || !description) errors.push(`${page}: no title or description`);
  // Results cut longer ones. Translations are not held to it yet: many run over.
  if (/^\/en\/(articles|folders)\//.test(page)) {
    if (title.length > 65) errors.push(`${page}: title is ${title.length} characters (65 at most)`);
    if (description.length > 160) errors.push(`${page}: description is ${description.length} characters (160 at most)`);
  }
  if (!html.includes('rel="canonical"')) errors.push(`${page}: no canonical link`);
  const h1 = html.match(/<h1[\s>]/g)?.length ?? 0;
  if (h1 !== 1) errors.push(`${page}: ${h1} h1 headings`);
  for (const [, json] of html.matchAll(/<script type="application\/ld\+json">([\s\S]*?)<\/script>/g))
    try { JSON.parse(json); } catch (e) { errors.push(`${page}: invalid schema (${e.message})`); }
  if (!locs.delete(page)) errors.push(`${page}: not in the sitemap`);
}
for (const path of locs) errors.push(`sitemap: ${path} was not built`);

// No English glue left in safety translations: word-by-word substitution ships English words
// inside other languages ("Завантажено знову only якщо …", "Codex Plant Rapports not sent",
// "Cache di Foundry out and" with its trailing "and"). Dutch is the one exception for two
// tokens: "of" and "is" are Dutch words, so nl is held to unambiguous English bigrams instead;
// every other token below is not a word in any of the eleven languages. Values that are real
// product names and cannot be translated go in GLUE_ALLOW (exact string), with a reason.
const GLUE_ALLOW = new Set([]);
const GLUE = [" and ", " of ", " is ", " you ", " when ", " not ", " that ", " the ", " with ", " are ", " or ", " them ", "if needed", "(kept)", ",-", "-("];
const GLUE_NL = [" and ", " of the ", " is the ", " is a ", " of that ", " is slower", " and the ", " you ", " when ", " not ", " that ", " the ", " with ", " are ", " or ", " them ", "if needed", "(kept)", ",-", "-("];
const safetyDir = fileURLToPath(new URL("../src/i18n/safety/", import.meta.url));
for (const f of (await readdir(safetyDir)).filter((f) => f.endsWith(".json") && f !== "en.json")) {
  const loc = f.slice(0, -5);
  for (const [key, value] of Object.entries(JSON.parse(await readFile(join(safetyDir, f), "utf8")))) {
    if (typeof value !== "string" || GLUE_ALLOW.has(value)) continue;
    const bad = (loc === "nl" ? GLUE_NL : GLUE).filter((g) => value.includes(g));
    if (/\band\.?\s*$/.test(value.trim())) bad.push("trailing and");
    if (bad.length) errors.push(`safety/${loc}.json: English glue [${bad.join(", ")}] in "${key}"`);
  }
}

if (errors.length) {
  console.error(`check-build: ${errors.length} problem(s)\n  ${errors.join("\n  ")}`);
  process.exit(1);
}
console.log(`check-build: ${pages} pages, no problems`);
