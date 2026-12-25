---
title: Why is my Mac slow? A full disk is only one reason
description: A slow Mac has a list of causes, and a cleaner is not on it. How to tell a full disk from memory pressure, login items, Spotlight, and a virtual machine.
date: 2026-12-10
updated: 2026-12-22
---

Apple names five reasons a Mac runs slowly: too little space on the startup disk, an app that needs more memory, an app that does not fit this Mac, apps left open, or a problem with the disk. Running a cleaner is not one of its fixes. Clearing a cache returns disk space. The app rebuilds the cache the next time it opens.

## How do I find out why my Mac is slow?

Do one thing you can repeat: open the same project, switch the same apps, load the same file. Then match what you see.

| What you notice | Look here | What Apple says to do |
| --- | --- | --- |
| Storage is nearly full, and saving or installing stalls | System Settings, General, Storage | Move files to another disk, or delete files you no longer need |
| Switching apps stutters, and the Memory graph is yellow or red | Activity Monitor, Memory | Quit an app you are not using. Red means the Mac needs more RAM |
| The first minute after login is the slow part | Login Items & Extensions | Turn off items you do not want. Hold Shift once to log in without them |
| Spotlight says Indexing, and the fans or the disk stay busy | The Spotlight window (Command-Space) | Leave it. On a large disk this can take hours, or days |
| One program is busy, and Docker or another virtual machine is open | Activity Monitor, CPU | Quit that program when you are finished with it |

The rows below are those checks, with the part a cleaner cannot see.

## Does a full disk slow down a Mac?

