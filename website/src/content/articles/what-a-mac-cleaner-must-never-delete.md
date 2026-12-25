---
title: Are Mac cleaners safe? What one must never delete
description: A Mac cleaner is safe if it names each file, says why it can go, and uses the Trash. Here are the files one must never delete.
date: 2026-12-10
updated: 2026-12-24
---

A Mac cleaner is safe when it names each file, says why that file can go, and moves it to the Trash so you can put it back. It must never take photos, mail, keys, or password stores. A folder called Cache is not a cache when it holds a database. A gigabyte figure with no path beside it is not a reason to delete anything.

## What should a Mac cleaner never delete?

Your documents, photo libraries, mail, keys, phone backups, and macOS itself. For System Data, Apple's own storage guide draws the line. System Data is a leftover row: logs, caches, virtual-memory files, fonts, app support files, plug-ins. [You can't select and delete files in it.](https://support.apple.com/guide/mac-help/change-storage-settings-mchl3d437fbc/mac) You manage your own files in the Finder, or in the app that created them. A cleaner that offers "System Data" as one ticked blob is already past that line, because it cannot tell you which file it means. The map of that row is in [What System Data on a Mac is, and how to clear it](/en/articles/what-system-data-on-your-mac-is-made-of/).

The Trash is a different rule, from Apple's storage article rather than the System Data paragraph. Moving a file there [does not free the space](https://support.apple.com/en-us/102624) until you empty it. Annoying, if you wanted the gigabytes now. It is also why you can put the file back. A tool that deletes directly can claim the space immediately, and then there is nothing to restore.

These stay, even if a scan found them. The list is the one LightMac's removal guard uses. It is checked when the plan is made, and again immediately before anything moves. If the file changed in between, it stays. If the list of open files cannot be read, nothing moves.

| Leave this alone | Why |
| --- | --- |
| Documents, Desktop, Pictures, Music, Movies, Public | These are your files. A cleaner that offers them is aimed at the wrong thing. |
| Photos, Music, TV, and iMovie libraries, wherever they sit | A `.photoslibrary` is the library, even if it is not inside Pictures. |
| Mail, Messages, calendars, contacts, and account data | They live under `~/Library` and look technical. They are the mail and the messages. |
| Keychains, `~/.ssh`, `~/.gnupg`, password stores, `~/.aws`, `~/.kube` | This is how you sign in. Losing it is not a cache rebuild. |
| iPhone and iPad backups | `~/Library/Application Support/MobileSync` is a copy of the phone. |
| iCloud Drive and Cloud Storage | These folders are what macOS is syncing. |
| Browser profiles | History, saved logins, bookmarks. Inside them, only folders that are actually caches (Cache, Code Cache, GPUCache, and the service-worker cache) are fair game. |
| The Trash | Emptying it is a separate decision. A clean does not get to make it. |
| `/System`, `/usr`, `/bin`, `/sbin`, `/etc` | That is macOS. |

Anything outside your home folder, including `/Library` and `/Applications`, is out of a one-click clean as well. The one exception is your own temporary files, which macOS keeps in `/var/folders`. Uninstalling an app is a different job, and it still has to name each leftover.

## Is it safe to delete ~/Library/Caches?

Yes, for an app that is not running. `~/Library/Caches` really is a cache. Apple treats it that way, and an app is supposed to survive losing it. The first launch afterward is slower. That is the whole cost. You traded disk space for a wait. Apple's page on a slow Mac lists a full disk, memory, an app that doesn't fit the machine, apps left running, and Disk Utility. [A cleaner is not on the list.](https://support.apple.com/guide/mac-help/if-your-mac-runs-slowly-mchlp1731/mac)

`~/Library/Application Support` is different. Apps keep databases there. A folder with "Cache" in the name, sitting next to a SQLite file, a Realm file, a KeePass database (`.kdbx`), or a LevelDB table (`.ldb`, which is how a lot of Electron apps store their own data), is not safe to sweep because of the name.

LightMac leaves that folder for you to decide. It is shown. It is not ticked. If the scan cannot read the whole folder, or the folder is too large to finish checking, the same thing happens: it stays unticked. Guessing "probably fine" is how a mail store or a chat history gets called junk.

Disk images and installer packages get the same treatment when they sit outside `~/Library`: `.dmg`, `.pkg`, `.sparsebundle`, `.ipsw`, and the rest. A package can be a download you can fetch again. It can also be the only copy of something you built. The one-click clean does not get to pick.

Two more that people meet on a developer Mac, and that do not belong in that same click. A project folder with uncommitted git changes stays for you to choose. So do local AI models (Ollama, LM Studio, a Hugging Face cache). They are large, they can be downloaded again, and they are still not logs. Old `node_modules` trees are a separate list, with their own button, because a missing lockfile means they may not come back.

## How do I tell whether a Mac cleaner is safe?

Look at one row of its list, before you press the button.

A path you recognize is a start. A reason is the next line: cache that grows back, installer for an app you already have, leftover of an app that is gone. "System junk" and "200 GB of clutter" are not reasons. They are the category Apple already told you not to manage as a category.

Nothing on that list should be ticked for you if losing it would cost real data. Logs, temp files, and caches with nothing to rebuild can be. Files you might still want cannot. LightMac's one-click clean takes unused items, and the app also ticks recently used caches that come back by themselves. Review items are on a second list. You open it. You tick them. The button you already pressed does not include them.

Then look at where the file goes. The Trash, with a way to put it back, is the minimum.

Clearing a real cache gives you disk space back. The app then spends time building that cache again. It does not make the Mac faster. If the machine is slow and the disk is half empty, the cause is one of the checks in [Why is my Mac slow?](/en/articles/a-full-disk-is-only-one-reason-a-mac-is-slow/).

## Sources

- Apple, [Change Storage settings on Mac](https://support.apple.com/guide/mac-help/change-storage-settings-mchl3d437fbc/mac). You can't select and delete files in System Data.
- Apple, [Free up storage space on Mac](https://support.apple.com/en-us/102624). Updated 16 October 2026. The Trash holds the bytes until you empty it.
- Apple, [If your Mac runs slowly](https://support.apple.com/guide/mac-help/if-your-mac-runs-slowly-mchlp1731/mac).
