# LightMac site

Static site for LightMac. Part of this GPL-3.0 project.

```sh
npm install
npm run build
```

Add an article by creating a Markdown file in `src/content/articles/` with `title`, `description`, and `date`. The file name is the URL: `src/content/articles/notes.md` becomes `/en/articles/notes/` (see Languages).

## Article pages

The list and the articles share the home page's container (`wide` on `Document`; `--container` and `--gutter` in `src/styles/global.css`). Their own styles are in `src/styles/articles.css`: a grid of drawing, date and title, and one centred reading column. Keep them that plain: the `description` is for search engines and link previews, not the page.

Writing one so search and AI assistants can quote it: the title is what people type, 60 characters or fewer, and holds no " · LightMac"; the description is 160 or fewer, in quotes when it has a colon; the first paragraph and the first sentence under each question heading answer it and make sense alone. Change `updated` only with a real change. The share image (`src/pages/og/[slug].png.ts`), the schema and the sitemap date are made from the file at build time. `npm run build` ends with `scripts/check-build.mjs`, which fails on a broken link, a missing or overlong English title or description, invalid schema, or a page the sitemap misses. After a deploy that changed pages, `npm run indexnow` tells Bing and the engines that share its list.

## Article drawings

Every article has one isometric drawing, shown in the list and under its title. It is drawn at build time by `src/drawings/articles.ts`, keyed by the article's file name; an article without one stops the build. To keep them one set:

- Compute every point with `src/drawings/isometric.ts`; never type a screen coordinate. All share one frame (480 × 320) and one scale. Keep at least 12 px of air on every side.
- Grey only. Faces are `top`, `left`, `right`; lines are `edge`, `etch`; small flat detail is `mark`. The colours live in `src/styles/drawings.css`. Add no colour in a drawing.
- One idea is `hot` (near-black): what the article is about. Keep it small. Dashed (`ghost`) means not really there: gone, shared or not yet back.
- No words, so one drawing serves every language.
- Look at it at 290 px wide, the smallest it gets in the list. A part under 4 px there is too small.

## Home page

Tiles on one grid: plain plates, painted grounds (`public/backdrop/`), large light type, and headings that run on into their text (`.run`). Its styles are in `src/styles/landing.css`, all under `html.lp`, which `Document` sets on the home page only. It follows the visitor's light or dark appearance; captures stand on a painted ground and stay light (the Undo one is made by `scripts/capture-undo.mjs`). Its end is `src/components/HomeClosing.astro`; every other page ends with `HomeFooter.astro`.

## Home drawings

The five isometric drawings on the home page (`src/drawings/works.ts`, `src/drawings/trust.ts`) are one set, apart from the articles' grey one. To keep them so:

- Take the scale, radii, heights, block, list row and dotted line from `src/drawings/kit.ts`; do not set them in a drawing. One scale, so a block is the same size in every tile.
- Blue (`goes`) is what goes or moves, green (`safe`) is safe or a yes. Everything else is grey. A tone changes colours only, never a line's width.
- Every sign lies on a face (`lay`, `hang`) and reads up to the right; arrows come from `arrows`. No square corners.

## Languages

The site ships in twelve languages, each under its own prefix: `/en/`, `/uk/`, `/zh-cn/`, `/zh-tw/`, `/ja/`, `/ko/`, `/fr/`, `/de/`, `/it/`, `/es/`, `/pt/`, `/nl/`. Old unprefixed URLs (`/about/`, `/articles/x/`) redirect to English. The root `/` is a redirect, not content: it sends each visitor to their saved pick (`localStorage` key `lightmac-lang`, written by the header switcher), else to the first matching browser language (`uk-UA` lands on `/uk/`; Chinese splits into simplified/traditional by script or region), else English. On Cloudflare Pages `functions/index.ts` answers `/` with a 302 from the `Accept-Language` header, using `detectLocalePath` in `src/i18n/locales.ts`; `public/_routes.json` keeps every other URL static. It cannot see the saved pick, so it adds `#auto` and a script in the home page's head switches to the pick, then clears the mark. The mark replaces any anchor, so link to `/en/#space`, not `/#space`. Deploy from this folder, or `functions/` is left out. Where the function does not run (`npm run dev`, `npm run preview`), the root page does the same with a script.

Structure:

- `src/i18n/locales.ts` — the locale list (URL path, BCP 47 code, switcher label). Keep it in sync with `i18n.locales` and the sitemap locales in `astro.config.mjs`.
- `src/i18n/locales/<path>.ts` — every UI string for that language, same shape as `en.ts` (`UIStrings` in `src/i18n/ui.ts`). Placeholder `{tokens}` and `linkRoute` values stay verbatim; plural-form objects may add the CLDR forms the language needs.
- `src/content/articles/<path>/` and `src/content/folders/<path>/` — translated Markdown. English files sit at the folder root; translations go in the locale subfolder with the same file name. Keep `date`/`updated`/`path` frontmatter byte-identical, code and paths untouched, and rewrite internal links to the locale prefix.
- `src/i18n/safety/<path>.json` — translations of the generated safety strings, keyed by the exact English source (`src/i18n/safety-source.json` lists them). Anything absent (file names, commands) stays English on purpose.
- `src/pages/<path>/` — one thin wrapper per page per language over the shared views in `src/views/`. Folder names must match the locale `path` exactly (`zh-cn`, not `zh-CN`).

There is deliberately no `i18n.fallback`: fallback generation collided with the literal locale routes at build time. A new English-only page therefore 404s in other languages until it is translated, instead of silently serving English under a foreign URL. Article and folder bodies are machine translations and still need a native read before anyone calls them finished (see `docs/localization.md` in the repo root).

Legal pages (`/en/privacy/`, `/en/terms/`, `/en/cookies/`) are the one deliberate exception to the wrapper-per-locale rule: they exist only in English until translated, because serving legal text in English under a foreign URL is worse than a clear English-only page. `routeLocales` in `src/i18n/paths.ts` lists the languages a page exists in, and `Document` (hreflang) and `LanguageMenu` offer only those (the same goes for an article without translations), the closing screen of each legal page links the three, and `/privacy` etc. redirect to English in `astro.config.mjs`. Their facts live in `src/legal.ts`. To add a translation: copy the view's strings per locale, add `src/pages/<path>/` wrappers, then drop the route from `ENGLISH_ONLY` there.

To add a language: add it to `locales.ts` and `astro.config.mjs` (locales + sitemap), create the `src/pages/<path>/` wrappers, then fill the three content spots above. Every page but the home page is white, with one header, one closing screen and one container (tokens in `src/styles/home.css`, text pages in `src/styles/articles.css`; About, What it cleans and the legal pages go through `src/components/TextPage.astro`). A ` | ` in a home title marks where its second part starts; the home page shows it as a space.

## Font

Every page: Inter by Rasmus Andersson (OFL 1.1), self-hosted from `src/fonts/`. `scripts/make-fonts.sh` rebuilds the files from the official download; a new language with letters outside its ranges needs them added there and in `unicode-range` in `src/styles/global.css`. Chinese, Japanese and Korean pages use Inter for Latin letters and figures and the system font for the rest.
