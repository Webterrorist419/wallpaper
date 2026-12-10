#!/usr/bin/env bash
set -Eeuo pipefail
source "$(dirname -- "$0")/lib.sh"
[[ ${1:-} == --help ]] && { echo 'Usage: check-dependencies.sh — verify real JPEG/PNG/WebP formats, AVIF decoding and WebP thumbnail encoding'; exit 0; }
init; image_tools
stage=$(mktemp -d "$ROOT/state/codecs.XXXXXX"); trap 'rm -rf -- "$stage"' EXIT
# The trusted bundled PNG is a real fixture, not an uploaded pseudo-image.
for format in jpg png webp; do
  timeout "$LIMIT" "${IM[@]}" "$ROOT/public/assets/icons/icon-192.png" "$stage/test.$format" || die "Cannot encode $format"
  actual=$(timeout "$LIMIT" "${IDENTIFY[@]}" -ping -format '%m' "$stage/test.$format")
  case "$format:$actual" in jpg:JPEG|png:PNG|webp:WEBP) ;; *) die "Codec silently produced $actual instead of $format";; esac
  timeout "$LIMIT" "${IM[@]}" "$stage/test.${format}[0]" -resize 32x32 "webp:$stage/decoded-$format.webp" || die "Cannot decode $format"
  log "PASS encode/decode $format"
done
fixture="$ROOT/config/fixtures/codec.avif"
[[ -f $fixture ]] || die 'Bundled AVIF decoding fixture is missing'
actual=$(timeout "$LIMIT" "${IDENTIFY[@]}" -format '%m' "HEIC:${fixture}[0]")
[[ $actual == AVIF || $actual == HEIC ]] || die 'AVIF fixture was not recognized by the HEIC/AV1 decoder'
timeout "$LIMIT" "${IM[@]}" "HEIC:${fixture}[0]" -strip -resize 32x32 "webp:$stage/decoded-avif.webp" || die 'Cannot decode AVIF'
log 'PASS AVIF decoding and WebP thumbnail encoding (AVIF encoding is not required)'
