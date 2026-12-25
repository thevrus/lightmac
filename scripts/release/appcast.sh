#!/bin/bash
# Sign a LightMac zip and write appcast.xml with Sparkle's tools.
# The EdDSA private key is read from the login Keychain by those tools (account ed25519).
# This script never passes --ed-key-file, -f, -s, or -x, and never reads or writes a key file.
set -euo pipefail

root=$(cd "$(dirname "$0")/../.." && pwd)
zip="${1:-}"
notes="${2:-}"
if [[ -z "$zip" || ! -f "$zip" ]]; then
  echo "usage: scripts/release/appcast.sh <LightMac-version.zip> [release-notes.md]" >&2
  exit 1
fi
case "$zip" in
  *.zip) ;;
  *)
    echo "the archive must be a .zip (ditto -c -k --keepParent)" >&2
    exit 1
    ;;
esac

sparkle_tool() {
  local name="$1"
  if [[ -n "${SPARKLE_BIN:-}" ]]; then
    if [[ -x "$SPARKLE_BIN/$name" ]]; then
      echo "$SPARKLE_BIN/$name"
      return
    fi
    echo "SPARKLE_BIN is set but $SPARKLE_BIN/$name is missing" >&2
    exit 1
  fi
  local candidate="$root/.build/artifacts/sparkle/Sparkle/bin/$name"
  if [[ -x "$candidate" ]]; then
    echo "$candidate"
    return
  fi
  echo "Could not find Sparkle's $name." >&2
  echo "Download https://github.com/sparkle-project/Sparkle/releases/download/2.10.1/Sparkle-2.10.1.tar.xz" >&2
  echo "and set SPARKLE_BIN to that archive's bin directory." >&2
  exit 1
}

sign=$(sparkle_tool sign_update)
gen=$(sparkle_tool generate_appcast)

out="$root/dist/updates"
mkdir -p "$out"
base=$(basename "$zip")
cp "$zip" "$out/$base"
if [[ -n "$notes" ]]; then
  if [[ ! -f "$notes" ]]; then
    echo "release notes file not found: $notes" >&2
    exit 1
  fi
  stem="${base%.zip}"
  case "$notes" in
    *.html) cp "$notes" "$out/$stem.html" ;;
    *.md) cp "$notes" "$out/$stem.md" ;;
    *) cp "$notes" "$out/$stem.md" ;;
  esac
fi

# Fixed arguments only. Keychain is the default. Do not add a key-file flag here.
# --embed-release-notes puts the notes in the appcast item. Sparkle then does not GET a releaseNotesLink.
"$sign" "$out/$base"
# Each version's files sit under its own tag, so the feed names that tag. One item: everyone goes to the newest version.
version="${base#LightMac-}"
version="${version%.zip}"
"$gen" --embed-release-notes --maximum-versions 1 \
  --download-url-prefix "https://github.com/thevrus/lightmac/releases/download/v$version/" "$out"
echo "wrote $out/appcast.xml"
echo "Next: scripts/release/publish.sh $version puts these files on a draft GitHub Release."
echo "The feed is https://github.com/thevrus/lightmac/releases/latest/download/appcast.xml"
echo "A private repo does not serve that URL to people who are not logged in."
