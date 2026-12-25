---
title: "Can I delete the Homebrew cache? brew cleanup and where it lives"
description: Yes. ~/Library/Caches/Homebrew holds downloads only. Run brew cleanup, add --prune=all to empty it, and use -n first to see what would go.
date: 2026-12-18
path: ~/Library/Caches/Homebrew
safe: Yes. It holds downloaded bottles, casks and metadata. Installed software lives elsewhere.
comesBack: A download, the next time you reinstall or upgrade a package whose file was removed.
lightmac: The app's Clean takes Homebrew downloads (downloads and Cask), recently used ones too.
measured: 2.7 GB in ~/Library/Caches/Homebrew, of which downloads were 2.3 GB, on one of our Macs in December 2026
---

Yes, you can delete the Homebrew cache. `~/Library/Caches/Homebrew` holds the files Homebrew downloaded, so removing them costs a download if you reinstall that package later. Your installed formulae and casks are in Homebrew's prefix, not in this folder. The safest way to clear it is Homebrew's own `brew cleanup`.

## Where is the Homebrew cache?

Ask Homebrew:

```
brew --cache
```

On macOS the default is `~/Library/Caches/Homebrew`. The [Homebrew manpage](https://docs.brew.sh/Manpage) says `$HOMEBREW_CACHE` sets it ("Use this directory as the download cache"), so a different answer means that variable is set. On one of our Macs the folder was 2.7 GB, and 2.3 GB of that was in `downloads`.

## What does brew cleanup remove?

Per `brew help cleanup`, it removes stale lock files and outdated downloads for all formulae and casks, and old versions of installed formulae. With names after it, it does this only for those packages. It also removes downloads more than 120 days old. You can change that limit with `$HOMEBREW_CLEANUP_MAX_AGE_DAYS`.

Plain `brew cleanup` is conservative on purpose. A download that is recent, or for the version you have installed, can stay.

## How do I free the most space?

Use the options, in this order:

| Command | What it does |
| --- | --- |
| `brew cleanup -n` | Dry run. Shows what would be removed, removes nothing. |
| `brew cleanup` | The standard cleanup described above. |
| `brew cleanup --prune=all` | Removes all cache files. `--prune=<days>` removes those older than that many days. |
| `brew cleanup -s` | Scrubs the cache, including downloads for the latest versions. Downloads for installed formulae and casks are still kept. |
| `brew cleanup --prune-prefix` | Only prunes symlinks and directories from the prefix and removes no other files. |

Run `brew cleanup -n` first. The `-n` is short for `--dry-run`, and it is the one command here that cannot cost you anything.

If you want the folder gone entirely, the same help text gives `rm -rf "$(brew --cache)"`. That skips the Trash, and the plain commands above do the job with less risk.

## Does Homebrew clean up by itself?

Partly. After `brew install`, `brew upgrade` and `brew reinstall`, Homebrew runs cleanup for the packages it touched, unless `$HOMEBREW_NO_INSTALL_CLEANUP` is set. A full cleanup also runs after the number of days in `$HOMEBREW_CLEANUP_PERIODIC_FULL_DAYS`, which defaults to 30. Because those runs are tied to installs and upgrades, a Mac where you rarely use `brew` keeps old downloads for a long time. That is how a cache reaches a few gigabytes.

## What happens if I delete it and reinstall?

Nothing breaks. Homebrew downloads the bottle or cask file again. You pay the download time.

## What LightMac does with the Homebrew cache

LightMac treats `~/Library/Caches/Homebrew/downloads` and the `Cask` folder as downloads that can be fetched again, and the app's Clean takes them, recently used ones included. The `clm` command waits until they have been unused for 3 days. Everything it removes goes to the Trash, and Undo puts it back. Cleaning never runs `brew install`, `uninstall` or `upgrade`. What it may clean is on [What LightMac cleans](/en/safety/).

The other package caches are on their own pages: [npm, pnpm and Yarn](/en/folders/npm-pnpm-yarn-caches/) and [Gradle, Cargo and Maven](/en/folders/gradle-cargo-maven-caches/). The wait for each is in [Mac developer files: what you can delete](/en/articles/what-developer-files-on-a-mac-come-back/).

## Sources

- Homebrew, [Manpage](https://docs.brew.sh/Manpage). `brew cleanup` options, `brew --cache`, `HOMEBREW_CACHE`, `HOMEBREW_CLEANUP_MAX_AGE_DAYS`, `HOMEBREW_CLEANUP_PERIODIC_FULL_DAYS`, `HOMEBREW_NO_INSTALL_CLEANUP`.
- Checked locally: `brew help cleanup`, `brew --cache`, `du -sh`.
