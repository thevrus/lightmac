---
title: "Can I delete iOS DeviceSupport in Xcode? What it holds"
description: Yes. The DeviceSupport folders are copies of symbols from devices you plugged in. Xcode copies them again, slowly, the next time that OS version connects.
date: 2026-12-18
path: ~/Library/Developer/Xcode/iOS DeviceSupport
safe: Yes. It holds symbol files for devices you connected, not your projects or your archives.
comesBack: Yes, copied from the device again the next time one with that OS version connects. The first connection after that is slower.
lightmac: One-click Clean keeps the newest OS version per platform and takes older ones after 60 days unused.
---

Yes, you can delete `~/Library/Developer/Xcode/iOS DeviceSupport`. It is a cache of debug symbols for the operating systems of devices you have connected to Xcode. Nothing of yours is in it. If you connect a device with that OS version again, the symbols are copied again, and that first connection is slow.

Apple does not document this folder, so this page says only what the folder is for and what LightMac observed. It does not promise internals.

## What is in iOS DeviceSupport?

One folder per OS version of a device you connected, plus siblings for the other platforms. Each holds symbols for that OS, which Xcode uses when you debug an app on the device. Your app calls system code that is not in your project, and those symbols describe it.

| Folder | Platform |
| --- | --- |
| `~/Library/Developer/Xcode/iOS DeviceSupport` | iPhone and iPad |
| `~/Library/Developer/Xcode/watchOS DeviceSupport` | Apple Watch |
| `~/Library/Developer/Xcode/tvOS DeviceSupport` | Apple TV |
| `~/Library/Developer/Xcode/visionOS DeviceSupport` | Apple Vision Pro |
| `~/Library/Developer/Xcode/macOS DeviceSupport` | Other Macs you debug on |

You will not see all four on every Mac. A folder exists only for a platform you connected a device from. On one of our Macs none of them existed at all, because no physical device had been plugged in.

## Is it safe to delete DeviceSupport?

Yes. These files are copies, and the device is the original. If an OS version is old and you have no device that runs it, you may never need the folder again. If you do, Xcode fetches it again. The usual cost is a wait while Xcode prepares the device for debugging.

Quit Xcode before you clear the folder by hand. That avoids Xcode writing into a folder you are removing.

## How much space can I get back?

It holds a folder for each OS version you connected, so a phone updated through several releases can leave several. Check how big yours is before you decide:

```
du -sh ~/Library/Developer/Xcode/*DeviceSupport
```

That command only reads. The folders for versions you no longer have a device for are the ones worth removing. The newest version is the one you are most likely to need on your next connection.

## What LightMac does with DeviceSupport

LightMac keeps the newest OS version in each platform folder and leaves it alone. Older versions go in the one-click Clean once they have sat unused for 60 days. Their symbol caches go after 3 days. Everything removed goes to the Trash, and Undo puts it back.

That rule keeps the folder you will probably use and clears the ones you moved past. The list of what Clean may take is on [What LightMac cleans](/en/safety/).

## Is DeviceSupport the same as simulators or archives?

No. DeviceSupport is for physical devices. [Simulators](/en/folders/xcode-simulators/) are a separate folder, and a simulator device holds apps and data that do not come back. [Archives](/en/folders/xcode-archives/) are builds you shipped, and Apple tells you to keep them. Of the three, DeviceSupport is the one that comes back by itself.

How long each developer folder takes to return is in [Mac developer files: what you can delete](/en/articles/what-developer-files-on-a-mac-come-back/).

## Sources

- Apple, [Building your app to include debugging information](https://developer.apple.com/documentation/xcode/building-your-app-to-include-debugging-information). What debug symbols are and why debugging needs them.
- Apple, [Managing your simulated and physical devices in Device Hub](https://developer.apple.com/documentation/xcode/managing-your-simulated-and-physical-devices-in-device-hub). Pairing physical devices with Xcode.
- Apple publishes no page for the DeviceSupport folders themselves. The folder names and the per-platform siblings come from checking our own Macs and LightMac's rules.
