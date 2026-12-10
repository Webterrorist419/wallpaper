#!/usr/bin/env bash
set -Eeuo pipefail
source "$(dirname -- "$0")/lib.sh"
[[ ${1:-} == --help ]] && { echo 'Usage: verify-integrity.sh — check SHA-256, metadata paths, thumbnails; report unreferenced files without deleting them'; exit 0; }
[[ $# == 0 ]] || die 'Unknown argument'
init; lock; image_tools; bad=0
while IFS= read -r -d '' record; do
  id=$(jq -er .id "$record"); valid_id "$id"
  filename=$(jq -er .filename "$record")
  [[ $filename =~ ^[A-Za-z0-9]{16}\.(jpg|png|webp|avif)$ && $filename == "$id."* ]] || die "Invalid filename: $id"
  file="$ROOT/public/images/originals/$filename"
  if [[ ! -f $file || -L $file ]] || [[ $(sha256sum -- "$file" | cut -d' ' -f1) != "$(jq -r .sha256 "$record")" ]]; then log "CORRUPT/MISSING $id"; bad=$((bad+1)); fi
  for variant in '' '/small'; do [[ -s "$ROOT/public/images/thumbnails$variant/$id.webp" ]] || { log "MISSING thumbnail $id$variant"; bad=$((bad+1)); }; done
done < <(find "$ROOT/state/records" -name '*.json' -type f -print0)
while IFS= read -r -d '' file; do
  name=$(basename -- "$file"); id=${name%%.*}; id=${id%-480}
  [[ -f "$ROOT/state/records/$id.json" ]] || { log "ORPHAN $(printf '%q' "$file")"; bad=$((bad+1)); }
done < <(find "$ROOT/public/images" -type f -print0)
log "Integrity findings: $bad"; (( bad==0 ))
