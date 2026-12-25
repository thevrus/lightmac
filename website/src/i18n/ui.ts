/*
  All site words by language. English lives here; every other file in ./locales/ exports the same
  UIStrings shape (see ./locales/en-shape via the `en` object below as the template). Templates with
  placeholders keep their {tokens} exactly; fill() substitutes them. Word forms for counts use
  pluralize() with Intl.PluralRules categories ("one", "few", "many", "other", ...).
*/

import { DEFAULT_LOCALE, LOCALES, type LocaleInfo } from "./locales";
import { REPO_PUBLIC } from "../site";
import en from "./locales/en";
import uk from "./locales/uk";
import zhCn from "./locales/zh-cn";
import zhTw from "./locales/zh-tw";
import ja from "./locales/ja";
import ko from "./locales/ko";
import fr from "./locales/fr";
import de from "./locales/de";
import it from "./locales/it";
import es from "./locales/es";
import pt from "./locales/pt";
import nl from "./locales/nl";
import safetyUk from "./safety/uk.json";
import safetyZhCn from "./safety/zh-cn.json";
import safetyZhTw from "./safety/zh-tw.json";
import safetyJa from "./safety/ja.json";
import safetyKo from "./safety/ko.json";
import safetyFr from "./safety/fr.json";
import safetyDe from "./safety/de.json";
import safetyIt from "./safety/it.json";
import safetyEs from "./safety/es.json";
import safetyPt from "./safety/pt.json";
import safetyNl from "./safety/nl.json";

export interface QAItem {
  q: string;
  a: string;
  linkLabel?: string;
  /** Route inside this locale, no leading/trailing slash, e.g. "articles/some-slug". */
  linkRoute?: string;
  after?: string;
}

/** A link inside this locale: label plus route (no leading/trailing slash). */
export interface RouteLink {
  label: string;
  route: string;
}

/**
  The selling sections of the home page. Optional while only English has them:
  HomeView renders them only where a locale defines `home`, so no page shows English under a foreign URL.
*/
export interface HomeStrings {
  /** The hero title: one or two short sentences, each on its own line where it fits; " | " marks the turn. {mascot}, {apps}, {trash} and {undo} are pictures; each needs a space and a word after it. */
  statement: string;
  features: {
    title: string;
    /** `id` names the anchor and the backdrop (public/backdrop/); `shot` is a file under public/app/. */
    items: { id: string; title: string; body: string; link: RouteLink; shot: string; alt: string }[];
  };
  /** What it works with: three drawings with a line each. */
  works: {
    title: string;
    agent: { title: string; body: string };
    store: { title: string; body: string };
    leftovers: { title: string; body: string };
  };
  /** Three drawings with a line each. `sheets` are the names on the sheets, top to bottom: keep them short. */
  trust: {
    title: string;
    week: { title: string; body: string };
    limits: { title: string; body: string; sheets: string[] };
    inside: { title: string; body: string };
  };
}

/** What stands in for the open-source lines while the code is private (REPO_PUBLIC in site.ts). Delete it once public. */
export interface UntilPublic {
  dek: string;
  fine: string;
  /** In place of the first of `hero.facts`. */
  fact: string;
  homeTitle: string;
  homeDescription: string;
  /** In place of the first answer. */
  answer: string;
  /** In place of the second paragraph of About. */
  about: string;
}

