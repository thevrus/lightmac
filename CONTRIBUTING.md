# Contributing to LightMac

Thanks for helping. LightMac removes files on people's Macs, so one rule comes before all others: **when in doubt, leave the file alone.**

## Get started

```sh
swift package resolve
swift build
swift test
swift format lint --strict --recursive Sources Tests
```

You need Swift 6.4 or later, which comes with Xcode, and macOS 15 or later. Tests build their own small folders and never read your real home folder. `swift run clm scan` does read it, and changes nothing.

## Add a cleaning rule

Rules are text files in `Rules/clmfm`. Copy one that is close to yours. A good pull request says:

1. What makes the files, with a link to the app's own documentation or source.
2. What happens after they are gone, and how they come back.
3. How you checked it, on which macOS version.

Then add a test. If a folder can also hold something people made, the rule must not be one-click.

Please don't edit `Rules/poo` or `Rules/ported`. They are kept as they came.

## Rules for code that removes things

- Things go to the Trash and into the journal, so Undo works. Never `rm`.
- Check again right before the move. A file can change between the scan and the click. Checks that look repeated are there on purpose.
- Never follow a link out of the folder you were given.
- Tests that remove things use a temporary folder and nothing else.
- Changes to what one click may take need a maintainer's review. That decision lives in one file, `Sources/CleanKit/DeepClean.swift`.

## Rules for everything else

- No new network calls and no new usage events without an issue first.
- Write text a person who is not technical understands.
- One change per pull request, with a test that fails without it.
- For anything on screen, add a picture in light and dark.

## Code from other projects

LightMac is GPL-3.0, and so is what you send. If you bring code or rules from elsewhere, say so in the pull request: the license has to fit, and the credit goes in `NOTICE`.
