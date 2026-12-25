# Languages and plain words

LightMac's words come from one catalog: `Sources/ClmApp/Localization/Localizable.xcstrings`
(source language English; German, Spanish, French and Japanese included). Code reads through `L10n` in
`Sources/ClmApp/L10n.swift`. This note is the standard for new words and the map of what is
still English only.

## Plain words first

Every screen must pass the v1 test: a non-technical person understands it without help, and a
developer can still see exactly why. In practice:

- Say what happens, in everyday words. No unexplained tech terms. When a term cannot be avoided
  (Homebrew, Trash, Finder, a macOS settings path), keep the proper name and explain it beside it.
  Done in this pass: "Toolchains" became "Programming tools", "Dotfiles" became "Settings files of
  old tools", "Flush the DNS cache" became "Clear saved website addresses" (the body still says
  "(the DNS cache)" once, for the person who knows that name), "Mem/PWR/PID" became
  "Memory / Energy / Process No.", "Can go" became "Can be removed", "Leftovers" became
  "Left behind".
- Buttons are verb + object, sentence case: "Scan your Mac", "Move to Trash…", "Clean 2.1 GB".
  One word per concept everywhere: Clean (moves to Trash), Scan, Undo, Trash, selected.
- No idioms that read wrong in another language: not "can go", "stayed", "half installed", or
  "squeezing memory". Write the literal thing: "did not move", "partly installed".
- Numbers, sizes and dates always come from formatters in the current locale, never from a
  hand-built string. Counts use the plural helpers (`L10n.items/apps/copies/groups/folders/files/
  tasks/lists`), never `+ "s"` and never a hand-rolled `n == 1` fork in view code.

## How a string becomes translatable

- The catalog key is the English sentence itself. `L10n.t("Scan your Mac")` therefore reads as
  the final English text and still finds its translation. Missing bundle or missing entry falls
  back to the key, so English never breaks.
- Half sentences never travel alone. One catalog entry holds the whole sentence with placeholders:
  `L10n.t("Moved %@ to the Trash", size)`. A translation may reorder the values (`%1$@`).
- Counts inside sentences use the plural helpers as arguments (`"%@ selected, %@"` with
  `L10n.items(count)`), or, where the count drives the sentence's own grammar, a plural-variation
  entry read with one literal interpolation (see the "identical copies" line in DuplicatesModel).
  Interpolated keys must be literals at the call site; a variable key misses the catalog.
- `Bundle.main` wins when it holds the strings (the packaged app), else the SwiftPM bundle
  (`swift run`, tests). `scripts/release/make-release.sh` copies the compiled `.lproj` folders
  into `Contents/Resources` and refuses to package without them. `CFBundleLocalizations` in
  `scripts/release/Info.plist` must list every shipped language.

## Adding a language

1. In `Localizable.xcstrings`, add the new locale to each entry (copy the English value as the
   starting point, then translate). Xcode's catalog editor shows what is still untranslated.
2. Add the locale code to `CFBundleLocalizations`. The release script picks up the new `.lproj`
   folder automatically.
3. Add the case to `AppLanguage` in `SettingsView.swift` (the Settings > General picker; System
   stays the default and follows the Mac) with its endonym as a catalog key, identical in every
   language. No other code change: `L10n` reads the pick from defaults on every lookup.

Machine translation is a starting point only; a person who uses the language should read the
result before it ships. Keep placeholders (`%@`, `%lld`, `%1$@`) exactly as they are.

## What is migrated, what is not

Migrated (English, German, Spanish, French and Japanese in the catalog, 813 keys): the main path and its neighbours —
navigation and tabs, Clean's hero/status/buttons/toasts, Results and the review deck questions,
ConfirmSheet, Settings (General, Notifications, Hidden, About), Activity headers and menus,
Optimize's tasks and fixes, Duplicates/Orphans/Deep Clean lines, size units, and the app menus.
Since then every remaining view literal (help texts and secondary screens: OptimizeView,
UninstallView, AnalyzeView, AskView, StoreView, UpdatesView, DeveloperView, StartupView,
AIToolsView, MenuBarView, ProblemReportView, DuplicatesView, Health, HistoryView, Status,
Tools) has its key in the catalog too; 16 dead keys were pruned at the same time.

Still English only (the inventory, newest count first):
- The Ask answers and other verdict sentences built in CleanKit (AskRouter, RuleAsker and friends).
  They build in a module with no bundle; they need a bundle passed in or the same
  `Bundle.main`-with-fallback trick `SizeText` uses for units. The hand-rolled plural in
  `RuleAsker.count(_:_:)` (a generic noun + "s") cannot localize until its callers pass catalog
  keys per noun.
- Rule reasons from `Rules/*.toml` and other engine sentences: English by design for now; they are
  data files shared with the CLI.
- The `clm` CLI and its JSON: English only, on purpose. JSON keys never translate; help text may
  follow later through the same catalog if the CLI ever ships strings.

Known rough edges: size units have no singular ("1 bytes" reads as in Finder per-locale only
where the unit name itself differs); a few status lines avoid verb agreement across counts by
using fragments ("3 items back in place") so one format serves every count.
