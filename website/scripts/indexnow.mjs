/**
 * Tells IndexNow (Bing, and engines that share its list) which pages exist. Run by hand after a deploy that changed pages.
 * The key is public by design: a file in public/ named after itself proves the site is ours, so it must be live first.
 */
import { readdir, readFile } from "node:fs/promises";

const root = new URL("..", import.meta.url);
const keyFile = (await readdir(new URL("public/", root))).find((f) => /^[0-9a-f]{32}\.txt$/.test(f));
const key = keyFile.slice(0, -4);
const xml = await readFile(new URL("dist/sitemap-0.xml", root), "utf8");
const urlList = [...xml.matchAll(/<loc>([^<]+)<\/loc>/g)].map(([, loc]) => loc);
const { host, origin } = new URL(urlList[0]);
const res = await fetch("https://api.indexnow.org/IndexNow", {
  method: "POST",
  headers: { "Content-Type": "application/json; charset=utf-8" },
  body: JSON.stringify({ host, key, keyLocation: `${origin}/${keyFile}`, urlList }),
});
console.log(`indexnow: ${urlList.length} pages of ${host}, ${res.status} ${await res.text()}`);
if (!res.ok) process.exit(1);
