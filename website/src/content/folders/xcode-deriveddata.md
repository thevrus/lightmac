---
title: "Can I delete Xcode DerivedData? What it holds and what it costs"
description: Yes. ~/Library/Developer/Xcode/DerivedData is build output. Deleting it costs one full build and a new index per project, and nothing of yours is in it.
date: 2026-12-18
path: ~/Library/Developer/Xcode/DerivedData
safe: Yes. It holds build output, indexes and logs. Your source, git history and archives are not in it.
comesBack: Everything except old build and test logs. The next build of each project is a full build, and indexing starts over.
lightmac: The app's Clean takes DerivedData, recent folders too when Xcode is closed. A deleted project's folder goes right away.
measured: 1.6 MB in the default folder, and 1.4 GB of the same kind of output inside one Swift package (December 2026)
---

Yes, you can delete Xcode DerivedData. `~/Library/Developer/Xcode/DerivedData` is where Xcode puts what it builds: compiled products, the code index, build logs and Swift package checkouts. None of it is source. Delete it and the next build of each project starts from scratch. That is the whole cost.

## What is inside DerivedData?

One folder per project, named after the project plus a hash, such as `MyApp-abcdefghijklmnop`. Inside each one:

| Folder | What it holds |
| --- | --- |
| `Build` | Compiled apps, frameworks and intermediate object files |
| `Index.noindex` | The index behind code completion, jump to definition and search |
| `Logs` | Build, test and run logs, the ones in Xcode's Report navigator |
| `SourcePackages` | Checked-out Swift packages and downloaded binary artifacts |

Next to the project folders sit shared caches, such as `ModuleCache.noindex` and `CompilationCache.noindex`. All projects use these, and the next build fills them again.

## Is it safe to delete DerivedData?

Yes. Apart from old build and test logs, nothing there is lost: a build writes it all again. Quit Xcode first if you clear it in Finder. Otherwise Xcode can be writing into the folder you just removed.

Xcode 27 added a Delete Derived Data menu item, which clears the folder for the project you have open. At the [WWDC26 Xcode lab](https://developer.apple.com/videos/play/wwdc2026/8013/), the Xcode team gave two good reasons to use it: you are out of disk, or a build is stuck. They also said that clearing it to fix a failure is usually working around a bug, and that a failure which keeps coming back deserves a bug report.

## How do I delete DerivedData?

Three ways, from the narrowest to the widest:

1. In Xcode 27, use Delete Derived Data for the open project.
2. To see the folder, go to Xcode > Settings > Locations and click the arrow next to the Derived Data path.
3. To clear all of it, quit Xcode and run:

```
rm -rf ~/Library/Developer/Xcode/DerivedData
```

That command skips the Trash. Dragging the folder to the Trash in Finder does the same job and can be undone.

## Why is my DerivedData folder almost empty?

On one of our Macs the default folder held 1.6 MB, which was just two shared caches. The build output was elsewhere. A Swift package built in Terminal put 1.4 GB into its own `.build/out` folder, laid out like DerivedData with `Intermediates.noindex`, `Products` and `ModuleCache.noindex`. `swift build --help` names the reason: the default build engine is now Swift Build, the same engine Xcode uses, and it writes into the package's `.build` folder. A build script that passes `xcodebuild -derivedDataPath <folder>` does the same thing on purpose.

Clearing `~/Library/Developer/Xcode/DerivedData` touches none of those folders. Before you decide your build cache is small, look in your projects for `.build` folders and for folders named `DerivedData`.

## Does deleting DerivedData make Xcode faster?

Not on its own. The first build afterwards is slower, because nothing is cached. Builds after that run at the usual speed. What clearing it can fix is a broken state: stale index results, a build that fails until it starts clean, or previews that refuse to update. If that is not your problem, the only gain is disk space.

## What LightMac does with DerivedData

LightMac reads which project each DerivedData folder belongs to. When the project is gone from disk, nothing will ever rebuild that folder, so it goes in the one-click clean straight away. When the project still exists, the app's Clean leaves a recently used folder alone while Xcode is open. When Xcode is closed it may take a recent project's folder, and the next build is a full one. The `clm` command waits until the folder has been unused for 3 days. Everything LightMac removes goes to the Trash, and Undo puts it back. The full list of what it may clean is on [What LightMac cleans](/en/safety/).

The other large Xcode folders work differently. [Simulators](/en/folders/xcode-simulators/) hold apps and data you put on them. [Device support](/en/folders/xcode-device-support/) comes back only when you plug that device in again, and [archives](/en/folders/xcode-archives/) never come back. How long you wait after deleting each developer folder is in [Mac developer files: what you can delete](/en/articles/what-developer-files-on-a-mac-come-back/).

## Sources

- Apple, [Xcode Tips and Tricks Group Lab](https://developer.apple.com/videos/play/wwdc2026/8013/), WWDC26 session 8013. The Delete Derived Data menu, and when the Xcode team thinks you should use it.
- Apple, `xcodebuild(1)` man page (`man xcodebuild` in Terminal). `-derivedDataPath` sets the folder for derived data.
- Swift, [Swift Build](https://github.com/swiftlang/swift-build), the build engine behind Xcode and, by default, `swift build`. Confirmed with `swift build --help` on Swift 6.4.
