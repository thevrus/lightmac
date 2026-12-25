#!/bin/bash
# Release build of LightMac: a .app bundle and a zip Sparkle can install.
# Ad-hoc signature only. Developer ID and notarization are still to do (owner).
# Never reads or writes a Sparkle private key.
set -euo pipefail

root=$(cd "$(dirname "$0")/../.." && pwd)
version="${1:-}"
if [[ ! "$version" =~ ^[0-9]+(\.[0-9]+){0,2}$ ]]; then
  echo "usage: scripts/release/make-release.sh <version>    e.g. 1.0.0" >&2
  exit 1
fi

cd "$root"
# A packaged app has no debug resource bundle, and asking for it stops the app, on some launches and not on others.
if grep -rn 'Bundle\.module' Sources --include='*.swift' | grep -v ':[[:space:]]*//'; then
  echo "refusing to package: the code above asks for Bundle.module, which a packaged app does not have" >&2
  exit 1
fi
# macOS draws an app in the look of the SDK its binary names, and `swift build` writes the oldest macOS the package
# supports there. Without this the app runs in a compatibility look, with no Liquid Glass in its sidebar and toolbar.
oldest=$(/usr/libexec/PlistBuddy -c "Print :LSMinimumSystemVersion" "$root/scripts/release/Info.plist")
sdk=$(xcrun --sdk macosx --show-sdk-version)
# One universal app: the same download and the same update feed for Apple silicon and Intel.
arch=(--arch arm64 --arch x86_64)
swift build -c release "${arch[@]}" --product ClmApp \
  -Xlinker -platform_version -Xlinker macos -Xlinker "$oldest" -Xlinker "$sdk"
binpath="$(swift build -c release "${arch[@]}" --show-bin-path)"
bin="$binpath/ClmApp"
# Never ship an app that opens on only one kind of Mac.
need_universal() { # binary
  if [[ ! -x "$1" ]]; then
    echo "refusing to package: no binary at $1" >&2
    exit 1
  fi
  local have
  have=$(lipo -archs "$1")
  if [[ " $have " != *" arm64 "* || " $have " != *" x86_64 "* ]]; then
    echo "refusing to package: $1 is '$have', not arm64 and x86_64" >&2
    exit 1
  fi
}
need_universal "$bin"
for a in arm64 x86_64; do
  if ! vtool -arch "$a" -show-build "$bin" | grep -F "sdk $sdk" >/dev/null; then
    echo "refusing to package: the $a binary does not name SDK $sdk, so macOS would draw it in the old look" >&2
    exit 1
  fi
done

# The command line tool ships in the app; Settings > Developers links it into Terminal's reach.
swift build -c release "${arch[@]}" --product clm -Xlinker -platform_version -Xlinker macos -Xlinker "$oldest" -Xlinker "$sdk"
cli="$binpath/clm"
need_universal "$cli"

stage="$root/dist"
app="$stage/LightMac.app"
rm -rf "$app"
resources="$app/Contents/Resources"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Frameworks" "$resources"

cp "$bin" "$app/Contents/MacOS/LightMac"
cp "$cli" "$app/Contents/MacOS/clm"
chmod +x "$app/Contents/MacOS/LightMac" "$app/Contents/MacOS/clm"

# Translations: the compiled string catalog (Sources/ClmApp/Localization) ships as .lproj folders in
# Contents/Resources, where Bundle.main finds them. Without this the app falls back to English keys.
lproj_resources="$binpath/clmfm_ClmApp.bundle/Contents/Resources"
if [[ ! -d "$lproj_resources" ]]; then
  echo "refusing to package: localization bundle missing at $lproj_resources" >&2
  exit 1
