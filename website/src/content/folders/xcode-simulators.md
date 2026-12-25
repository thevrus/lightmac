---
title: "Can I delete Xcode simulators? Devices vs runtimes, safely"
description: Yes, but two different things hide under one name. Devices hold your test apps and data. Runtimes are the large OS images, and Xcode can download them again.
date: 2026-12-18
path: ~/Library/Developer/CoreSimulator
safe: Mostly. A runtime is a download you can get again. A device holds apps and data you put on it, and those do not come back.
comesBack: A runtime downloads again from Xcode. A deleted device can be made again, empty. Its apps and data are gone.
lightmac: One-click Clean takes only a simulator whose runtime was removed, since it can no longer start. Every other simulator waits for you.
measured: 23 GB in CoreSimulator/Devices across 6 simulators on 2 runtimes (iOS 26.5 and iOS 27.0); the largest simulator is 6.07 GB and the smallest 2.35 GB, on Xcode 27.3 (December 2026)
---

Yes, you can delete simulators, but "simulator" means two things, and they behave differently. A runtime is the operating system image, and Xcode downloads it again whenever you ask. A device is one simulated phone with its own apps and data. Deleting a device is closer to wiping a phone than clearing a cache.

## What is the difference between a simulator device and a runtime?

A runtime is the iOS (or watchOS, tvOS, visionOS) system itself. A device is a model, such as an iPhone, set up to run on one runtime.

| | Device | Runtime |
| --- | --- | --- |
| What it is | One simulated phone, with its apps, settings and files | The OS image the device boots |
| Where | `~/Library/Developer/CoreSimulator/Devices`, one folder per device | Managed by Xcode, not inside that folder |
| Lost if deleted | Your test apps and their data | Nothing in the runtime. Devices built on it stop booting until you reinstall it, and LightMac's Clean then takes them |
| Remove with | Device Hub, or `simctl delete` | Xcode > Settings > Components, or `simctl runtime delete` |

On one of our Macs the Devices folder was 23 GB across 6 simulators on 2 runtimes. The largest simulator was 6.07 GB and the smallest 2.35 GB. `xcrun simctl runtime list` showed the two runtimes as separate disk images, so that 23 GB did not include them.

## How do I delete unused runtimes?

In Xcode, choose Xcode > Settings and click Components. [Apple's documentation](https://developer.apple.com/documentation/xcode/downloading-and-installing-additional-xcode-components) says Xcode shows each installed component with the storage you can recover. Under Other Installed Platforms, click the information button next to a runtime and click Delete. To get one back, use the Get button, or Add Platforms for an older release.

From Terminal, list first. Listing only reads:

```
xcrun simctl runtime list
```

`xcrun simctl runtime help` shows the delete options: a specific runtime, `--notUsedSinceDays <days>`, `--unusable`, or `--outdated`. It also has `--dry-run`, which prints what would be deleted and deletes nothing. Run that first.

## What does simctl delete unavailable do?

It deletes simulator devices that the current Xcode cannot run. `xcrun simctl help delete` describes it as deleting "devices that are not supported by the current Xcode SDK". After you remove a runtime, the devices that were built on it stay behind with no way to boot, and this command clears them.

```
xcrun simctl list devices
xcrun simctl delete unavailable
```

The first command shows which devices are marked unavailable. The same help text lists two other forms. `unused-default` removes default devices that were never used, and `all` removes every device. A device deleted this way is gone. Its apps and data do not come back.

## Is it safe to delete a simulator device?

It is safe for your Mac and for your source code. Nothing in a device is source. What you lose is whatever you set up on it: a signed-in test account, a database filled by hand, a seeded app state. If you rebuild that from a script, deleting costs nothing. If you do not, keep the device.

You can always make a new one. Device Hub, which Apple documents under [Managing your simulated and physical devices](https://developer.apple.com/documentation/xcode/managing-your-simulated-and-physical-devices-in-device-hub), creates a simulator for any installed runtime, or `xcrun simctl create <name> <device type> [<runtime>]` does the same. The new device starts empty.

Do not drag the CoreSimulator folder to the Trash by hand. Xcode and `simctl` keep a list of devices, and a folder removed behind their back leaves entries that point at nothing.

## What LightMac does with simulators

LightMac treats a simulator device as cold, and its one-click Clean takes one only when its runtime has been removed, so it can no longer start. Every other device waits for you to choose, because it may hold apps and data you want. A device that LightMac removes goes to the Trash, and Undo puts it back.

Smaller simulator files are plain cache. Each device's `data/tmp` folder and `~/Library/Logs/CoreSimulator` are junk. `CoreSimulator/Caches`, the playground simulators in `~/Library/Developer/XCPGDevices` and the SwiftUI preview simulators in `~/Library/Developer/Xcode/UserData/Previews` are caches the app's Clean takes, recently used ones included. The `clm` command waits until they have been unused for 3 days. A simulator of that runtime rebuilds its cache the next time it boots. The full list is on [What LightMac cleans](/en/safety/).

The neighbouring Xcode folders follow different rules. [DerivedData](/en/folders/xcode-deriveddata/) is build output that returns on the next build, and [device support](/en/folders/xcode-device-support/) returns when a device with that OS version connects. For how long each wait is, see [Mac developer files: what you can delete](/en/articles/what-developer-files-on-a-mac-come-back/).

## Sources

- Apple, [Downloading and installing additional Xcode components](https://developer.apple.com/documentation/xcode/downloading-and-installing-additional-xcode-components). Components settings, the recoverable storage figure, and deleting a runtime.
- Apple, [Managing your simulated and physical devices in Device Hub](https://developer.apple.com/documentation/xcode/managing-your-simulated-and-physical-devices-in-device-hub). Adding and removing simulators.
- `xcrun simctl help delete`, `xcrun simctl runtime help` and `xcrun simctl help create`, run with Xcode 27.3 on macOS. The delete and runtime options quoted above.
