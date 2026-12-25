#!/bin/bash
# Puts one finished version on a DRAFT GitHub Release: the DMG for people, the zip and appcast for the app's updater.
# Nothing is public until you press Publish on GitHub. Run make-release.sh and appcast.sh first.
#   scripts/release/publish.sh 1.0.0 notes.md
set -euo pipefail

root=$(cd "$(dirname "$0")/../.." && pwd)
version="${1:?usage: publish.sh <version> <release-notes.md>}"
notes="${2:?usage: publish.sh <version> <release-notes.md>}"
[[ "$version" =~ ^[0-9]+(\.[0-9]+){0,2}$ ]] || { echo "not a version: $version" >&2; exit 64; }

dist="$root/dist"
dmg="$dist/LightMac-$version.dmg"
zip="$dist/updates/LightMac-$version.zip"
feed="$dist/updates/appcast.xml"
app="$dist/LightMac.app"
for f in "$notes" "$dmg" "$zip" "$feed"; do
  [[ -f "$f" ]] || { echo "missing: $f" >&2; exit 1; }
done
grep -F "/download/v$version/LightMac-$version.zip" "$feed" >/dev/null || { echo "appcast.xml does not offer $version" >&2; exit 1; }
cmp -s "$dist/LightMac-$version.zip" "$zip" || { echo "the signed zip is not the one make-release.sh wrote" >&2; exit 1; }
# macOS refuses a download that is not notarized, so such a release would only disappoint people.
spctl --assess --type execute "$app" || { echo "LightMac.app is not signed with a Developer ID and notarized" >&2; exit 1; }

# The same DMG under a name that never changes: releases/latest/download/LightMac.dmg
cp "$dmg" "$dist/LightMac.dmg"
files=("$dmg" "$dist/LightMac.dmg" "$zip" "$feed")
for d in "$dist"/updates/*.delta; do [[ -f "$d" ]] && files+=("$d"); done

gh release create "v$version" "${files[@]}" --repo thevrus/lightmac --draft --title "LightMac $version" --notes-file "$notes"
echo "Draft made. Check it on GitHub, press Publish, then update the Homebrew cask (scripts/release/cask.sh)."
