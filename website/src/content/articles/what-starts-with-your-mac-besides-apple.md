---
title: What opens at startup on a Mac, and how to stop it
description: Stop apps opening at startup on a Mac in System Settings, then check the launch agents that deleted apps leave behind. Where each kind lives, and what to keep.
date: 2026-12-10
updated: 2026-12-22
---

To stop an app opening at startup on a Mac, open System Settings, General, Login Items & Extensions, select it under Open at Login, and click the remove button. Apple keeps a second list there, for apps allowed to work while they are closed. Launch agents and daemons are a third set, kept as files in three folders. Some of those are leftovers of apps you already deleted. A Mac that is slow only for the first minute is often still opening everything on these lists.

## How do I stop apps from opening at startup on a Mac?

1. Open System Settings, General, [Login Items & Extensions](https://support.apple.com/guide/mac-help/change-login-items-extensions-settings-mtusr003/mac).
2. Under Open at Login, select the app and click the remove button. The app stays installed.
3. Under App Background Activity, switch off an app that should not work while it is closed.
4. Log out and back in, and see whether you miss it.

Open at Login is apps, documents, folders, and servers that open when you log in. App Background Activity is the switch for work an app does while it is not open, such as checking for updates or syncing. Those are different jobs. An app can be absent from Open at Login and still run in the background.

## How do I start a Mac once without login items?

To see the Mac without any of them, once, [hold Shift](https://support.apple.com/guide/mac-help/open-items-automatically-when-you-log-in-mh15189/mac) while you click Log In, or hold Shift through the startup progress bar if you never see the login window. Release Shift when the desktop appears. That login skips the list. It does not change it. If that login is quick and the next one is slow again, the list is the cause. The rest of a slow Mac, when the disk is not the problem, is in [Why is my Mac slow?](/en/articles/a-full-disk-is-only-one-reason-a-mac-is-slow/).

## Why does a deleted app still start at login?

Deleting an app does not always delete the helper it registered. The helper is a small plist. Yours live in `~/Library/LaunchAgents`. Ones for every user live in `/Library/LaunchAgents`. Ones that start with the machine, as the system, live in `/Library/LaunchDaemons`.

A leftover is the case where the program that plist points at is gone, and the app it sat in is not installed. It can still be asked to start. It cannot do the job. Those are the first ones to turn off, then to remove with the rest of that app. How the app's other files survive the Trash is in [How to uninstall an app on a Mac](/en/articles/what-remains-after-you-delete-a-mac-app/).

Some plists start again whenever they stop (`KeepAlive`), or on a timer, or when a file changes. Those cost more than an item that runs once at login and exits. The record says which. Read it before you decide the item is idle.

## Where each kind of startup item lives

| Startup item | Where it is | How to turn it off |
| --- | --- | --- |
| Open at Login | System Settings, Login Items & Extensions | Select it and click the remove button |
| App Background Activity | The same screen | The switch beside the app |
| Launch agent, for you | `~/Library/LaunchAgents` | The app's own settings, or its background switch |
| Launch agent, for every user | `/Library/LaunchAgents` | The same. Changing the file needs an administrator |
| Launch daemon, runs as the system | `/Library/LaunchDaemons` | The same. Changing the file needs an administrator |
| macOS's own | `/System/Library` | Leave it |

## What LightMac lists, and what it leaves to System Settings

LightMac's Startup page, under Tools, reads the three folders above and skips anything Apple's own. `/System/Library` is never read. The list is grouped by app, leftovers first. Each row says what it is, when it runs, and the path of the record.

It can turn off your own launch agents, the ones in `~/Library/LaunchAgents`, and turn them on again. No file moves. When the app behind an agent is gone, it can move that leftover file to the Trash after you confirm, with Undo. It never does either one by itself. For everything else, a button opens Login Items in System Settings.

macOS's own Login Items list asks for an admin password to read. LightMac never asks for that password, so that list is named as not read, and you use System Settings for it. Records the file permissions keep closed are named too, and left alone.

## Which startup items should I leave on?

Leave on Apple's own items and any helper whose app you still use. Apple's own items are not on LightMac's list, and they are not the thing to experiment with. A helper whose app you still use, and whose job you recognize (a sync, a menu bar tool you open every day), stays. Turn off one item you do not recognize, log out and back in, and see whether you miss it. Then the next. A pile of switches flipped at once leaves you unable to tell which one the Mac needed.

If the program is already gone, turning the item off does not delete the plist. Removing that file belongs with the rest of the uninstalled app, and it goes to the Trash, not straight off the disk.

## Sources

- Apple, [Login Items & Extensions](https://support.apple.com/guide/mac-help/change-login-items-extensions-settings-mtusr003/mac). Open at Login, and App Background Activity.
- Apple, [Open items automatically when you log in](https://support.apple.com/guide/mac-help/open-items-automatically-when-you-log-in-mh15189/mac). The Shift-key skip lasts for one login.
