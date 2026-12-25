---
title: What System Data on a Mac is, and how to clear it
description: "System Data on a Mac is every file that fits no other storage row: caches, logs, app support. The steps to clear what comes back, and what to leave alone."
date: 2026-12-10
updated: 2026-12-22
---

System Data is the Mac storage category for files that fit no other row: logs, caches, virtual-memory files, fonts, plug-ins, and app support files. You can't clear it as one thing. [Apple says you can't select and delete files in it](https://support.apple.com/guide/mac-help/change-storage-settings-mchl3d437fbc/mac), and its size changes with the state of the Mac. What you can do is clear the folders inside it that rebuild themselves, one at a time, and leave the rest.

## What is System Data on a Mac?

[Apple's storage article](https://support.apple.com/en-us/102624) calls System Data, sometimes labeled Other, the space used by Apple and third-party files that do not fit Applications, Documents, Photos, or the other named rows. The category is a measurement. It is not a folder in the Finder with that name.

LightMac's System Data page, under Space, measures the folders below on your Mac. That page removes nothing. Clean picks its own items one by one, each with a path.

| What landed in the row | Who should touch it | Where the detail is |
| --- | --- | --- |
| Caches and logs | You, after you know the app rebuilds them | Below, and the developer page for build folders |
| Purgeable space, local snapshots | Mostly macOS | [Why Mac storage is still full after you delete files](/en/articles/why-mac-storage-numbers-disagree/) |
| iPhone and iPad backups | You, from Finder's backup list, not by folder name | Below |
| Docker, Xcode, simulators, package folders | You, knowing what comes back | [Mac developer files: what you can delete](/en/articles/what-developer-files-on-a-mac-come-back/) |
| Support files of apps you already removed | You, matched by bundle id | [How to uninstall an app on a Mac](/en/articles/what-remains-after-you-delete-a-mac-app/) |
| `/System`, swap, other users' homes | Leave them | Below |

## How do I clear System Data on a Mac?

Clear System Data in this order. Every step except the phone backups in step 4 removes only what comes back by itself:

1. Open System Settings, General, Storage, and write down the System Data figure.
2. Save your work and restart the Mac. A restart drops temporary files.
3. Quit your apps. In Finder, choose Go > Go to Folder, open `~/Library/Caches`, and move the folders named after apps you use to the Trash. Leave any folder whose name starts with `com.apple`.
4. If you back up an iPhone or iPad to this Mac, delete the backups you no longer need from Finder's Manage Backups list. A deleted backup cannot be recovered, so keep the newest one of any phone you still use.
5. If you write code, clear build folders and unused Docker images. Leave Docker volumes and Xcode archives, which do not come back. [Which developer files come back](/en/articles/what-developer-files-on-a-mac-come-back/) lists the wait for each.
6. Empty the Trash once your apps have opened normally. The space does not come back before that.
7. Read the figure again the next day. The recount is not instant.

If the number barely moves, local snapshots or an update are the likely reason, and both are covered below. Do not go looking in `/System`.

## Is it safe to delete caches and logs?

Yes for `~/Library/Caches` and `~/Library/Logs`. No for Application Support. `~/Library/Caches` and `~/Library/Logs` are the ordinary contents of this row. An app is supposed to survive losing a cache. The next launch is slower while it rebuilds. That trade is disk space for a wait, and it does not make the Mac faster. When a slow Mac and a full disk are different problems is in [Why is my Mac slow?](/en/articles/a-full-disk-is-only-one-reason-a-mac-is-slow/).

Application Support is filed in the same vague row and is not a cache. A database in there can be the only copy of your mail, your chats, or a library. Those stay. The list is in [What a Mac cleaner must never delete](/en/articles/what-a-mac-cleaner-must-never-delete/).

## Does the Trash count as System Data?

No. [Apple gives it a row of its own](https://support.apple.com/en-us/102624) in Storage, and its files count as used until you empty it.

Snapshots and purgeable space are harder to read. Local Time Machine snapshots are counted as available storage, and Time Machine deletes them when they age out or when something needs the room. Purgeable space can appear as both used and available. The same bytes, two answers.

None of that is fixed by deleting a folder named System Data, because there isn't one. The separate numbers, and Apple's own way to drop local snapshots, are in [Why Mac storage is still full after you delete files](/en/articles/why-mac-storage-numbers-disagree/).

## How do I delete old iPhone backups on a Mac?

Finder stores backups at `~/Library/Application Support/MobileSync/Backup/`. [Apple's page](https://support.apple.com/en-us/108809), updated 20 October 2026, tells you to open that folder from Go > Go to Folder. Each backup is a directory named with a long identifier, not the name of the phone. That is why you do not pick one in Finder and throw it away.

Connect the device, select it in the Finder sidebar, open General, and click Manage Backups. The list shows the device and the date. Delete, or archive if you want to keep that backup from being replaced. Apple says a deleted backup cannot be recovered. Deleting it does not remove anything from the phone itself.

A backup of a phone you no longer have, and whose data lives on the phone you use now, is the one that is using this row for nothing. The newest backup of a phone you still use is the one you keep, unless iCloud already has a current copy.

## Do Docker, Xcode, and deleted apps count as System Data?

They can. DerivedData, device symbols, simulator runtimes, `node_modules`, and Docker's disk image are large enough to dominate System Data on a developer Mac. They are not one kind of file. Some rebuild on the next compile. Archives, Docker volumes, and a project with no lockfile do not. That split is [Mac developer files: what you can delete](/en/articles/what-developer-files-on-a-mac-come-back/).

Support files, login helpers, and a Homebrew record can sit here after the app itself is in the Trash. Match them by bundle id, and leave a folder another installed app still uses. That check is [How to uninstall an app on a Mac](/en/articles/what-remains-after-you-delete-a-mac-app/).

## What should I not delete from System Data?

Leave `/System`, swap, and the sleep image. `/System` is macOS. Swap and the sleep image are the virtual-memory files Apple includes in this category. They exist because the Mac is running. Removing them is not a cleanup, and a cleaner that offers them is aimed at the wrong thing.

Other users' home folders are their files. Fonts you installed on purpose are yours. A plug-in that an app you still use loads at launch is that app's, even though the storage bar filed it under System Data.

## Why did System Data grow after a macOS update?

People report System Data jumping right after an update, in Apple Community threads such as [700 GB after the Tahoe 26.2 upgrade](https://discussions.apple.com/thread/256239409) and [150 GB](https://discussions.apple.com/thread/256265577). Two things Apple documents happen at that moment. Time Machine [takes a local snapshot before a macOS update](https://support.apple.com/en-us/102154), and it sits on the disk until Time Machine removes it. Spotlight [indexes again after a software update](https://support.apple.com/en-us/102321), which on a lot of data can take hours or days. Apple does not say either one accounts for a jump that size.

Give the Mac a day on power and read the bar again. If it is still large, `tmutil listlocalsnapshots /` shows whether snapshots are there. It only reads. Apple's steps to drop them are in [Why Mac storage is still full after you delete files](/en/articles/why-mac-storage-numbers-disagree/).

## Why does System Data change when I deleted nothing?

Apple says the category varies with the current state of the Mac. A restart drops temporary files. [Starting in safe mode](https://support.apple.com/en-us/102624) clears some system caches, which are created again as you work. Snapshots age out on their own. The bar can shrink with no cleaner involved, and it can grow again the same day because an app rebuilt a cache or Time Machine took another snapshot.

If the number is large, open the row that matches the table. Change that one thing. Read the bar again after it has had time to recount. The recount is not instant, and a second pass at "System Data" as a single button will not make it so.

## Sources

- Apple, [Change Storage settings on Mac](https://support.apple.com/guide/mac-help/change-storage-settings-mchl3d437fbc/mac). You can't select and delete files in System Data. It includes logs, caches, VM files, fonts, app support, and plug-ins, and it changes with the state of the Mac.
- Apple, [Free up storage space on Mac](https://support.apple.com/en-us/102624). Updated 16 October 2026. System Data (or Other) is everything that does not belong to a more specific category. Safe mode clears some system caches.
- Apple, [About Time Machine local snapshots](https://support.apple.com/en-us/102154). Updated 6 July 2026. A snapshot is taken before a macOS update.
- Apple, [About Spotlight indexing](https://support.apple.com/en-us/102321). Updated 25 August 2026. Indexing runs again after a software update.
- Apple Community, [System Data 700GB after Tahoe 26.2 upgrade](https://discussions.apple.com/thread/256239409) and [How to fix System Data taking up 150GB?](https://discussions.apple.com/thread/256265577). Individual reports, not a survey.
- Apple, [Locate and manage backups of your iPhone, iPad, and iPod touch](https://support.apple.com/en-us/108809). Updated 20 October 2026. The MobileSync path, and deleting a backup from Finder. A deleted backup cannot be recovered.
