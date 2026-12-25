---
title: How to uninstall an app on a Mac, and what stays behind
description: To uninstall a Mac app completely, run its uninstaller or drag it to the Trash, then check ~/Library by bundle id. The steps, the folders, the wrong matches.
date: 2026-12-10
updated: 2026-12-24
---

To uninstall an app on a Mac, quit it and run its own uninstaller, or drag it to the Trash if it has none. [Apple says](https://support.apple.com/en-us/102610) the uninstaller is better, because it can also remove login items and files stored elsewhere. Dragging removes only the app: preferences, support files, and sometimes a package-manager record stay behind. A folder that only shares the app's name may belong to a different app.

## How do I completely uninstall an app on a Mac?

1. Read the app's bundle id while it is still installed. In Terminal, `mdls -name kMDItemCFBundleIdentifier /Applications/Spotify.app` prints it. That command only reads.
2. Quit the app.
3. If it came with an uninstaller, run that and skip to step 6.
4. Otherwise drag the app to the Trash.
5. In Finder, choose Go > Go to Folder, open `~/Library`, and look through the folders in the table below. Move only what carries that bundle id to the Trash.
6. Open the other apps you use. If they all start, empty the Trash.

Step 6 is the one people skip. Until the Trash is empty, a wrong match can still go back.

## Does dragging an app to the Trash uninstall it?

It removes the app and leaves its other files. If the app shipped an Uninstaller, or an uninstall command inside the app, [Apple's page](https://support.apple.com/en-us/102610) (updated 8 June 2026) says to use that. It is the path that knows about login items, extensions, and data kept outside the app.

If there is no uninstaller, drag the app to the Trash, or choose File > Move to Trash. That removes the app. It does not remove documents you made with it, and it does not cancel a subscription you bought inside it. The disk space comes back when you empty the Trash, which is a separate step. You can still put the app back until then.

Apps macOS needs, including Mail, Music, and the others Apple lists, cannot be removed this way. Neither can anything in the System folder.

## Where do Mac apps leave files?

macOS expects an app to keep its working files outside the app itself, under `~/Library`. After the app is gone, those folders are still there:

| Folder | What is usually in it | Before you remove it |
| --- | --- | --- |
| `Caches` | Files the app can rebuild | Reasonable once you are sure you will not reinstall tomorrow |
| `Preferences` | A `.plist` named with the app's bundle id | Your settings. Gone means the next install starts clean |
| `Application Support` | Databases, downloads, and sometimes the only copy of your work | Open it. Do not remove the folder because the name looks right |
| `Containers` | A sandboxed app's private files | Match the bundle id, not a short name |
| `Group Containers` | Files shared by several apps from one developer | Leave it if you still use any of those apps |
| `LaunchAgents` | A helper that can still start at login | The app is gone. The helper may not be |
| `Logs`, Saved Application State | Small diagnostic files and window positions | Low stakes. Still name the file before it moves |

The bundle id is the reliable name. Spotify's is `com.spotify.client`, not "Spotify." A search for the short name will also find folders that merely contain those letters.

## Why do uninstallers remove files from other apps?

Because macOS does not keep a list of which files belong to which app. Matchers compare names and bundle ids, and that comparison fails in ordinary ways.

In a [thread from 18 December 2025](https://www.reddit.com/r/macapps/comments/1ppyx7u/which_app_uninstaller_removes_the_most_files/) about which uninstaller removes the most, someone wrote that removing Zed, the editor, had also picked up files for Zen, the browser. The names differ by one letter. More matches means more chances to take a neighbor.

LightMac keeps a confidence on each leftover and holds a file back when another installed app still uses it. A shared file is shown. It is not ticked. A group container that a second app from the same developer still needs is that kind of file.

## Why does Homebrew still list an app I deleted?

If you installed the app with Homebrew, dragging it to the Trash leaves Homebrew's own record, usually under `Caskroom`. While that folder remains, `brew list --cask` still shows the app, and a link in the bin directory can point at a file that is no longer there.

That record belongs in the Trash with the app only when it is this app's alone. If the cask also installed an app you still use, the record stays. LightMac follows that split. It offers the Caskroom folder when the receipt, the links, and the app path all name this app and nothing else, and it holds the folder back when a sibling app is still installed. It does not run `brew uninstall --zap`. That command deletes for good, past the Trash, and past files held back because another app still needed them.

`brew list --cask` only reads. It is the check, not the cleanup.

## How do I know a leftover file is safe to delete?

Ask four questions about it, in order.

The path names this app's bundle id, or a folder that is clearly only its. A short name, or `Contents`, is not enough.

No other installed app uses the folder. Group containers and a second app from the same installer fail this one.

The file is not your work wearing the app's name. A database inside Application Support can be the only copy of a library. That case is covered in [What a Mac cleaner must never delete](/en/articles/what-a-mac-cleaner-must-never-delete/).

It goes to the Trash, not straight off the disk. You empty the Trash later, after the other apps have launched.

Login items left behind are the same leftovers in another list. How to see what still starts with the Mac is in [What opens at startup on a Mac](/en/articles/what-starts-with-your-mac-besides-apple/).

## Sources

- Apple, [Delete or uninstall apps on Mac](https://support.apple.com/en-us/102610). Updated 8 June 2026. Use the app's own uninstaller when it has one. Dragging to the Trash does not remove documents you created, or cancel a subscription.
- r/macapps, [which uninstaller removes the most files, 18 December 2025](https://www.reddit.com/r/macapps/comments/1ppyx7u/which_app_uninstaller_removes_the_most_files/). Removing Zed also picked up Zen.
