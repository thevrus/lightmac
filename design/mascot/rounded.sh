# Sourced by export.sh and alternates.sh: an Icon Composer document as a rounded picture, drawn by Icon Composer itself so
# it matches the Dock. Needs $tmp, a scratch folder. The Dock's own layout is 412 of 512: the shape is 824 of 1024 parts,
# the rest is margin.
ictool="$(xcode-select -p)/../Applications/Icon Composer.app/Contents/Executables/ictool"
[[ -x "$ictool" ]] || { echo "Icon Composer is missing: it comes with Xcode 26 or later" >&2; exit 1; }

rounded() { # <document> <body px> <canvas px> <file>
  "$ictool" "$1" --export-image --output-file "$tmp/big.png" \
    --platform macOS --rendition Default --width 512 --height 512 --scale 2 >/dev/null
  sips -z "$2" "$2" "$tmp/big.png" --out "$4" >/dev/null
  [[ "$2" == "$3" ]] || sips -p "$3" "$3" "$4" >/dev/null
}
