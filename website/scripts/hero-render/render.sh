#!/bin/bash
# Re-render the website hero: Studio Display + Mac Studio showing the app.
#   ./render.sh <app-window-screenshot.png> [samples] [--no-window] [--grey-lights]
# Writes website/public/hero/studio.png and studio.webp, or with --no-window
# studio-empty.png/.webp (wallpaper and menu bar only, for an HTML window laid
# on top). Both write screen.json: where the screen and the window sit in the
# picture, in pixels.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
shot="" samples=300 name=studio      # 300 per pixel at 2x size = 1200 per final pixel
screen_flags=()
for a in "$@"; do
    case "$a" in
        --no-window) screen_flags+=("$a"); name=studio-empty ;;
        --grey-lights) screen_flags+=("$a") ;;
        [0-9]*) samples="$a" ;;
        *) shot="$a" ;;
    esac
done
[ -n "$shot" ] || { echo "usage: render.sh <app-window-screenshot.png> [samples] [--no-window] [--grey-lights]"; exit 2; }
out="$here/../../public/hero"
work="${TMPDIR:-/tmp}/hero-render.$$"
blender="${BLENDER:-/opt/homebrew/bin/blender}"
mkdir -p "$out" "$work"

python3 "$here/make_screen.py" "$shot" "$work/screen.png" ${screen_flags[@]+"${screen_flags[@]}"}
"$blender" -b -P "$here/render_scene.py" -- --screen "$work/screen.png" \
    --out "$work/render.png" --width 4800 --samples "$samples" \
    --geometry "$out/screen.json" --final-width 2400 \
    | grep -E "RENDER DEVICE|GEOMETRY|Saved|Error|Traceback" || true
python3 "$here/finish.py" "$work/render.png" "$out/$name.png" 2400
if command -v cwebp >/dev/null; then
    cwebp -quiet -q 85 -m 6 -sharp_yuv "$out/$name.png" -o "$out/$name.webp"
else
    python3 -c "from PIL import Image; import sys; Image.open(sys.argv[1]).save(sys.argv[2], quality=85, method=6)" "$out/$name.png" "$out/$name.webp"
fi
python3 "$here/finish.py" --check "$out/$name.png" "$out/$name.webp"
# Responsive sizes for the hero <picture> srcset (Hero.astro), same encoder settings.
if [ "$name" = studio ]; then
    for w in 828 1200 1600; do
        if command -v cwebp >/dev/null; then
            cwebp -quiet -q 90 -m 6 -sharp_yuv -resize $w 0 "$out/$name.png" -o "$out/$name-$w.webp"
        else
            python3 -c "from PIL import Image; import sys; im=Image.open(sys.argv[1]); im.resize((int(sys.argv[3]), round(im.height*int(sys.argv[3])/im.width)), Image.LANCZOS).save(sys.argv[2], quality=90, method=6)" "$out/$name.png" "$out/$name-$w.webp" "$w"
        fi
    done
fi
rm -rf "$work"
ls -l "$out"
