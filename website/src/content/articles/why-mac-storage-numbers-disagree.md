---
title: Why Mac storage is still full after you delete files
description: Your Mac storage is still full because the Trash holds deleted files until you empty it. Purgeable space, snapshots, and Docker.raw can also blur the number.
date: 2026-12-10
updated: 2026-12-22
---

A Mac stays full after you delete files because the Trash still holds them until you empty it. Two other things blur the number. Purgeable space is counted as available and as used. A sparse disk image can look as big as its limit while using much less. If the row that will not shrink is System Data, start with [how to clear System Data](/en/articles/what-system-data-on-your-mac-is-made-of/).

## Why didn't deleting files free any space?

Moving a file to the Trash does not free the disk. [Apple says the space comes back when you empty the Trash.](https://support.apple.com/en-us/102624) Until then Storage is right to keep counting those files, and a clean that stopped at the Trash has not finished the job the number on screen implies.

Look in the Trash before you empty it. The point of that wait is that you can put a file back. LightMac puts what it removes there, so "freed" in the app is space that returns when the Trash is emptied, not when the clean finishes. After 7 days LightMac deletes what Clean moved, unless you turn that off in Settings.

## Why does an installer say the disk is full when Finder shows room?

[Apple splits two words that people treat as one.](https://support.apple.com/guide/mac-help/find-and-delete-files-on-your-mac-syspf5a64aa6/mac) Free space is physically open. Available space is free space plus purgeable caches. The same bytes can be available and used at the same time.

That is why Finder can look roomy while an installer says the disk is full. The installer asked for physically free space. Storage answered with available space, purgeable included. Neither number is a glitch. They are answers to different questions.

You do not clear "purgeable" as a folder. macOS drops it when a download, a copy, or an install needs the room. Chasing it with a cleaner, as if it were a pile of junk with a path, is how people end up deleting something that was never a cache. What not to touch while you are making real room is in [What a Mac cleaner must never delete](/en/articles/what-a-mac-cleaner-must-never-delete/).

## How do I delete Time Machine local snapshots?

Time Machine keeps local snapshots on the Mac so you can restore a file when the backup disk is unplugged. [Apple's page](https://support.apple.com/en-us/102154), updated 6 July 2026, says the startup disk gets a snapshot about once an hour, kept for 24 hours, plus a snapshot of the last successful backup until space is needed, plus one taken before a macOS update.

The same page says your Mac counts snapshot space as available storage. Snapshots are not supposed to block a download, a copy, or an install. Time Machine deletes them as they age, and when something else needs the space. On a disk with plenty of free space, they are allowed to stay.

If you want them gone now, Apple's own steps use no Terminal. Open Time Machine settings (System Settings, General, Time Machine on macOS Ventura and later). Click Options, choose Manually from Backup Frequency, and click Done. Wait a few minutes. Turn the schedule back on. Time Machine still remembers the backup disks.

You can look first. In Disk Utility, choose View, then Show APFS Snapshots, and select the startup volume. The table has a Kind column. A Time Machine snapshot and a system snapshot are not the same row. This article will not give a command that deletes every snapshot on the disk. Listing them is enough to see whether any exist:

```
tmutil listlocalsnapshots /
```

That command only reads.

## Why is Docker.raw so big?

Docker Desktop keeps Linux containers and images in one disk image on the Mac. [Docker's Mac FAQ](https://docs.docker.com/desktop/troubleshoot-and-support/faqs/macfaqs/) says other tools may show that file's maximum size, not the space it is using. Settings, Resources, Advanced shows both figures: the ceiling, and what the image actually consumes.

Finder is often the tool showing the ceiling. A file that looks enormous there can be using a fraction of that. Deleting it in Finder throws away the Linux machine: images, containers, and volumes. Lowering the maximum size does the same thing. Docker says the current image is deleted, and everything in it goes with it.

To see what is actually reclaimable, ask Docker, from a normal Terminal window:

```
docker system df
```

`docker system prune` removes stopped containers, unused networks, dangling images, and build cache. It asks first. It does not remove volumes unless you add a flag that this article will not add, because volumes hold databases and other data you meant to keep. Quitting Docker when you are done with it is the speed question, covered in [Why is my Mac slow?](/en/articles/a-full-disk-is-only-one-reason-a-mac-is-slow/).

## Which Mac storage number should I act on?

| What you are looking at | What it includes | What you can do today |
| --- | --- | --- |
| Storage, after a clean that used the Trash | Files still sitting in the Trash | Open the Trash, check it, empty it |
| Available space, larger than free space | Free space plus purgeable caches and local snapshots | Let macOS give that space up when something needs it |
| One huge file in Finder, a Docker disk image | The image's maximum size, which can be far above the bytes used | Read the actual size in Docker's settings. Prune inside Docker |

If the startup disk is genuinely full, and the Mac is slow because of it, that is a different problem from a number that only looks full. The checks for a slow Mac are in the article linked above.

## Sources

- Apple, [Free up storage space on Mac](https://support.apple.com/en-us/102624). Updated 16 October 2026. The Trash holds the bytes until you empty it.
- Apple, [Find and delete files on your Mac](https://support.apple.com/guide/mac-help/find-and-delete-files-on-your-mac-syspf5a64aa6/mac). Free space and available space.
- Apple, [About Time Machine local snapshots](https://support.apple.com/en-us/102154). Updated 6 July 2026. How long snapshots last, and how Apple says to delete them.
- Apple, [View APFS snapshots in Disk Utility](https://support.apple.com/guide/disk-utility/view-apfs-snapshots-dskuf82354dc/mac).
- Docker Docs, [FAQs for Docker Desktop for Mac](https://docs.docker.com/desktop/troubleshoot-and-support/faqs/macfaqs/). Maximum size versus space consumed, and what lowering the limit deletes.
