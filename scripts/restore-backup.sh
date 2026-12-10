#!/usr/bin/env bash
set -Eeuo pipefail
source "$(dirname -- "$0")/lib.sh"
[[ ${1:-} == --help ]] && { echo 'Usage: restore-backup.sh ARCHIVE.tar.gz [--yes] — restore data from a trusted archive in backups/; code/config are not overwritten'; exit 0; }
[[ $# == 1 || ( $# == 2 && $2 == --yes ) ]] || die 'Expected archive basename [--yes]'
[[ $1 =~ ^(full-|metadata-|deleted-)[a-zA-Z0-9-]+\.tar\.gz$ ]] || die 'Only a basename of a local backup is accepted'
init; lock; image_tools
archive="$ROOT/backups/$1"; [[ -f $archive && ! -L $archive ]] || die 'Backup not found'
if [[ ${2:-} != --yes ]]; then read -r -p 'Restore archived records? Type RESTORE: ' answer; [[ $answer == RESTORE ]] || exit 1; fi
stage=$(mktemp -d "$ROOT/state/restore.XXXXXX"); trap 'rm -rf -- "$stage"' EXIT
free=$(df -PB1 "$ROOT" | awk 'END {print $4}')
required=$(tar -tvzf "$archive" | awk 'substr($1,1,1)=="-"{n+=$3}END{printf "%.0f",n}')
(( free > required*2+$(cfg minFreeBytes) )) || die 'Insufficient space to unpack and restore'
# Never extract paths outside the staging directory; never allow links/devices in an archive.
while IFS= read -r path; do
  [[ $path != /* && $path != *../* && $path != .. && $path != *$'\n'* ]] || die 'Unsafe archive path'
done < <(tar -tzf "$archive")
if tar -tvzf "$archive" | awk 'substr($1,1,1)!="-" && substr($1,1,1)!="d" {bad=1} END {exit !bad}'; then die 'Links and special files are not allowed in backups'; fi
tar -xzf "$archive" -C "$stage" --no-same-owner --no-same-permissions
[[ -d "$stage/state/records" ]] || die 'No records in backup'
find "$stage/state/records" -type f -name '*.json' -print0 | xargs -0 -r cat | jq -s '.' > "$stage/restored-catalog.json"
jq -e --slurpfile cats "$ROOT/config/categories.json" -f "$ROOT/templates/validate-records.jq" "$stage/restored-catalog.json" >/dev/null || die 'Backup metadata does not match the current schema/categories'
while IFS= read -r -d '' record; do
  id=$(jq -er .id "$record"); valid_id "$id"
  filename=$(jq -er .filename "$record")
  [[ $filename =~ ^[A-Za-z0-9]{16}\.(jpg|png|webp|avif)$ && $filename == "$id."* && $(basename "$record") == "$id.json" ]] || die 'Invalid record in backup'
  jq -e --arg id "$id" --arg filename "$filename" '.original == ("/images/originals/"+$filename) and .thumbnail == ("/images/thumbnails/"+$id+".webp") and (.sha256|test("^[a-f0-9]{64}$")) and (.width|type=="number") and (.height|type=="number")' "$record" >/dev/null || die 'Invalid record paths'
  original="$stage/public/images/originals/$filename"
  [[ -f $original ]] || original="$ROOT/public/images/originals/$filename"
  [[ -f $original && $(sha256sum -- "$original" | cut -d' ' -f1) == "$(jq -r .sha256 "$record")" ]] || die "Missing or corrupt original: $id; use a full/deleted backup"
done < <(find "$stage/state/records" -type f -name '*.json' -print0)
free=$(df -PB1 "$ROOT" | awk 'END {print $4}'); need=$(du -sb "$stage" | cut -f1)
(( free > need+$(cfg minFreeBytes) )) || die 'Insufficient space to restore'
snapshot
# A full/metadata archive replaces the catalog; a deleted-image archive merges one record.
if [[ $1 != deleted-* ]]; then
  cp -a -- "$ROOT/state/records" "$stage/previous-records"
fi
while IFS= read -r -d '' record; do
  id=$(jq -r .id "$record"); filename=$(jq -r .filename "$record")
  if [[ -f "$stage/public/images/originals/$filename" ]]; then
    cp -- "$stage/public/images/originals/$filename" "$ROOT/public/images/originals/.$filename.tmp"
    chmod 0644 "$ROOT/public/images/originals/.$filename.tmp"
    mv -f -- "$ROOT/public/images/originals/.$filename.tmp" "$ROOT/public/images/originals/$filename"
  fi
  thumbnail "$ROOT/public/images/originals/$filename" "$id"
done < <(find "$stage/state/records" -type f -name '*.json' -print0)
dirty
if [[ $1 != deleted-* ]]; then
  find "$ROOT/state/records" -maxdepth 1 -type f -name '*.json' -delete
fi
find "$stage/state/records" -maxdepth 1 -type f -name '*.json' -exec cp -- '{}' "$ROOT/state/records/" \;
publish
log 'Restored data and regenerated site. Unreferenced files are retained; inspect verify-integrity.sh.'
