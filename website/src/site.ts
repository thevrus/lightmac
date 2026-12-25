/** The DMG of the newest release, for M chips and Intel. null shows "Coming soon" on every Download button. */
export const DOWNLOAD_URL: string | null = "https://github.com/thevrus/lightmac/releases/latest/download/LightMac.dmg";

/** false until Apple has notarized the app: Download then says how to open it the first time, and there is no Homebrew line. */
export const NOTARIZED: boolean = false;

/**
  false while the code is private: the site says only that LightMac is free (`untilPublic` in the locales), with no GitHub
  link. Set it to true in the same change that makes the repository public.
*/
export const REPO_PUBLIC: boolean = true;

export const REPO_URL = "https://github.com/thevrus/lightmac";

export const BREW_COMMAND = "brew install --cask thevrus/tap/lightmac";

/** The production origin: the fallback when astro.config sets no `site`. */
export const SITE_URL = new URL("https://lightmac.app");
