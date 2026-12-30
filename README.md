<div align="center">
  <img src="website/public/icon-512.png" width="112" alt="LightMac app icon">
  <h1>LightMac</h1>
  <p><strong>The Mac cleaner that shows its work.</strong><br>
  100% free, 100% open source, and a week to undo every clean.</p>
</div>

**[Download LightMac](https://github.com/thevrus/lightmac/releases/latest/download/LightMac.dmg)** for macOS 15 or later. One download for M chips and Intel.

Open it and drag LightMac to Applications. Apple has not notarized this version yet, so macOS stops it the first time: open System Settings, then Privacy & Security, and click **Open Anyway**. A Homebrew cask follows once it is notarized. You can also [build it yourself](CONTRIBUTING.md).

<img src="docs/images/clean.webp" alt="LightMac's Clean page: 57.2 GB can go safely, with one Clean button">

## Why LightMac

A cleaner deletes files on your Mac. You should not have to take its word for it.

**It finds the junk and leaves your files.** We built a test home folder with 63 kinds of junk and 75 traps: things that look like junk and are not, such as a database inside a cache folder or a project with unsaved work.

| Our test, December 30, 2026 | Result |
| --- | --- |
| Kinds of junk found | **55 of 63** |
| Traps taken | **0 of 75** |

It is our own test, so do not trust it blindly: the traps and the scoring are in [`scripts/scorecard`](scripts/scorecard), and you can run it yourself.

**You get a week to change your mind.** Clean moves things to the Trash and writes down where each one came from. Undo puts them back. After 7 days LightMac deletes only what its own Clean moved. Things you put in the Trash yourself stay there. A setting, off by default, empties the whole Trash after each clean; with it on, there is no Undo.

**Some places are off limits.** Your Photos library, mailboxes, Messages, keychains, iCloud Drive, and your Documents, Desktop and Pictures folders are never cleaned, not even if you pick them by hand. One click also leaves projects with uncommitted work, and files an app has open.

**It tells you why.** Every item says what made it and what it takes to get it back. There are more than 750 cleaning rules, in plain text files you can read and fix.

**You can read all of it.** The whole app is here, along with more than 2,000 tests.

## What it does

| | |
| --- | --- |
| **Clean** | One scan, one number, one button. Caches, logs, old build files. |
| **Uninstall** | Removes an app and the files it leaves behind. |
| **Storage** | A map of your biggest folders, duplicate files, and what System Data is made of. |
| **Install and update** | Pick apps from collections and get them in one go, through Homebrew. |
| **Status** | Processor, memory, battery, disk and temperature, with the apps behind the numbers. |
| **Startup** | What opens when your Mac does. |
| **For developers** | Old `node_modules`, Xcode files, simulators, Docker, AI models and AI chat history. |

<img src="docs/images/uninstall.webp" alt="The Uninstall page: a list of installed apps with one picked, 1.4 GB with its files">

<img src="docs/images/status.webp" alt="The Status page: health, processor, graphics, memory, battery, network, temperature and storage">

LightMac speaks English, German, Spanish, French and Japanese.

## In the terminal

The same engine comes as a command, `clm`. Homebrew sets it up with the app.

```sh
clm scan                           # what can go; changes nothing
clm clean                          # shows the plan, then asks
clm undo <id>                      # puts a clean back; the clean prints its id
clm uninstall "App Name" --dry-run # what an app would leave behind
```

Add `--json` to use it in scripts.

### With AI coding agents

`clm trash` takes the place of `rm`, so an agent's mistake can be undone. In places LightMac never touches, such as Documents and Desktop, it moves nothing and the agent has to ask you. `clm guard` stops commands such as `rm -rf` before they run and points the agent to `clm trash`. It works with Claude Code, Codex and Cursor.

```sh
clm guard --agent claude --setup   # prints the lines to add; changes no file
```

## Privacy

LightMac has no account and never sends anything about your files. It goes online to:

- find, install and update apps through Homebrew
- check for its own updates
- test your internet speed, when you press that button
- send anonymous usage counts, such as "a scan finished", only if you turn them on in Settings > Privacy

The counts never include a file, folder or app name. The [full list of events](Sources/ClmApp/Analytics.swift) is in one file.

## What it does not do

It does not scan for viruses, and it does not promise a faster Mac. A nearly full disk is only one reason a Mac gets slow. Status shows you the others.

## Build it yourself

You need Swift 6.4 or later, which comes with Xcode.

```sh
git clone https://github.com/thevrus/lightmac.git
cd lightmac
swift run ClmApp      # the app
swift run clm scan    # the command; reads your home folder, changes nothing
swift test
```

The app is all Swift. `CleanKit` finds things, `CleanExec` moves them to the Trash and back, `Uninstall` matches files to apps, `BrewKit` talks to Homebrew, and `ClmApp` is what you see.

## Help out

Found junk it misses, or something it should never offer? [Open an issue](https://github.com/thevrus/lightmac/issues/new/choose). A new cleaning rule is often ten lines of text: see [CONTRIBUTING.md](CONTRIBUTING.md). For a security problem, see [SECURITY.md](SECURITY.md).

## License

[GPL-3.0](LICENSE). Use it, change it and share it; if you share a changed version, share its source too. The LightMac name, icon and mascot are not part of that license: please give your version its own. Credits are in [NOTICE](NOTICE).
