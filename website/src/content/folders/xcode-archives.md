---
title: "Can I delete Xcode Archives? Why Apple says keep shipped builds"
description: Only if the build is not on the App Store or TestFlight. Apple says to keep the archive of every build you distribute, because crash reports need its dSYM.
date: 2026-12-18
path: ~/Library/Developer/Xcode/Archives
safe: Only for builds you never shipped. Apple says to retain the archive of every build you distribute.
comesBack: No. An archive is a build you made once. Rebuilding the same source later does not give the same dSYM.
lightmac: Review only, never one-click. LightMac lists archives, and also .xcarchive files inside projects, for you to decide.
---

Only if you never shipped that build. `~/Library/Developer/Xcode/Archives` holds the archives you made with Product > Archive, and Apple's instruction in the Xcode documentation is blunt: "You must retain the Xcode archive for each build of your app you distribute." Unlike most developer folders, nothing makes an archive again.

## What is in an Xcode archive?

An archive is a build of your app with its debugging information, stored as an `.xcarchive` bundle. Apple's [Creating an archive of your app](https://developer.apple.com/documentation/xcode/creating-an-archive-of-your-app) says that when you distribute, Xcode repackages the archive's contents for the method you pick. When you archive, [Xcode gathers all binaries and `dSYM` files](https://developer.apple.com/documentation/xcode/building-your-app-to-include-debugging-information) for your app and stores them inside it.

You see them in the Archives organizer: Window > Organizer, pick your app, and click Archives under Products. The files sit under the path above, so Finder shows them too.

## Why does Apple say to keep archives?

For crash reports. A binary and its `dSYM` file are tied together by a build UUID, and the two are compatible only when the UUIDs are identical. Build the same source again with a different Xcode version or build settings and the UUIDs do not match. Apple's page says to keep "the `dSYM` files for the specific builds you distribute".

Without the matching dSYM, a crash report is a list of hexadecimal addresses. Xcode adds symbol names to crash reports when the correct dSYM files are on the Mac. Apple also says that without the archive, "you might not be able to diagnose an issue from crash reports."

## Which archives are safe to delete?

| Archive | Safe to delete? |
| --- | --- |
| A build you never uploaded or exported | Usually yes |
| A build in TestFlight or on the App Store | Keep, unless you saved its dSYMs elsewhere |
| The latest build of each shipped version | Keep |
| A build from a version nobody can still run | Your call |

If you uploaded symbols with a build, App Store Connect can add symbol names to the crash reports it delivers to the Crashes organizer. You can also select an archive in the Archives organizer and download debug symbols into it, per [Apple's Xcode help](https://help.apple.com/xcode/mac/current/en.lproj/devef5928039.html), which helps if the archive you still have is missing them.

Check a dSYM against a binary before you throw the archive away:

```
dwarfdump --uuid MyApp.app.dSYM
dwarfdump --uuid MyApp.app/MyApp
```

Matching UUIDs mean the pair belongs together.

## Does deleting an archive free much space?

It depends on the app. Each archive carries a full build and its symbols, so the folder grows with every version you ship. Check it before you decide, since the command only reads:

```
du -sh ~/Library/Developer/Xcode/Archives
```

We had no Archives folder on the Mac we measured, so this page gives no size.

## What LightMac does with archives

LightMac never takes an archive in one click. Archives are in the review tier: listed so you can see them, and removed only when you choose. That covers `~/Library/Developer/Xcode/Archives` and any `.xcarchive` inside a project. Anything you remove goes to the Trash, and Undo puts it back, but an archive you emptied from the Trash is not coming back. What Clean may take is listed on [What LightMac cleans](/en/safety/).

Other Xcode folders are safer to clear. [DerivedData](/en/folders/xcode-deriveddata/) is rebuilt by the next compile, and [device support](/en/folders/xcode-device-support/) is copied again when a device connects. How long each wait is: [Mac developer files: what you can delete](/en/articles/what-developer-files-on-a-mac-come-back/).

## Sources

- Apple, [Building your app to include debugging information](https://developer.apple.com/documentation/xcode/building-your-app-to-include-debugging-information). Build UUIDs, keeping dSYM files, and the instruction to retain each distributed archive.
- Apple, [Creating an archive of your app](https://developer.apple.com/documentation/xcode/creating-an-archive-of-your-app). What an archive is and the Archives organizer.
- Apple, [Diagnosing issues using crash reports and device logs](https://developer.apple.com/documentation/xcode/diagnosing-issues-using-crash-reports-and-device-logs). Retain the archive before distributing.
- Apple, [Download debug symbols](https://help.apple.com/xcode/mac/current/en.lproj/devef5928039.html). Xcode inserts dSYM files into the selected archive.
