# Releasing LightMac

Sparkle 2.10.1 checks `https://github.com/thevrus/lightmac/releases/latest/download/appcast.xml` once a day. The user installs with one button, Install and relaunch. The private EdDSA key stays in your login Keychain. Nothing in this folder reads or writes a key file.

The app is universal: one zip and one DMG for Apple silicon and Intel Macs, macOS 15 or later. `make-release.sh` refuses to package a binary that lacks either.

## Once

1. Download [Sparkle 2.10.1](https://github.com/sparkle-project/Sparkle/releases/download/2.10.1/Sparkle-2.10.1.tar.xz) and unpack it. The tools are in `bin/`. You can set `SPARKLE_BIN` to that directory.

2. Run `bin/generate_keys` once, on your Mac. It writes the private key into the login Keychain (account `ed25519`) and prints the public key. Leave the private key there. Do not pass `-x` (that exports the private key to a file) and do not commit a key file.

3. The public key is in `scripts/release/Info.plist` under `SUPublicEDKey`. To try another key for one build, pass it as `SU_PUBLIC_ED_KEY` (the base64 string itself, not a path).

4. Make the GitHub repo public, or otherwise make the release files public. The repo is private now, and Sparkle on someone else's Mac cannot download a private release. The feed URL is fixed to that GitHub address over HTTPS.

## Each version

```bash
scripts/release/make-release.sh 1.0.0
SPARKLE_BIN=/path/to/Sparkle/bin scripts/release/appcast.sh dist/LightMac-1.0.0.zip notes.md
```

`make-release.sh` builds a release binary, wraps it as `dist/LightMac.app`, adds the license files and the icon, writes the Info.plist, ad-hoc signs it, and zips with `ditto -c -k --sequesterRsrc --keepParent`. It then packs the same app into `dist/LightMac-<version>.dmg`: a Finder window on the home hero's sky and clouds (the hero's gradient stops deepened, the cloud banks from `website/public/sky/`, drawn by `dmg/make-background-clouds.py`), with a frosted-glass panel behind the app and behind the Applications shortcut and one thin arrow between them, so a first install is one drag. The zip stays the Sparkle artifact; upload the DMG to the release as the download for people, and never feed it to `appcast.sh`. The DMG step needs a logged-in session (Finder saves the layout through AppleScript); if it cannot run, the script warns and the zip still stands alone. To restyle the DMG background, edit `dmg/make-background-clouds.py`, re-run it, and keep its window-size and icon-centre constants in step with `dmg/make-dmg.sh`. The sky stays pale because Finder draws icon labels black in both appearances (checked on screen). `dmg/make-background.swift` still draws the former path-field background if it is ever wanted back.

The rules, baseline and catalog live in `Contents/Resources`, with links beside the executable, where the app looks for them. Do not copy them into `Contents/MacOS`: their signatures would sit in extended attributes, and some unzip tools drop those.

The script also copies the license of every Swift package in the binary into `Contents/Resources/ThirdPartyLicenses`, and stops if one is missing or if the binary contains your home folder's path.

The icon is `AppIcon.icon`, an Icon Composer document. To change it, replace that one document. Its picture is rendered by `design/mascot/export.sh`, which also writes the website's icons and fur ball. `make-icon.sh` compiles it during the build and needs Xcode 26 or later.

Ad-hoc is temporary. Developer ID signing and notarization are not done yet. Do not turn on the hardened runtime for an ad-hoc build: library validation will refuse to load Sparkle. A Developer ID signature of the app and of `Sparkle.framework` is the step that replaces `--sign -`.

`appcast.sh` copies the zip into `dist/updates/` (leave older zips there so delta updates can be built), runs `sign_update` and `generate_appcast --embed-release-notes`, and lets those tools read the Keychain. It never passes `--ed-key-file`, `-f`, `-s`, or `-x`. A `notes.md` or `.html` file with the same name as the zip is embedded in the appcast, so the app does not download the notes from another address.

Create a GitHub Release and upload `appcast.xml`, the zip, and any `.delta` files. The appcast's download links are resolved next to `appcast.xml`, so those files have to be on the latest release for `/releases/latest/download/` to serve them.

To try an update, install an older build, then publish a newer `CFBundleVersion`. The Settings toggle "Check for updates automatically" is on. The app menu item is "Check for Updates…".

## On GitHub Releases

```bash
scripts/release/publish.sh 1.0.0 notes.md
```

It makes a **draft** release `v1.0.0` with the DMG (once by version, once as `LightMac.dmg`, so the website's link never changes), the zip, `appcast.xml` and the deltas. Nobody sees a draft: look at it on GitHub, then press Publish. From that moment `releases/latest` gives new people the DMG and gives every installed copy its update. There is one channel: finished versions only.

## Homebrew

People install LightMac with `brew install --cask thevrus/tap/lightmac`. The cask lives in the public repo `thevrus/homebrew-tap`. For each version, after the DMG is on the GitHub release `v<version>`:

```bash
scripts/release/cask.sh 1.0.0 dist/LightMac-1.0.0.dmg > ../homebrew-tap/Casks/lightmac.rb
brew style ../homebrew-tap/Casks/lightmac.rb
```

Then commit and push the tap. The app must be signed with a Developer ID and notarized first: Homebrew marks downloads as coming from the internet, and macOS refuses to open such an app without that. The cask says `auto_updates true`, so ship it only with an app that has Sparkle in it.