fi
for lproj in "$lproj_resources"/*.lproj; do
  ditto "$lproj" "$resources/$(basename "$lproj")"
done
# The privacy manifest (Sources/ClmApp/PrivacyInfo.xcprivacy) ships at the app root, next to Info.plist.
if [[ -f "$lproj_resources/PrivacyInfo.xcprivacy" ]]; then
  cp "$lproj_resources/PrivacyInfo.xcprivacy" "$app/Contents/PrivacyInfo.xcprivacy"
else
  echo "warning: PrivacyInfo.xcprivacy not in the build bundle; the release has no privacy manifest" >&2
fi

# The binaries' debug entries name the folder of every package compiled into them. Each one's license ships.
packages=$({ nm -ap "$bin"; nm -ap "$cli"; } | sed -n 's#.*/\.build/checkouts/\([^/]*\)/.*#\1#p' | sort -u)
if [[ -z "$packages" ]]; then
  echo "cannot tell which packages are in the binary, so their licenses cannot be checked" >&2
  exit 1
fi
copy_license() { # package name
  local found=0 f
  for f in "$root/.build/checkouts/$1"/{LICENSE,LICENCE,COPYING,NOTICE}*; do
    [[ -s "$f" ]] || continue
    mkdir -p "$resources/ThirdPartyLicenses/$1"
    cp "$f" "$resources/ThirdPartyLicenses/$1/"
    case "${f##*/}" in NOTICE*) ;; *) found=1 ;; esac
  done
  if [[ "$found" == 0 ]]; then
    echo "no license file for $1, which is in the app" >&2
    exit 1
  fi
}
for package in $packages; do copy_license "$package"; done

# Those entries also hold paths of this Mac. The dSYM beside the build keeps them for crash reports.
for name in LightMac clm; do
  strip -S "$app/Contents/MacOS/$name"
  for path in "$HOME" "$root"; do
    if LC_ALL=C grep -aqF "$path" "$app/Contents/MacOS/$name"; then
      echo "refusing to package: $name contains $path" >&2
      exit 1
    fi
  done
done

# The app looks for these beside the executable (swift run uses the source tree), so link them there.
# The files themselves belong in Resources: codesign signs each file under MacOS through extended
# attributes, and an unzip tool that drops those leaves an app with a broken signature.
for dir in Rules Baseline Catalog; do
  ditto "$root/$dir" "$resources/$dir"
  ln -s "../Resources/$dir" "$app/Contents/MacOS/$dir"
done
# The skill Settings > Developers links into coding agents' folders.
ditto "$root/skills/lightmac" "$resources/Skills/lightmac"
cp "$root/LICENSE" "$root/NOTICE" "$resources/"
"$root/scripts/release/make-icon.sh" "$resources"

# Rules taken from other projects ship with their license notice, or not at all.
if [[ ! -s "$resources/Rules/poo/LICENSE" ]]; then
  echo "Rules/poo/LICENSE is missing from the bundle" >&2
  exit 1
