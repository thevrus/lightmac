/*
  The one place the legal pages get their facts. The publisher's name and address are still empty:
  the pages leave them out until they are filled, and show the email alone. Fill both before the public release.

  The legal pages are English-only for now; see Document.astro and LanguageMenu.astro.
*/

export const LEGAL = {
  /** Full legal name of the publisher/controller (person or company). Empty = not shown yet. */
  controllerName: "",
  /** Postal address a user or regulator can write to. Empty = not shown yet. */
  controllerAddress: "",
  /** Monitored mailbox for privacy requests and support. Must exist before the pages go live. */
  privacyEmail: "privacy@lightmac.app",
  /** Shown when the publisher is outside the EU/EEA and targets people inside it (GDPR Art. 27). Empty = none appointed. */
  euRepresentative: "",
  /** Who serves lightmac.app and keeps its server logs, and for how long. Host: Cloudflare Pages (functions/ + public/_routes.json). Log retention period is the host setting; owner to confirm the days. */
  websiteHost: "This site is hosted on Cloudflare Pages.",
  /** PostHog region actually used by release builds. Release default is US cloud; EU builds must set POSTHOG_HOST=https://eu.i.posthog.com (scripts/release/make-release.sh). */
  analyticsHost: "PostHog US cloud by default; a release build for Europe sets the EU host, https://eu.i.posthog.com",
  /** Date the current versions took effect, e.g. "18 December 2026". Update on every change. */
  effectiveDate: "24 December 2026",
};

/** The publisher as the pages print it, or "" while neither line is filled. */
export const publisher = [LEGAL.controllerName, LEGAL.controllerAddress].filter(Boolean).join(", ");
