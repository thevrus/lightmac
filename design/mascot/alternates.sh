#!/bin/bash
# Write the icons a person can pick in Settings > General: Catalog/app-icons/<name>.heic.
#   design/mascot/alternates.sh              render, then write (two minutes; needs Blender, uv and Xcode 26)
#   design/mascot/alternates.sh wink.png     write from a render already made
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

source "$root/design/mascot/rounded.sh"
wink="${1:-$tmp/wink.png}"
[[ $# -ge 1 ]] || blender -b --factory-startup --python-exit-code 1 -P "$root/design/mascot/wink.py" -- "$tmp" 1024 72

colours=(blue:58a9ff:0a56e0 orange:ff9645:ee2f0c black:4c4c51:101012)
uv run -q --no-project --with pillow --with numpy "$root/design/mascot/alternate.py" "$wink" "$tmp" "${colours[@]}"

out="$root/Catalog/app-icons"
mkdir -p "$out"
for colour in "${colours[@]}"; do
  name="${colour%%:*}"
  rounded "$tmp/$name.icon" 412 512 "$tmp/$name.png"
  sips -s format heic -s formatOptions 85 "$tmp/$name.png" --out "$out/$name.heic" >/dev/null
done
