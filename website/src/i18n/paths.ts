import { getCollection } from "astro:content";
import { LOCALES } from "./locales";

/**
 * Content entries live flat for English (articles/<slug>.md) and under their locale folder otherwise
 * (articles/uk/<slug>.md), so the loader id encodes the language: "uk/<slug>" vs "<slug>".
 */
export function entryLocale(id: string): { path: string; slug: string } {
  const [first, ...rest] = id.split("/");
  if (rest.length > 0 && LOCALES.some((l) => l.path === first)) {
    return { path: first, slug: rest.join("/") };
  }
  return { path: "en", slug: id };
}

type EntryCollection = "articles" | "folders";

/** One collection's entries in one language, newest first. */
export async function localeEntries<C extends EntryCollection>(collection: C, path: string) {
  return (await getCollection(collection))
    .filter((e) => entryLocale(e.id).path === path)
    .sort((a, b) => b.data.date.valueOf() - a.data.date.valueOf());
}

export async function articlePaths(path: string) {
  return (await localeEntries("articles", path)).map((article) => ({
    params: { slug: entryLocale(article.id).slug },
    props: { article },
  }));
}

export async function folderPaths(path: string) {
  return (await localeEntries("folders", path)).map((folder) => ({
    params: { slug: entryLocale(folder.id).slug },
    props: { folder },
  }));
}

/** The route inside a locale URL: "/uk/articles/x/" -> "articles/x"; "/" -> "". */
export function routeFromPathname(pathname: string): string {
  const segments = pathname.split("/").filter(Boolean);
  if (segments.length > 0 && LOCALES.some((l) => l.path === segments[0])) segments.shift();
  return segments.join("/");
}

/** Legal pages stay English until translated. */
const ENGLISH_ONLY = ["privacy", "terms", "cookies"];

/** The languages a route exists in, so the menu and hreflang never point at a page that was not built. */
export async function routeLocales(route: string) {
  if (ENGLISH_ONLY.includes(route)) return LOCALES.filter((l) => l.path === "en");
  const [collection, slug] = route.split("/");
  if (!slug || (collection !== "articles" && collection !== "folders")) return LOCALES;
  const built = new Set(
    (await getCollection(collection)).map((e) => entryLocale(e.id)).filter((e) => e.slug === slug).map((e) => e.path),
  );
  return LOCALES.filter((l) => built.has(l.path));
}
