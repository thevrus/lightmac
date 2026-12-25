#!/bin/bash
# Render the fur mascot and write the pictures made from it: the app icon, the website's icons and its fur ball.
# The app's own live mascot is another picture: live.py renders it, atlas.py packs it.
#   design/mascot/export.sh                    render, then write (some minutes; needs Blender, uv, cwebp and Xcode 26)
#   design/mascot/export.sh icon.png ball.png  write from renders already made
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
web="$root/website/public"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# Everything is checked first, so a missing tool never leaves half the pictures replaced.
source "$root/design/mascot/rounded.sh"
needs=(cwebp uv)
[[ $# -ge 2 ]] || needs+=(blender)
for tool in "${needs[@]}"; do
  command -v "$tool" >/dev/null || { echo "$tool is missing (Homebrew has it)" >&2; exit 1; }
done

icon="${1:-$tmp/icon.png}"
ball="${2:-$tmp/ball.png}"
if [[ $# -lt 2 ]]; then
  blender -b --factory-startup --python-exit-code 1 -P "$root/design/mascot/live.py" -- "$tmp" 1024 160 icon
  blender -b --factory-startup --python-exit-code 1 -P "$root/design/mascot/fur.py" -- "$ball" 768 128
fi

# The icon's layers, and the same square flat for iOS: both systems cut the rounded shape themselves.
uv run --no-project --with pillow --with numpy "$root/design/mascot/icon.py" "$icon" \
  "$root/scripts/release/AppIcon.icon" "$tmp/flat.png"
sips -z 180 180 "$tmp/flat.png" --out "$web/apple-touch-icon.png" >/dev/null

document="$root/scripts/release/AppIcon.icon"
rounded "$document" 412 512 "$web/icon-512.png"
rounded "$document" 206 256 "$root/Sources/ClmApp/Resources/AppIcon.png"
rounded "$document" 32 32 "$web/favicon-32.png" # no margin: the face needs every pixel in a browser tab

cwebp -quiet -q 82 -alpha_q 90 -m 6 -resize 640 640 "$ball" -o "$web/plush-fur-light.webp"
