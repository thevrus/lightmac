import fs from "node:fs";
import path from "node:path";

/*
  Files the site reads from the repo at build time. A module runs once per build, so every locale's
  home page shares one read instead of each page doing its own.
*/

/**
  Real paths LightMac cleans, read from Rules/, in a steady shuffle: the rows of the home footer's backdrop.
  40 rows a side; each is long enough to cover half of a wide screen.
*/
export const RULE_PATH_ROWS: string[] = (() => {
  const rulesDir = path.resolve(process.cwd(), "../Rules");
  const paths = new Set<string>();
  for (const dir of fs.readdirSync(rulesDir)) {
    const full = path.join(rulesDir, dir);
    if (!fs.statSync(full).isDirectory()) continue;
    for (const f of fs.readdirSync(full)) {
      if (!f.endsWith(".toml")) continue;
      for (const m of fs.readFileSync(path.join(full, f), "utf8").matchAll(/"(~\/[^"*]{6,80})"/g)) paths.add(m[1]);
    }
  }
  // A steady shuffle, so every build draws the same field.
  const hash = (s: string) => [...s].reduce((n, c) => (n * 31 + c.charCodeAt(0)) >>> 0, 7);
  const list = [...paths]
    .map((p) => [hash(p), p] as const)
    .sort((a, b) => a[0] - b[0])
    .map(([, p]) => p);
  let next = 0;
  return Array.from({ length: 80 }, () => {
    let row = "";
    while (row.length < 190) row += list[next++ % list.length] + "\u2003";
    return row;
  });
})();

export type CatalogApp = { token: string; name?: string };
export type Collection = { id: string; title: string; audience: string; featured?: string; apps: CatalogApp[] };

/** The hand-picked app sets from Catalog/collections.json. */
export const COLLECTIONS: Collection[] = JSON.parse(
  fs.readFileSync(path.resolve(process.cwd(), "../Catalog/collections.json"), "utf8"),
).collections;

/** Tokens that have an icon in public/apps. */
export const APP_ICONS = new Set(
  fs
    .readdirSync(path.resolve(process.cwd(), "public/apps"))
    .filter((f) => f.endsWith(".png"))
    .map((f) => f.slice(0, -4)),
);
