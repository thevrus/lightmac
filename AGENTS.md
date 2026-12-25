<!-- harness:commands:start -->
## Commands

Maintained by harness-factory from `.harness/config.json`. Edit the config and re-run the installer instead of editing this table.

| Task | Command |
| --- | --- |
| Setup | `swift package resolve` |
| Build | `swift build` |
| Test | `swift test` |
| Lint | `swift format lint --strict --recursive Sources Tests` |
| Run | `swift run clm scan` |
<!-- harness:commands:end -->

<!-- harness:context:start -->
## Things you cannot find in the code

<!-- Written once by harness-factory and never overwritten. Answer briefly; delete a prompt you cannot answer yet. Do not describe what the code already shows. -->

Product scope and milestones: `docs/v1.md`. Sources and licenses: `docs/research.md`.

**Never without a human**
- Anything that deletes, moves or overwrites user files (the executor, uninstaller, `brew uninstall --zap`). Deletion goes to the Trash with a journal, never `rm`. The one permanent delete is `Sources/CleanExec/TrashExpiry.swift`: what the app's Clean moved and showed a date for, after 7 days, proven by our own journal. No other screen's removals. Tests that delete use a temp fixture tree only.
- What the one-click clean may take: `junk`, `cold`, `idle` tiers, plus in the app the recently used (`warm`) caches `DeepClean.ticked` picks (they come back by themselves; owner, 2026-12-18). `clm clean` takes those only with `--recent`. `hot`, `review`, `protected` and anything with a `projectHold` (open, uncommitted, could not be checked) are never auto-cleaned. One rule decides for every surface: `Sources/CleanKit/DeepClean.swift`; do not copy it. Changing tier rules or `Tier.autoCleanable` needs review.
- The license (GPL-3.0) and attribution: code or rules taken from another project keep their notice in `NOTICE`. Never copy from a project whose license does not fit GPL-3.0 (none, non-commercial, source-available); check the license before you open the code.
- The product name must not contain "Homebrew".

**Dangerous or slow**
- `clm scan` and `Walker.measure` on `~` read the whole home folder (16 s+, heavy I/O). Tests use fixture trees, never the real home.
- Do not run `brew install/uninstall/upgrade` in tests or by default; use `--dry-run` or read the JSON API.
- No malware scanning, no network calls except Homebrew's API, Sparkle's feed, anonymous usage counts, and macOS's own `networkQuality` run only when the person presses Internet Speed on Tools. Usage counts go only through `Analytics` (`Sources/ClmApp/Analytics.swift`): on once the welcome has said so, with a switch in Settings (owner, 2026-12-24), a closed list of events, never a path, file, app or cask name, sizes only as ranges. Adding an event or changing the default needs review.

**Surprising decisions**
- All Swift, no Rust core: measured within 10-20% of Rust (docs/research.md). Speed comes from `getattrlistbulk` and the saved index, not the language. Never use `FileManager` enumeration on hot paths (6x slower).
- Rules use the `Rules/poo` TOML schema, so those files load unchanged. Add our own rules in new files, do not edit imported ones.
- UX rule: one button first (Scan → one number → Clean → Undo). Details are one click away, never in the main path. Do not copy another cleaner's look.
<!-- harness:context:end -->