Yes, when the startup disk is nearly full. [Apple puts the startup disk first.](https://support.apple.com/guide/mac-help/if-your-mac-runs-slowly-mchlp1731/mac) If it does not have enough free space, move files elsewhere and delete what you no longer need. Storage settings can also offer to keep files in iCloud and to point at large files. Apple does not publish a percentage that counts as "enough." A 256 GB disk and a 2 TB disk are not the same problem at the same percent full.

This is the one place space and speed meet. [Swap is startup-disk space](https://support.apple.com/guide/activity-monitor/view-memory-usage-actmntr1004/mac) used to move data out of RAM and back. A Mac that is both low on memory and low on disk space has nowhere to put that data. Making room then does speed the machine up, because the constraint was the disk.

Empty the Trash if you are counting on those bytes. Until you do, [they are still used.](https://support.apple.com/en-us/102624) If most of the disk is filed under System Data, start with [how to clear System Data](/en/articles/what-system-data-on-your-mac-is-made-of/). What not to delete while you make that room is in [What a Mac cleaner must never delete](/en/articles/what-a-mac-cleaner-must-never-delete/).

## Does freeing RAM make a Mac faster?

No. Apple says free memory does not, by itself, make a Mac faster. Open Activity Monitor, click Memory, and read the graph at the bottom before any other figure. [Apple's reading:](https://support.apple.com/guide/activity-monitor/check-if-your-mac-needs-more-ram-actmntr34865/mac)

- Green: the Mac is using its RAM efficiently.
- Yellow: it might eventually need more RAM.
- Red: it needs more RAM.

The same guide says free or unused memory does not, by itself, make the computer faster. macOS gets its performance by using the memory it has. Cached Files are files kept in otherwise unused memory so that reopening an app is quicker. They stay until something overwrites them.

A utility that "frees RAM" is throwing those cached files away. The number goes up. The next launch pays the cost Apple was trying to avoid. Quit the app that is actually large. If pressure stays red for the work you do every day, the Mac needs more memory, or less work at once. On Apple silicon you generally cannot add RAM later. Apple's page says to hold Option, open System Information, click Memory, and read Upgradeable Memory.

LightMac's Status page reads the same pressure signal from macOS. When it rises, the page names the app holding the most memory. It does not empty memory for you.

## Why is my Mac slow right after login?

A Mac that is slow for the first minute, then fine, is often still opening what you asked it to open. Login items are apps, documents, folders, and servers. App Background Activity is the list of apps allowed to work while they are not open: checking for updates, syncing.

Both lists are in System Settings, General, [Login Items & Extensions.](https://support.apple.com/guide/mac-help/change-login-items-extensions-settings-mtusr003/mac) Remove a login item by selecting it and clicking the remove button. To test a login with none of them, [hold Shift](https://support.apple.com/guide/mac-help/open-items-automatically-when-you-log-in-mh15189/mac) while you click Log In, or hold Shift through the startup progress bar if you never see the login window. Release Shift when the desktop appears. That skip is for one login. It does not change the list. Launch agents, daemons, and leftovers of deleted apps are a separate list, in [What opens at startup on a Mac](/en/articles/what-starts-with-your-mac-besides-apple/).

LightMac can show what starts with the Mac, including leftovers of apps you already removed. It can turn off your own launch agents. The rest are still turned off in System Settings.

## Is Spotlight indexing slowing my Mac?

Spotlight builds a private index on the Mac. [Apple's page](https://support.apple.com/en-us/102321), updated 25 August 2026, says indexing runs when you first set the Mac up, after a software update, and as data changes: a new app, new mail, new messages. On a lot of data it can take hours, or days. Later updates are quicker. It finishes sooner when you are not using the Mac, it is on power, and it is on Wi-Fi or Ethernet.

While that is happening, press Command-Space. An indexing line at the top of the Spotlight window means this is the job. Leave it.

A folder that changes all day keeps the index updating, because Apple says the index updates as data changes. Build output and dependency folders are that kind of folder. What comes back, and what does not, is in [Mac developer files: what you can delete](/en/articles/what-developer-files-on-a-mac-come-back/). The slowdown belongs to the work that rewrites them, not to a cache you can throw out.

The first few minutes after login are easy to misread. Howard Oakley logged Spotlight's processes for about 11 minutes after login on a Mac mini M4 Pro running macOS 26.2, on 10 February 2026, and found the busy stretch mostly on the efficiency cores, with the daily XProtect scans and an initial Time Machine backup in the same window. [His notes are here.](https://eclecticlight.co/2026/02/10/in-the-background-spotlight-indexing/) A burst of `mdworker` right after you log in is not, on its own, a broken index.

## Does Docker slow down a Mac?

It can, while its virtual machine is running. Docker Desktop on a Mac runs containers inside a Linux virtual machine. [Its settings](https://docs.docker.com/desktop/settings-and-maintenance/settings/) default that VM to half the Mac's memory. Activity Monitor then shows one process for the whole guest. You do not see the database inside it as its own row.

[Resource Saver](https://docs.docker.com/desktop/use-desktop/resource-saver/) is on by default. After no containers have run for a period (5 minutes unless you changed it), Docker stops the VM. Docker says this cuts host CPU and memory use by 2 GB or more. A moon icon on Docker's status icon means the VM is stopped. Commands that start a container wake it, and the first one takes about 3 to 10 seconds.

If Resource Saver is off, or a container is still running, the VM stays up and the Mac spends that memory whether or not you are looking at Docker. Quit Docker Desktop when the work is done. That is the speed fix. Deleting Docker's disk image is a different, destructive act: [Docker's Mac FAQ](https://docs.docker.com/desktop/troubleshoot-and-support/faqs/macfaqs/) says lowering the disk image's maximum size deletes the image, and with it every container and image. Other tools also report that file's maximum size, not the space it is using. How those storage numbers come apart is in [Why Mac storage is still full after you delete files](/en/articles/why-mac-storage-numbers-disagree/).

## Does cleaning a Mac make it faster?

Only when the disk was too full. A clean returns disk space, when the files were real caches, old logs, or installers you can download again. It returns speed only in the case above, where the startup disk was too full to work. A Mac with a half-empty disk and a red Memory graph does not get faster because a cleaner deleted `~/Library/Caches`. It gets a slower next launch of the apps whose caches you removed.

Find which row in the table matches the Mac in front of you. Change that one thing. Repeat the same task. If nothing changed, that row was the wrong cause.

## Sources

- Apple, [If your Mac runs slowly](https://support.apple.com/guide/mac-help/if-your-mac-runs-slowly-mchlp1731/mac).
- Apple, [View memory usage in Activity Monitor](https://support.apple.com/guide/activity-monitor/view-memory-usage-actmntr1004/mac). Swap, cached files, and the Memory Pressure graph.
- Apple, [Check if your Mac needs more RAM](https://support.apple.com/guide/activity-monitor/check-if-your-mac-needs-more-ram-actmntr34865/mac). Green, yellow, and red, and the note that free memory does not by itself mean a faster Mac.
- Apple, [Free up storage space on Mac](https://support.apple.com/en-us/102624). Updated 16 October 2026.
- Apple, [Login Items & Extensions](https://support.apple.com/guide/mac-help/change-login-items-extensions-settings-mtusr003/mac).
- Apple, [Open items automatically when you log in](https://support.apple.com/guide/mac-help/open-items-automatically-when-you-log-in-mh15189/mac). The Shift-key skip.
- Apple, [About Spotlight indexing](https://support.apple.com/en-us/102321). Updated 25 August 2026.
- Howard Oakley, [In the background: Spotlight indexing](https://eclecticlight.co/2026/02/10/in-the-background-spotlight-indexing/), 10 February 2026.
- Docker Docs, [Change your Docker Desktop settings](https://docs.docker.com/desktop/settings-and-maintenance/settings/). Memory limit defaults to half the host's memory.
- Docker Docs, [Resource Saver mode](https://docs.docker.com/desktop/use-desktop/resource-saver/).
- Docker Docs, [FAQs for Docker Desktop for Mac](https://docs.docker.com/desktop/troubleshoot-and-support/faqs/macfaqs/). The disk image, and what lowering its maximum size deletes.
