#!/usr/bin/env bash
# Cuts Inter (Rasmus Andersson, OFL 1.1) down to what the site sets: weights 400-700,
# optical size kept, one file for Latin and one for Cyrillic. Needs: pip install fonttools brotli
# Usage: scripts/make-fonts.sh <unzipped Inter-4.1 folder>   (https://github.com/rsms/inter/releases)
set -euo pipefail
SRC="$1"
OUT="$(cd "$(dirname "$0")/.." && pwd)/src/fonts"
TMP="$(mktemp -d)"
fonttools varLib.instancer "$SRC/InterVariable.ttf" wght=400:700 -o "$TMP/inter.ttf"
cut_to() {
  pyftsubset "$TMP/inter.ttf" --unicodes="$2" --flavor=woff2 --output-file="$OUT/$1" \
    --layout-features=calt,case,ccmp,clig,kern,liga,locl,mark,mkmk,tnum --name-IDs='*'
}
# Keep these ranges in step with unicode-range in src/styles/global.css.
cut_to inter-latin.woff2 "U+0000-00FF,U+0131,U+0152-0153,U+0178,U+02C6,U+02DA,U+02DC,U+2010-2015,U+2018-201E,U+2020-2022,U+2026,U+202F,U+2030,U+2032-2033,U+2039-203A,U+20AC,U+20B4,U+2122,U+2190-2193,U+2212,U+2318,U+2325,U+21E7,U+2713"
cut_to inter-cyrillic.woff2 "U+0400-045F,U+0490-0491,U+2116,U+02BC"
cp "$SRC/LICENSE.txt" "$OUT/OFL.txt"
rm -r "$TMP"
ls -l "$OUT"
