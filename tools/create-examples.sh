#!/usr/bin/env bash
# Optional original geometric artwork; no third-party photography or AI images.
# Run only in development, before enabling the restrictive upload policy.
set -Eeuo pipefail
[[ ${1:-} == --help ]] && { echo 'Usage: create-examples.sh — create eight original geometric sample uploads and brand icons in a development checkout'; exit 0; }
[[ $# == 0 ]] || { echo 'Unknown argument; use --help' >&2; exit 1; }
ROOT=$(cd -- "$(dirname -- "$0")/.." && pwd)
mkdir -p "$ROOT/incoming/abstract" "$ROOT/public/assets/icons"
unset MAGICK_CONFIGURE_PATH
if command -v magick >/dev/null; then IM=(magick); else IM=(convert); fi
make_art() {
  local name=$1 colors=$2 draw=$3 dimensions=${4:-3840x2160}
  "${IM[@]}" -size "$dimensions" "gradient:$colors" -fill none -stroke '#e6c88855' -strokewidth 5 -draw "$draw" -strip -quality 96 "$ROOT/incoming/abstract/$name.jpg"
  jq -n --arg name "${name//-/ }" '{title:$name,description:"Original procedural artwork from the Kelvorian sample collection.",category:"abstract",tags:["abstract","geometric","sample"],author:"Kelvorian sample collection",license:"https://creativecommons.org/publicdomain/zero/1.0/"}' > "$ROOT/incoming/abstract/$name.jpg.json"
}
make_art 'Aureate-flow' '#090c10-#6d512b' "fill '#1a1b1e' stroke none path 'M 0,1500 C 1000,1900 900,100 2300,500 C 3100,700 3500,100 3840,0 L 3840,2160 L 0,2160 Z' fill '#bc9557' path 'M 0,2160 C 900,500 1300,2200 2500,1000 C 3100,400 3600,1000 3840,800 L 3840,2160 Z' fill '#403120' path 'M 0,2160 C 1400,1300 2000,2400 3840,1200 L 3840,2160 Z'"
make_art 'Amber-horizon' '#d4a46a-#3e2d27' "fill '#a1784c' stroke none path 'M 0,1100 C 1000,600 1700,1800 3840,800 L 3840,2160 L 0,2160 Z' fill '#6b4c37' path 'M 0,1500 C 1100,1000 2200,2100 3840,1200 L 3840,2160 L 0,2160 Z' fill '#302923' path 'M 0,1900 C 1500,1300 2200,2300 3840,1700 L 3840,2160 L 0,2160 Z'"
make_art 'Blue-hour' '#122c40-#73949c' "fill '#223e51' stroke none path 'M 0,1200 C 1000,1800 2200,300 3840,900 L 3840,2160 L 0,2160 Z' fill '#0e273b' path 'M 0,1800 C 1000,1200 2500,2100 3840,1500 L 3840,2160 L 0,2160 Z'"
make_art 'Quiet-geometry' '#162e2b-#071210' "stroke '#a7c3a066' stroke-width 4 path 'M 0,2000 C 800,100 2500,1700 3840,100 M 0,1900 C 800,0 2500,1600 3840,0 M 0,1800 C 800,-100 2500,1500 3840,-100 M 0,1700 C 800,-200 2500,1400 3840,-200 M 0,1600 C 800,-300 2500,1300 3840,-300 M 0,1500 C 800,-400 2500,1200 3840,-400'"
make_art 'Soft-light' '#f7ecdb-#c5b39a' "fill '#e6d5bd' stroke none path 'M 0,1600 C 1400,500 2300,2000 3840,600 L 3840,2160 L 0,2160 Z' fill '#b5a28a' path 'M 0,2160 C 1400,1000 2300,2400 3840,1400 L 3840,2160 Z'"
make_art 'Rose-afterglow' '#292237-#b78d8c' "fill '#6e5769' stroke none path 'M 0,1300 C 1200,300 2600,2100 3840,800 L 3840,2160 L 0,2160 Z' fill '#302c43' path 'M 0,1900 C 1200,1000 2600,2400 3840,1400 L 3840,2160 L 0,2160 Z'"
make_art 'Golden-orbit' '#111114-#53402b' "stroke '#ceaa6888' stroke-width 10 circle 1080,1920 2100,1920 circle 1080,1920 1800,1920 circle 1080,1920 1500,1920" '2160x3840'
make_art 'Midnight-orbit' '#071520-#2f5568' "stroke '#96bdc088' stroke-width 8 circle 0,2600 1900,2600 circle 0,2600 1600,2600 circle 0,2600 1300,2600 circle 0,2600 1000,2600" '2160x3840'
"${IM[@]}" -size 512x512 xc:'#11100d' -stroke '#e4bf70' -fill none -strokewidth 28 -draw "path 'M 140,100 L 140,410 M 380,100 L 220,256 L 380,410 M 220,256 L 380,256'" "$ROOT/public/assets/icons/icon-512.png"
"${IM[@]}" "$ROOT/public/assets/icons/icon-512.png" -resize 192x192 "$ROOT/public/assets/icons/icon-192.png"
"${IM[@]}" "$ROOT/public/assets/icons/icon-512.png" -resize 32x32 "$ROOT/public/favicon.ico"
"${IM[@]}" -size 1200x630 'gradient:#11100d-#4b391a' -fill '#e4bf70' -stroke none -draw "path 'M 120,160 L 145,160 L 145,470 L 120,470 Z M 390,160 L 220,315 L 390,470 L 350,470 L 180,315 L 350,160 Z M 220,300 L 390,300 L 390,325 L 220,325 Z'" "$ROOT/public/assets/icons/social.png"
echo 'Examples created in incoming/abstract. The publisher requires two observations at least stableSeconds after the final write.'
