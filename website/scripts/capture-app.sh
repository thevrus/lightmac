#!/bin/zsh
# Captures the home page's screenshots (Features.astro) from the real app in demo mode (made-up data, nothing is read or moved).
# Needs an unlocked screen and Screen Recording permission for the terminal app. Run from anywhere:
#   website/scripts/capture-app.sh
# Writes website/public/app/*.webp (1180 × 760 points at 2x, light), one per `shoot` line below.
#   APP_DIR=<folder>    uses the ClmApp and its .bundle already built there, instead of building this repo.
#   SHOT_KEEP=<folder>  keeps the PNGs too, plus `clean`: what AppScreen.astro is measured from.
set -euo pipefail
root=${0:a:h:h:h}
out=$root/website/public/app
work=$(mktemp -d)
mkdir -p $out
app=${APP_DIR:-}
if [[ -z $app ]]; then
  swift build --package-path $root --product ClmApp >/dev/null
  app=$(swift build --package-path $root --show-bin-path)
fi
# A copy of the binary, so stopping it never touches a LightMac someone else has open.
cp $app/ClmApp $work/LightMacShot
cp -R $app/*.bundle $work/ 2>/dev/null || true
# The app does not start without it.
cp -R $app/Sparkle.framework $work/

# Prints "x,y,width,height" of window number $1, in screen points.
bounds() {
  swift -e "import CoreGraphics
let l = CGWindowListCopyWindowInfo(.optionIncludingWindow, CGWindowID($1)) as? [[String: Any]] ?? []
if let b = l.first?[\"kCGWindowBounds\"] as? [String: Double] {
  print([b[\"X\"]!, b[\"Y\"]!, b[\"Width\"]!, b[\"Height\"]!].map { String(Int(\$0)) }.joined(separator: \",\"))
}" 2>/dev/null
}

shoot() {
  local name=$1 step=$2 log=$work/$1.log n="" pid
  : >$log
  CLM_DEMO=$step CLM_APPEARANCE=light CLM_SIZE=1180x760 CLM_BEHIND=1 $work/LightMacShot >$log 2>&1 &
  pid=$!
  for _ in {1..60}; do
    n=$(awk '/CLM_WINDOW/{print $2; exit}' $log)
    [[ -n $n && $n != 0 ]] && break
    sleep 0.5
  done
  sleep 1.5
  if ! screencapture -o -x -l $n $work/$name.png 2>/dev/null || [[ ! -s $work/$name.png ]]; then
    # Some macOS versions refuse a window capture: take the window's area of the screen instead.
    local rect; rect=$(bounds $n)
    if [[ -z $rect ]] || ! screencapture -o -x -R $rect $work/$name.png 2>/dev/null || [[ ! -s $work/$name.png ]]; then
      kill $pid 2>/dev/null || true
      echo "Could not capture $name. Turn on Screen Recording for your terminal app in System Settings > Privacy & Security, quit and reopen it, then run this again." >&2
      exit 1
    fi
  fi
  kill $pid 2>/dev/null; wait $pid 2>/dev/null || true
  # The capture is in this display's own colours; a web picture without a profile is read as sRGB.
  sips --matchTo "/System/Library/ColorSync/Profiles/sRGB Profile.icc" $work/$name.png >/dev/null
  [[ -z ${SHOT_KEEP:-} ]] || cp $work/$name.png $SHOT_KEEP/
  # The Clean window is drawn live on the page (AppScreen.astro): its capture is only measured.
  [[ $name == clean ]] || cwebp -quiet -q 88 $work/$name.png -o $out/$name.webp
  echo "$name: $(sips -g pixelWidth -g pixelHeight $work/$name.png | awk '/pixel/{printf "%s ", $2}')"
}

# Not `analyzed` (Space > Folders): it reads the real /Applications of whoever runs this.
shoot apps uninstall
shoot space systemdata
shoot status status
[[ -z ${SHOT_KEEP:-} ]] || shoot clean found
echo "Done. Look at each file before publishing: $out"
