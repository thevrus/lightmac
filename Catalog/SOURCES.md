# How `collections.json` was picked

Checked 2026-12-09. Every one-liner (`why`) is our own wording; none is copied from Homebrew's
`desc`, a vendor page or another catalog. No app is listed for money, and no link carries an
affiliate code.

## Inputs

1. **Homebrew install counts** (the only network source we use): 365-day installs from
   `https://formulae.brew.sh/api/analytics/cask-install/365d.json` and
   `https://formulae.brew.sh/api/analytics/install-on-request/365d.json`. Used to check that a pick
   is something people actually install, not to rank. A low count was accepted when the app is the
   best of its kind (xScope, Lunacy, Framer, Descript, GPT4All).
2. **Community lists** (read before this run, not fetched under the network rule):
   - awesome-mac, https://github.com/jaywcjlove/awesome-mac
   - open-source-mac-os-apps, https://github.com/serhii-londar/open-source-mac-os-apps
   - Objective-See's free tools, https://objective-see.org/tools.html (the privacy collection)
   - Privacy Guides' recommendations, https://www.privacyguides.org/en/tools/
3. **Our existing `groups.json`**, so the two files agree on labels (a test enforces it).

## Token check

All 109 tokens resolve in Homebrew's live `cask.json` / `formula.json` on 2026-12-09, none
deprecated or disabled. The trimmed records are saved as
`Tests/BrewKitTests/Fixtures/collections-cask.json` and `collections-formula.json`; the test
`everyTokenResolvesInTheRecordedHomebrewAPI` fails if a token is added that is not in them.

Considered and left out because Homebrew has no usable cask: Cursor, Windsurf, DaVinci Resolve,
iA Writer, Ulysses, AeroSpace (third-party tap only), Pixelmator Pro, darktable (disabled),
Affinity Designer 2 (replaced by `affinity`), Msty (deprecated). `eagle` is Autodesk EAGLE, not the
design asset manager.

## Names

`name` is how the app writes its own name, and is set only where the token read as words would be wrong
(`vlc` would show "Vlc"). Install shows it whether or not Homebrew's list is loaded. The test
`everyAppHasItsRightNameWithoutHomebrewsList` checks each shown name against the recorded Homebrew data.

## Icons

`icons/<token>.heic` come from CaskFlow (github.com/alielsokary/CaskFlow, `icons` branch, MIT; notice in
`icons/LICENSE`); see below. App names and logos belong to their owners. An installed app shows its own icon. One
without a file here uses its app's or maker's (`looksLike` in `Sources/ClmApp/AppIcons.swift`), else the Terminal's
picture. A file that is a plain square is given a Mac icon's margin and corners when it is shown, not in the file.

## Labels

| Label | Meaning |
| --- | --- |
| `openSource` | Free, source under an open license |
| `free` | Free, source closed |
| `freemium` | Useful free tier, more for money (OrbStack and Docker Desktop: free for personal use, paid for business) |
| `paid` | One-time purchase, a trial may exist |
| `subscription` | Needs a recurring payment to be useful (Mullvad VPN, Claude Code) |

`groups.json` only has `free`, `openSource`, `paid` (the CleanKit `Pricing` contract), so
`freemium` maps to `free` and `subscription` to `paid` there. Label review of `groups.json`:
`claude-code` was `free`, now `paid` (it needs a Claude plan or API key). OrbStack and Docker
Desktop stay `free` in groups but are `freemium` here, which is the honest answer.

Prices and terms change. Re-check labels when the catalog is next revised.

## Categories and icons

`categories.json` and the icons are written by `scripts/catalog/update.py` from files fetched on 2026-12-11; the
script's first lines say which and from where. The app itself fetches neither.

- **Categories**: CaskFlow's `categories.json` (MIT, Copyright © 2026 Ali Elsokary, https://github.com/alielsokary/CaskFlow,
  commit `9924491c3512`), under our titles. Its "Other" is left out, as it names nothing. About 94% of Homebrew's apps are
  in one; the rest are found by search. "AI" also counts apps CaskFlow sorts as AI second.
- **Icons**: the same project's `icons` branch at `4199b0d9ddfe5f31d2af87c56aa66cc3671a15df`, every icon there of an app Homebrew
  offers today (3,945 of 4,383 apps; fonts are not apps), made small (192 pixels, HEIC). The script refuses another commit,
  and skips a file that is not a picture or that no app is named after.
