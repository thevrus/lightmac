import { detectLocalePath } from "../src/i18n/locales";

/*
  The front door (/), answered by Cloudflare: a real redirect to the visitor's browser language, else
  English, so a crawler without JavaScript reaches a page. public/_routes.json keeps every other
  URL static. The server cannot see a saved pick (it is in localStorage, and the site sets no cookies),
  so the redirect is marked #auto and the home page's head script (Document.astro) honours the pick.
  src/pages/index.astro does the same job where this does not run: astro dev, preview, another host.
*/
export function onRequest({ request }: { request: Request }): Response {
  const languages = (request.headers.get("Accept-Language") ?? "")
    .split(",")
    .map((part) => {
      const [tag, ...params] = part.trim().split(";");
      const q = params.map((p) => /^\s*q=([\d.]+)\s*$/i.exec(p)?.[1]).find(Boolean);
      return { tag: tag.trim(), q: q === undefined ? 1 : Number(q) };
    })
    .filter(({ q }) => q > 0)
    .sort((a, b) => b.q - a.q)
    .map(({ tag }) => tag);

  return new Response(null, {
    status: 302,
    headers: {
      Location: `/${detectLocalePath(languages)}/${new URL(request.url).search}#auto`,
      Vary: "Accept-Language",
      "Cache-Control": "private, no-store",
    },
  });
}
