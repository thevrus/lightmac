---
title: "Mac cleaners compared: CleanMyMac, DaisyDisk and three more"
description: "Price, undo, open source and what each deletes for good: CleanMyMac, DaisyDisk, TrashMac, TinySift and LightMac, from their makers' own pages."
date: 2026-12-30
---

We make LightMac, one of the five apps below, so read this with that in mind. Everything about the other four comes from their makers' own pages, read on 30 December 2026 and linked at the end. We did not test them. Where a page does not say, the table says "not stated".

In short: pick CleanMyMac if you want malware scanning in the same app. Pick DaisyDisk if you want a map of the disk and will choose what to delete yourself. Pick TrashMac if you want a one-time price and your own files moved to the Trash. TinySift and LightMac are free and open source, and LightMac can put a clean back with one click for seven days.

## What do they cost, and what do they run on?

| | Price | Free to try | Oldest macOS | Source code |
| --- | --- | --- | --- | --- |
| **CleanMyMac** | From $3.33 a month, or a one-time purchase | Free trial | 11 | Not stated |
| **DaisyDisk** | $9.99 once, up to 5 personal Macs | Yes, but the trial cannot delete | 12 | Not stated |
| **TrashMac** | $9.99 once or $5.99 a year, for one Mac | Scanning, and the first 1 GB moved | 13 | Not stated |
| **TinySift** | Free | Everything | 14 | Open, GPL-3.0 |
| **LightMac** | Free | Everything | 15 | Open, GPL-3.0 |

TrashMac's prices are its normal ones. On the day we looked they were $6.99 once, or $4.19 for the first year, with a sale until 5 January.

## Can you undo a clean?

This is the question we would ask first. A cleaner will sooner or later take something you wanted.

| | Where files go | Getting them back |
| --- | --- | --- |
| **CleanMyMac** | Duplicates are deleted for good. For other files, not stated on the pages we read | Not stated |
| **DaisyDisk** | Deleted for good, not moved to the Trash | Five seconds to cancel, then no |
| **TrashMac** | Your files go to the Trash. Old `node_modules` and rebuildable caches are deleted for good | Put Back in the Finder, where available |
| **TinySift** | Your files go to the Trash. Rebuildable caches are deleted for good by default; a setting sends most to the Trash | Undo for large files. Putting a clean back is planned |
| **LightMac** | The Trash. After seven days, LightMac deletes what its own Clean moved for good | One click puts a clean back, for seven days |

Our own row has limits too:

- A setting, off by default, empties the Trash after each clean. With it on, there is no undo.
- Files waiting in the Trash still take up space until they leave it.
- Outside Clean, removing Docker data, Homebrew's old downloads, an Ollama model or Time Machine's local snapshots uses that tool's own delete. LightMac asks first, and it cannot be undone.

Deleting a cache for good is a fair choice. It frees the space at once, and the cache comes back by itself. It is only a problem when something in that cache was not a cache.

## What else do they do?

| | Malware scan | Removes apps and their files | Finds duplicates | Notarized by Apple |
| --- | --- | --- | --- | --- |
| **CleanMyMac** | Yes | Yes | Yes | Yes |
| **DaisyDisk** | Not stated | Not stated | Not stated | Not stated |
| **TrashMac** | No | Yes, paid | Yes | Yes |
| **TinySift** | No | Yes | Yes | Yes |
| **LightMac** | No | Yes | Yes | Not yet |

DaisyDisk does one job: it shows what fills a disk. The pages we read do not mention the rest.

## Where is LightMac the wrong choice?

- **You need a malware scan.** LightMac has none.
- **Your Mac runs macOS 14 or older.** LightMac needs macOS 15.
- **You do not want to pass a macOS warning.** Apple has not notarized LightMac yet, so the first time you open it you have to allow it in System Settings, under Privacy & Security.
- **You want an app with years behind it.** LightMac came out in December 2026.

What we offer instead: it is free, you can read all of its code, a clean can be put back, and there is a [safety test you can run yourself](https://github.com/thevrus/lightmac/tree/main/scripts/scorecard). We wrote that test, so do not take its result on trust either.

For what any cleaner should leave alone, whichever you pick, see [Are Mac cleaners safe?](/en/articles/what-a-mac-cleaner-must-never-delete/).

## Sources

All read on 30 December 2026. Prices are in US dollars. If something here is out of date, [tell us](https://github.com/thevrus/lightmac/issues) and we will correct it.

- CleanMyMac: [product page](https://macpaw.com/cleanmymac), [purchase options](https://macpaw.com/support/cleanmymac/knowledgebase/purchase-options), [duplicate files](https://macpaw.com/support/cleanmymac/knowledgebase/duplicate-files), [uninstaller](https://macpaw.com/support/cleanmymac/knowledgebase/uninstaller).
- DaisyDisk: [product page](https://daisydiskapp.com/), [what the trial leaves out](https://daisydiskapp.com/guide/4/en/ReasonsToBuy/), [deleting files](https://daisydiskapp.com/guide/4/en/DeletingFiles/), [recovering deleted files](https://daisydiskapp.com/guide/4/en/Undelete/).
- TrashMac: [product page](https://trashmac.com/), [pricing](https://trashmac.com/pricing/), [terms](https://trashmac.com/terms/), [features](https://trashmac.com/features/), [download](https://trashmac.com/download/), [malware](https://trashmac.com/guides/mac-cleaner/).
- TinySift: [product page](https://tinysift.app/), [source and README](https://github.com/mxrsv/tinysift), [what clean does](https://github.com/mxrsv/tinysift/blob/main/docs/user/clean.md).
