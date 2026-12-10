#!/usr/bin/env bash
set -Eeuo pipefail
source "$(dirname -- "$0")/lib.sh"
[[ ${1:-} == --help ]] && { echo 'Usage: rebuild-catalog.sh [--thumbnails] — preserve IDs; rebuild pages and optionally thumbnails'; exit 0; }
init; lock
[[ $# == 0 || ${1:-} == --thumbnails ]] || die 'Unknown argument'
if [[ ${1:-} == --thumbnails ]]; then
  image_tools
  while IFS= read -r -d '' record; do
    id=$(jq -r .id "$record"); valid_id "$id"
    thumbnail "$ROOT/public$(jq -r .original "$record")" "$id"
  done < <(find "$ROOT/state/records" -name '*.json' -type f -print0)
fi
publish; cleanup_pending