export interface UIStrings {
  untilPublic: UntilPublic;
  home?: HomeStrings;
  skip: string;
  download: string;
  downloadForMac: string;
  /** On every Download button until there is something to download. */
  comingSoon: string;
  /** Under Download until the app is notarized (NOTARIZED in site.ts). */
  firstOpen: string;
  languageLabel: string;
  hero: {
    title: string;
    dek: string;
    fine: string;
    /** The short facts row under the action; each one checked against the app. */
    facts: string[];
  };
  apps: {
    title1: string;
    title2: string;
    dek: string;
    note: string;
    /** Plural forms of the word after a count, e.g. { one: "app", other: "apps" }. */
    countWord: Record<string, string>;
  };
  questions: {
    title: string;
    items: QAItem[];
  };
  homeFooter: {
    line: string;
    linkSafety: string;
    linkQuestions: string;
    linkArticles: string;
    linkAbout: string;
  };
  footer: {
    articles: string;
    safety: string;
    about: string;
    privacy: string;
    terms: string;
    cookies: string;
  };
  about: {
    title: string;
    description: string;
    lede: string;
    whoTitle: string;
    whoParas: string[];
    checkTitle: string;
    checkItems: string[];
    checkNote: string;
    notTitle: string;
    /** Sentence split around the article link: before + link + after. */
    notBefore: string;
    notLink: string;
    notAfter: string;
  };
  safety: {
    title: string;
    description: string;
    lede: string;
    neverTitle: string;
    neverFoot: string;
    howTitle: string;
    /** Placeholders: {count} rules listed, {take} of them one-click. */
    howP1: string;
    howP2: string;
    tiers: Record<string, { title: string; note: string }>;
    tableWhat: string;
    tableWhere: string;
    tableOneClick: string;
    tableUnusedFor: string;
    tableComesBack: string;
    mayTake: string;
    neverWord: string;
    neverSuffix: string;
    /** Placeholder: {count}. */
    showPlaces: string;
    /** Placeholder: {days}. */
    listedOnly: string;
    /** Placeholder: {count}; {days} is the pluralized word. */
    daysTemplate: string;
    daysWord: Record<string, string>;
  };
  articlesIndex: {
    title: string;
    /** What search results show; the page itself says `title`. */
    metaTitle: string;
    description: string;
    empty: string;
  };
  foldersIndex: {
    title: string;
    description: string;
    empty: string;
  };
  byline: {
    by: string;
    team: string;
    updated: string;
  };
  folderLabels: {
    glance: string;
    path: string;
    safe: string;
    comesBack: string;
    measured: string;
    lightmac: string;
  };
  /** Catalog/collections.json ids -> display title and audience line. */
  collections: Record<string, { title: string; audience: string }>;
  /** The animated app-window demo on the home page (AppScreen.astro). */
  demo: {
    /** The sidebar's rows, in the app's order and words. "Mac" and "Homebrew" are names: the same everywhere. */
    navOverview: string;
    navClean: string;
    navAsk: string;
    navStorage: string;
    navFolders: string;
    navDuplicates: string;
    navSystemData: string;
    navDeveloper: string;
    navApps: string;
    navUninstall: string;
    navUpdates: string;
    navExtensions: string;
    navInstall: string;
    navStatus: string;
    navChanges: string;
    navPermissions: string;
    navStartup: string;
    search: string;
    scanning: string;
    scanningStatus: string;
    /** What the spinner says to a screen reader. */
    scanningShort: string;
    foundWords: string;
    foundStatus: string;
    seeIncluded: string;
    scanAgain: string;
    clean: string;
    /** Placeholders: {done} is a number, {total} has its unit. */
    moving: string;
    undo: string;
    /** Placeholder: {size}. */
    moreTemplate: string;
    fine: string;
    movedWords: string;
    cleanedStatus: string;
  };
  meta: {
    homeTitle: string;
    homeDescription: string;
  };
}



const BY_PATH: Record<string, UIStrings> = {
  en,
  uk,
  "zh-cn": zhCn,
  "zh-tw": zhTw,
  ja,
  ko,
  fr,
  de,
  it,
  es,
  pt,
  nl,
};

/** Strings for a locale, by URL path ("uk") or BCP 47 code ("zh-CN"); falls back to English. */
export function uiFor(pathOrCode: string): UIStrings {
  const path = pathOrCode in BY_PATH ? pathOrCode : LOCALES.find((l) => l.code === pathOrCode)?.path;
  const ui = path ? BY_PATH[path] : en;
  return REPO_PUBLIC ? ui : beforePublic(ui);
}

function beforePublic(ui: UIStrings): UIStrings {
  const u = ui.untilPublic;
  const [firstQuestion, ...questions] = ui.questions.items;
  const [, ...facts] = ui.hero.facts;
  return {
    ...ui,
    hero: { ...ui.hero, dek: u.dek, fine: u.fine, facts: [u.fact, ...facts] },
    questions: { ...ui.questions, items: [{ ...firstQuestion, a: u.answer }, ...questions] },
    about: { ...ui.about, whoParas: [ui.about.whoParas[0], u.about] },
    meta: { ...ui.meta, homeTitle: u.homeTitle, homeDescription: u.homeDescription },
  };
}

const SAFETY_BY_PATH: Record<string, Record<string, string>> = {
  en: {},
  uk: safetyUk,
  "zh-cn": safetyZhCn,
  "zh-tw": safetyZhTw,
  ja: safetyJa,
  ko: safetyKo,
  fr: safetyFr,
  de: safetyDe,
  it: safetyIt,
  es: safetyEs,
  pt: safetyPt,
  nl: safetyNl,
};

/**
 * A generated safety.json string in the visitor's language. English source strings are the keys;
 * anything absent (a file name, a command, a new rule not yet translated) stays English on purpose.
 */
export function safetyText(info: LocaleInfo, text: string): string {
  return SAFETY_BY_PATH[info.path]?.[text] ?? text;
}

/** Substitute {tokens} in a template; unknown tokens stay visible so a missing value is obvious. */
export function fill(template: string, vars: Record<string, string | number>): string {
  return template.replace(/\{(\w+)\}/g, (m, k: string) => (k in vars ? String(vars[k]) : m));
}

/** The plural form for n in the given language, e.g. pluralize("uk", 5, { many: "днів", other: "днів" }). */
export function pluralize(localeTag: string, n: number, forms: Record<string, string>): string {
  const category = new Intl.PluralRules(localeTag).select(n);
  return forms[category] ?? forms.other ?? forms.one ?? "";
}

export { DEFAULT_LOCALE };
export type { LocaleInfo };
