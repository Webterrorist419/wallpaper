#!/usr/bin/env bash
set -Eeuo pipefail
source "$(dirname -- "$0")/lib.sh"
[[ ${1:-} == --help ]] && { echo 'Usage: check-dependencies.sh — decode real JPEG, PNG, WebP, AVIF fixtures and test thumbnail encoding'; exit 0; }
init; image_tools
stage=$(mktemp -d "$ROOT/state/codecs.XXXXXX"); trap 'rm -rf -- "$stage"' EXIT
# The trusted bundled PNG is a real fixture, not an uploaded pseudo-image.
for format in jpg png webp avif; do
  timeout "$LIMIT" "${IM[@]}" "$ROOT/public/assets/icons/icon-192.png" "$stage/test.$format" || die "Cannot encode $format"
  timeout "$LIMIT" "${IM[@]}" "$stage/test.${format}[0]" -resize 32x32 "webp:$stage/decoded-$format.webp" || die "Cannot decode $format"
  log "PASS encode/decode $format"
done
