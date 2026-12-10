#!/usr/bin/env bash
set -Eeuo pipefail
source "$(dirname -- "$0")/lib.sh"
[[ ${1:-} == --help ]] && { echo 'Usage: remove-wallpaper.sh ID [--yes] — backs up the image and metadata, then removes all public references'; exit 0; }
[[ $# == 1 || ( $# == 2 && $2 == --yes ) ]] || die 'Expected ID [--yes]'
init; lock; valid_id "$1"; id=$1; record="$ROOT/state/records/$id.json"
[[ -f $record || -f "$ROOT/state/deleting/$id.json" ]] || die 'Unknown ID'
if [[ ${2:-} != --yes ]]; then read -r -p "Remove $id? Type DELETE: " answer; [[ $answer == DELETE ]] || exit 1; fi
if [[ -f $record ]]; then
  snapshot
  filename=$(jq -r .filename "$record")
  [[ $filename =~ ^[A-Za-z0-9]{16}\.(jpg|png|webp|avif)$ ]] || die 'Invalid original filename'
  free=$(df -PB1 "$ROOT" | awk 'END {print $4}'); used=$(du -sb "$ROOT/backups" | cut -f1)
  bytes=$(stat -c '%s' "$ROOT/public/images/originals/$filename")
  (( free > bytes+$(cfg minFreeBytes) && used+bytes < $(cfg maxBackupBytes) )) || die 'Not enough space/quota for deletion backup; image retained'
  tar -czf "$ROOT/backups/deleted-$id.tar.gz.tmp" -C "$ROOT" "state/records/$id.json" "public/images/originals/$filename"
  mv -- "$ROOT/backups/deleted-$id.tar.gz.tmp" "$ROOT/backups/deleted-$id.tar.gz"
  cp -- "$record" "$ROOT/state/deleting/$id.json"
  dirty; rm -- "$record"
fi
filename=$(jq -r .filename "$ROOT/state/deleting/$id.json")
publish
rm -f -- "$ROOT/public/images/originals/$filename" "$ROOT/public/images/thumbnails/$id.webp" "$ROOT/public/images/thumbnails/small/$id.webp" "$ROOT/state/deleting/$id.json"
log "Removed $id; restore with restore-backup.sh deleted-$id.tar.gz"
