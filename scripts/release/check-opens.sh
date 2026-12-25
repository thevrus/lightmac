#!/bin/bash
# Opens a packaged LightMac.app the way a double click does, and fails unless it is still running after 10 seconds.
# A packaged app has no debug resource bundle, so it can stop at launch while every test passes. Running the binary
# itself is not enough: its window, and what the window asks for, comes only with the open event.
set -euo pipefail

app=$(cd "$1" && pwd -P)
exe="$app/Contents/MacOS/LightMac"
# Made-up data, so the check reads nothing of this Mac's.
open -n -g --env CLM_DEMO=found "$app"
sleep 10
pid=$(pgrep -f "^$exe" || true)
if [[ -z "$pid" ]]; then
  echo "refusing to package: LightMac.app does not stay open" >&2
  exit 1
fi
kill $pid
echo "LightMac.app opens and stays open"
