#!/bin/bash
# Compile AppIcon.icon into AppIcon.icns and Assets.car.
# macOS 26 and later draw the layers in Assets.car; older versions use the flat images.
# To change the icon, replace scripts/release/AppIcon.icon (Icon Composer opens and saves it).
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
out="${1:-}"
if [[ -z "$out" || ! -d "$out" ]]; then
  echo "usage: scripts/release/make-icon.sh <output folder>" >&2
  exit 1
fi
out=$(cd "$out" && pwd)
if ! xcrun --find actool >/dev/null 2>&1; then
  echo "actool is missing: building the icon needs Xcode 26 or later" >&2
  exit 1
fi

partial=$(mktemp)
trap 'rm -f "$partial"' EXIT
log=$(xcrun actool "$here/AppIcon.icon" --compile "$out" --app-icon AppIcon \
  --platform macosx --target-device mac --minimum-deployment-target 15.0 \
  --output-partial-info-plist "$partial" --output-format human-readable-text 2>&1) || {
  echo "$log" >&2
  exit 1
}
# actool can report a problem and still exit 0.
for f in AppIcon.icns Assets.car; do
  if [[ ! -s "$out/$f" ]]; then
    echo "$log" >&2
    echo "actool did not write $f" >&2
    exit 1
  fi
done
