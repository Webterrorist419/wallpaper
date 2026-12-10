#!/usr/bin/env bash
set -Eeuo pipefail
source "$(dirname -- "$0")/lib.sh"
[[ ${1:-} == --help ]] && { echo 'Usage: process-wallpapers.sh — process completed uploads; no arguments'; exit 0; }
[[ $# == 0 ]] || die 'Unknown argument; use --help'
init; lock; image_tools
start=$SECONDS; found=0; published=0; duplicates=0; rejected=0; batchbytes=0
log 'Processing started'
[[ -f "$ROOT/state/config-hash" && $(cat "$ROOT/state/config-hash") == "$(config_hash)" ]] || dirty
if [[ -f "$ROOT/state/dirty" ]]; then publish; fi
cleanup_pending; cleanup_deleting
catalog
declare -A hashes=()
while IFS= read -r hash; do [[ -n $hash ]] && hashes[$hash]=1; done < <(jq -r '.[].sha256' "$ROOT/state/catalog.json")
snapshot_done=0
reject() {
  local file=$1 reason=$2 name target
  name=$(basename -- "$file"); target="$ROOT/rejected/$(openssl rand -hex 8)"
  mkdir "$target"
  mv -- "$file" "$target/$name"
  if [[ -f "$file.json" && ! -L "$file.json" ]]; then mv -- "$file.json" "$target/$name.json"; fi
  printf '%s\n' "$reason" > "$target/reason.txt"
  log "REJECT $(printf '%q' "$file"): $reason"
  rejected=$((rejected+1))
}
while IFS= read -r -d '' file; do
  name=$(basename -- "$file")
  [[ $name == .* || $name == *.json || $name == *.filepart ]] && continue
  ((found+=1))
  (( found <= $(cfg maxBatchFiles) )) || break
  [[ ! -L $file && -f $file && $(realpath -- "$file") == "$ROOT/incoming/"* ]] || continue
  # A producer should use .filepart and rename. Also require an unchanged size/mtime across timer runs.
  signature=$(stat -c '%s:%Y:%i' -- "$file")
  mtime=$(stat -c '%Y' -- "$file"); now=$(date +%s)
  (( now-mtime >= $(cfg stableSeconds) )) || continue
  observation="$ROOT/state/observed-$(printf '%s' "$file" | sha256sum | cut -d' ' -f1)"
  if [[ ! -f $observation ]] || [[ $(cat "$observation") != "$signature" ]]; then printf '%s' "$signature" > "$observation"; continue; fi
  bytes=$(stat -c '%s' -- "$file")
  if (( bytes == 0 || bytes > $(cfg maxFileBytes) )); then reject "$file" 'File size exceeds the configured limit, or file is empty'; rm -f "$observation"; continue; fi
  (( batchbytes+bytes <= $(cfg maxBatchBytes) )) || break
  free=$(df -PB1 "$ROOT" | awk 'END {print $4}')
  used=$(du -sb "$ROOT/public/images/originals" | cut -f1)
  if (( free < $(cfg minFreeBytes)+bytes*3 || used+bytes > $(cfg maxOriginalBytes) )); then log 'Insufficient space/quota; uploads retained'; break; fi
  # Magic bytes first: ImageMagick never receives a user-controlled pseudo-format or SVG/HTML input.
  magic=$(od -An -tx1 -N16 -- "$file" | tr -d ' \n')
  case "$magic" in
    ffd8ff*) coder=JPEG;;
    89504e470d0a1a0a*) coder=PNG;;
    52494646????????57454250*) coder=WEBP;;
    ????????6674797061766966*|????????6674797061766973*) coder=AVIF;;
    *) reject "$file" 'Unsupported signature (only JPEG, PNG, WebP, AVIF)'; rm -f "$observation"; continue;;
  esac
  # Prefix a known coder; absolute filenames are passed as one literal argument.
  if ! info=$(timeout "$LIMIT" "${IDENTIFY[@]}" -ping -format '%m %w %h %[orientation]' "$coder:${file}[0]" 2>/dev/null); then reject "$file" 'Cannot read image or codec is unavailable'; continue; fi
  read -r format width height exif <<< "$info"
  [[ $width =~ ^[0-9]+$ && $height =~ ^[0-9]+$ ]] || { reject "$file" 'Invalid dimensions'; continue; }
  if (( width*height > $(cfg maxPixels) || width<1 || height<1 )); then reject "$file" 'Pixel limit exceeded'; continue; fi
  hash=$(sha256sum < "$file" | cut -d' ' -f1)
  if [[ -v hashes[$hash] ]]; then reject "$file" "Duplicate SHA-256: $hash"; duplicates=$((duplicates+1)); rejected=$((rejected-1)); continue; fi
  metadata='{}'; sidecarHash=''
  if [[ -e "$file.json" ]]; then
    if [[ -L "$file.json" ]] || (( $(stat -c '%s' -- "$file.json") > 65536 )) || ! metadata_valid "$file.json"; then reject "$file" 'Invalid sidecar metadata'; continue; fi
    (( now-$(stat -c '%Y' -- "$file.json") >= $(cfg stableSeconds) )) || continue
    metadata=$(cat -- "$file.json"); sidecarHash=$(sha256sum < "$file.json" | cut -d' ' -f1)
  fi
  category=$(basename -- "$(dirname -- "$file")")
  jq -e --arg c "$category" 'any(.[]; .id == $c)' "$ROOT/config/categories.json" >/dev/null || category=other
  case "$format" in JPEG|JPG) ext=jpg;; PNG) ext=png;; WEBP) ext=webp;; AVIF|HEIC) ext=avif;; *) reject "$file" 'Decoded format is not supported'; continue;; esac
  id=$(random_id)
  original="$ROOT/public/images/originals/$id.$ext"
  if (( snapshot_done == 0 )); then snapshot; snapshot_done=1; fi
  cp -- "$file" "$ROOT/state/$id.$ext"
  if ! thumbnail "$ROOT/state/$id.$ext" "$id"; then rm -f -- "$ROOT/state/$id.$ext" "$ROOT/public/images/thumbnails/$id.webp" "$ROOT/public/images/thumbnails/small/$id.webp"; reject "$file" 'Full decoding/thumbnail generation failed'; continue; fi
  # Reject a source changed during processing; retain it for the next run.
  if [[ $(stat -c '%s:%Y:%i' -- "$file") != "$signature" || $(sha256sum < "$file" | cut -d' ' -f1) != "$hash" || $(sha256sum < "$ROOT/state/$id.$ext" | cut -d' ' -f1) != "$hash" ]]; then
    rm -f -- "$ROOT/state/$id.$ext" "$ROOT/public/images/thumbnails/$id.webp" "$ROOT/public/images/thumbnails/small/$id.webp"; continue
  fi
  chmod 0644 "$ROOT/state/$id.$ext"; mv -- "$ROOT/state/$id.$ext" "$original"
  # Display dimensions account for EXIF rotation; original bytes remain untouched.
  case "$exif" in LeftTop|RightTop|RightBottom|LeftBottom) t=$width; width=$height; height=$t;; esac
  orientation=landscape; (( width==height )) && orientation=square; (( width<height )) && orientation=portrait; (( width*10 >= height*23 )) && orientation=ultrawide
  a=$width; b=$height; while (( b )); do t=$((a%b)); a=$b; b=$t; done; ratio="$((width/a)):$((height/a))"
  neutral=${name%.*}; neutral=${neutral//_/ }; neutral=${neutral//-/ }
  jq -n --arg id "$id" --arg filename "$id.$ext" --arg title "$neutral · $width × $height" --arg category "$category" --arg ratio "$ratio" --arg orientation "$orientation" --arg format "$ext" --arg hash "$hash" --arg date "$(date -u +%FT%TZ)" --argjson w "$width" --argjson h "$height" --argjson bytes "$bytes" --argjson meta "$metadata" '
    {id:$id,filename:$filename,original:("/images/originals/"+$filename),thumbnail:("/images/thumbnails/"+$id+".webp"),thumbnailSmall:("/images/thumbnails/small/"+$id+".webp"),title:$title,description:"",category:$category,tags:[],width:$w,height:$h,ratio:$ratio,orientation:$orientation,format:$format,bytes:$bytes,sha256:$hash,publishedAt:$date,author:"",source:"",license:"",localizations:{}} * ($meta | with_entries(select(.value != null)))' > "$ROOT/state/records/$id.json.tmp"
  jq -n --arg source "$file" --arg sha256 "$hash" --arg sidecarHash "$sidecarHash" '{source:$source,sha256:$sha256,sidecarHash:$sidecarHash}' > "$ROOT/state/pending/$id.json"
  dirty
  mv -- "$ROOT/state/records/$id.json.tmp" "$ROOT/state/records/$id.json"
  hashes[$hash]=1; published=$((published+1)); batchbytes=$((batchbytes+bytes)); rm -f -- "$observation"
  log "READY $(printf '%q' "$name") -> $id ($format $width x $height)"
done < <(find -P "$ROOT/incoming" -maxdepth 2 -type f -print0 | sort -z)
if [[ -f "$ROOT/state/dirty" ]]; then publish; cleanup_pending; cleanup_deleting; fi
log "Finished: found=$found published=$published duplicates=$duplicates rejected=$rejected duration=$((SECONDS-start))s"
