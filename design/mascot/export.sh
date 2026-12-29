#!/bin/bash
# Render the fur mascot and write the pictures made from it: the app icon, the website's icons, and the
# mascot itself, one picture for the app and the website.
#   design/mascot/export.sh                    render, then write (some minutes; needs Blender, uv and Xcode 26)
#   design/mascot/export.sh icon.png <folder>  write from renders already made
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
web="$root/website/public"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# Everything is checked first, so a missing tool never leaves half the pictures replaced.
source "$root/design/mascot/rounded.sh"
needs=(uv)
[[ $# -ge 2 ]] || needs+=(blender)
for tool in "${needs[@]}"; do
  command -v "$tool" >/dev/null || { echo "$tool is missing (Homebrew has it)" >&2; exit 1; }
done

icon="${1:-$tmp/icon.png}"
faces="${2:-$tmp}" # ball.png and face-0.png
if [[ $# -lt 2 ]]; then
  blender -b --factory-startup --python-exit-code 1 -P "$root/design/mascot/live.py" -- "$tmp" 1024 160 icon
  blender -b --factory-startup --python-exit-code 1 -P "$root/design/mascot/live.py" -- "$tmp" 1536 160
fi

# The icon's layers, and the same square flat for iOS: both systems cut the rounded shape themselves.
uv run --no-project --with pillow --with numpy "$root/design/mascot/icon.py" "$icon" \
  "$root/scripts/release/AppIcon.icon" "$tmp/flat.png"
sips -z 180 180 "$tmp/flat.png" --out "$web/apple-touch-icon.png" >/dev/null

document="$root/scripts/release/AppIcon.icon"
rounded "$document" 412 512 "$web/icon-512.png"
rounded "$document" 206 256 "$root/Sources/ClmApp/Resources/AppIcon.png"
rounded "$document" 32 32 "$web/favicon-32.png" # no margin: the face needs every pixel in a browser tab

uv run --no-project --with pillow --with numpy "$root/design/mascot/atlas.py" "$faces" \
  "$root/Sources/ClmApp/Resources/PlushFur.png" "$web/plush-fur-light.webp"