fi
for f in "$resources"/Rules/ported/*.toml; do
  if ! head -n 1 "$f" | grep -q 'GPL-3.0. NOTICE names' || ! grep -q 'Rules/ported' "$resources/NOTICE"; then
    echo "$f has lost its license notice, or NOTICE does not name Rules/ported" >&2
    exit 1
  fi
done

plist="$app/Contents/Info.plist"
cp "$root/scripts/release/Info.plist" "$plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $version" "$plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $version" "$plist"

# Optional: the public key only, as a base64 string. A file path is refused so a private key is never read.
if [[ -n "${SU_PUBLIC_ED_KEY:-}" ]]; then
  case "$SU_PUBLIC_ED_KEY" in
    *[!A-Za-z0-9+/=]*)
      echo "SU_PUBLIC_ED_KEY must be the base64 public key string, not a file path" >&2
      exit 1
      ;;
  esac
  if [[ -e "$SU_PUBLIC_ED_KEY" ]]; then
    echo "SU_PUBLIC_ED_KEY must be the public key string, not a path" >&2
    exit 1
  fi
  /usr/libexec/PlistBuddy -c "Set :SUPublicEDKey $SU_PUBLIC_ED_KEY" "$plist"
fi

# Optional: PostHog's project token (public, phc_...), for opt-in usage counts. Without it the app sends nothing and
# Settings shows no switch. POSTHOG_HOST defaults to US cloud; EU is https://eu.i.posthog.com.
if [[ -n "${POSTHOG_PROJECT_TOKEN:-}" ]]; then
  case "$POSTHOG_PROJECT_TOKEN" in
    phc_*) ;;
    *)
      echo "POSTHOG_PROJECT_TOKEN must be the project token (phc_...), never a personal API key" >&2
      exit 1
      ;;
  esac
  /usr/libexec/PlistBuddy -c "Add :PostHogProjectToken string $POSTHOG_PROJECT_TOKEN" "$plist"
  # `packages` (above) lists what is compiled into the binary, so this sees the build, not the manifest.
  if [[ $'\n'"$packages"$'\n' != *$'\n'posthog-ios$'\n'* ]]; then
    echo "warning: POSTHOG_PROJECT_TOKEN is set but PostHog is not linked: nothing will be sent." >&2
  fi
  if [[ -n "${POSTHOG_HOST:-}" ]]; then
    case "$POSTHOG_HOST" in
      https://*) ;;
      *)
        echo "POSTHOG_HOST must be an https:// address" >&2
        exit 1
        ;;
    esac
    /usr/libexec/PlistBuddy -c "Add :PostHogHost string $POSTHOG_HOST" "$plist"
  fi
fi

key=$(/usr/libexec/PlistBuddy -c "Print :SUPublicEDKey" "$plist")
if [[ "$key" == "REPLACE_WITH_EDDSA_PUBLIC_KEY" ]]; then
  echo "warning: SUPublicEDKey is still the placeholder. Update checks stay off until you replace it." >&2
fi

# Sparkle.framework is in the build only when Package.swift links the package.
framework=$(find "$root/.build" -name Sparkle.framework -type d -print -quit || true)
if [[ -n "$framework" ]]; then
  ditto "$framework" "$app/Contents/Frameworks/Sparkle.framework"
  need_universal "$app/Contents/Frameworks/Sparkle.framework/Sparkle"
  copy_license Sparkle
  exe="$app/Contents/MacOS/LightMac"
  linked=$(otool -L "$exe" | awk '/Sparkle/ { print $1; exit }')
  identity=$(otool -D "$app/Contents/Frameworks/Sparkle.framework/Sparkle" | awk 'NR==2 { print; exit }')
  if [[ -n "$linked" && -n "$identity" && "$linked" != "$identity" ]]; then
    install_name_tool -change "$linked" "$identity" "$exe"
  fi
  if ! otool -l "$exe" | grep '@executable_path/../Frameworks' >/dev/null; then
    install_name_tool -add_rpath '@executable_path/../Frameworks' "$exe"
  fi
else
  echo "note: Sparkle.framework was not in this build. The app runs; checks start after the package patch and a rebuild." >&2
fi

# TODO(owner): sign with Developer ID and notarize. Ad-hoc, and no hardened runtime, so Sparkle
# can load. Hardened runtime plus library validation rejects an ad-hoc Sparkle.framework.
# A Developer ID signature of the app and of Sparkle is what notarization needs.
if [[ -d "$app/Contents/Frameworks/Sparkle.framework" ]]; then
  codesign --force --sign - "$app/Contents/Frameworks/Sparkle.framework"
fi
codesign --force --deep --sign - "$app"
codesign --verify --deep --strict "$app"

"$root/scripts/release/check-opens.sh" "$app"

zip="$stage/LightMac-$version.zip"
# Sparkle's publishing page also passes --sequesterRsrc. Kept here so resource forks survive.
ditto -c -k --sequesterRsrc --keepParent "$app" "$zip"
echo "wrote $zip"

# Drag-to-install DMG for the download page: the app, an arrow and Applications, laid out by
# Finder, so installing is one drag instead of unzip-then-hunt. The zip above stays the Sparkle
# artifact; the DMG is never fed to appcast.sh. Finder layout needs a logged-in session, so a
# failure here warns and leaves the finished zip standing alone.
dmg="$stage/LightMac-$version.dmg"
if "$root/scripts/release/dmg/make-dmg.sh" "$app" "$dmg"; then
  echo "wrote $dmg"
else
  echo "warning: could not build $dmg (Finder layout needs a logged-in session); $zip is complete" >&2
fi
