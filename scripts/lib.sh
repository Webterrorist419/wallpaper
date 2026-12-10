#!/usr/bin/env bash
# Shared operations. Configuration is JSON data, never sourced as shell code.
set -Eeuo pipefail
umask 0027
ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
export ROOT
# runuser/sudo may inherit an inaccessible cwd such as /root. GNU find
# restores its starting directory even for absolute paths, so leave it first.
cd -- "$ROOT"
CONFIG="$ROOT/config/site.json"
cfg() { jq -er --arg key "$1" '.[$key]' "$CONFIG"; }
log() { printf '%s %s\n' "$(date -u +%FT%TZ)" "$*"; }
die() { log "ERROR: $*" >&2; exit 1; }
init() {
  for cmd in jq flock openssl sha256sum timeout base64; do command -v "$cmd" >/dev/null || die "Missing dependency: $cmd"; done
  mkdir -p "$ROOT"/{state/records,state/pending,state/deleting,logs,backups,rejected,incoming,public/images/originals,public/images/thumbnails/small}
  chmod 0755 "$ROOT/public/images/thumbnails/small"
  [[ ! -L "$ROOT/incoming" && ! -L "$ROOT/state" && ! -L "$ROOT/public" ]] || die 'Symlinked data roots are not supported'
  jq -e '.origin | test("^https://[a-zA-Z0-9.-]+$")' "$CONFIG" >/dev/null || die 'Invalid origin'
  jq -e --slurpfile translations "$ROOT/config/i18n.json" '
    all(.pageSize,.thumbnailWidth,.thumbnailSmallWidth,.thumbnailQuality,.maxFileBytes,.maxPixels,.maxBatchFiles,.maxBatchBytes,.maxOriginalBytes,.commandTimeout,.metadataBackups,.fullBackups,.maxBackupBytes; type=="number" and floor==. and .>0 and .<=1099511627776) and
    all(.stableSeconds,.minFreeBytes; type=="number" and floor==. and .>=0 and .<=1000000000000000) and
    .pageSize<=100 and .thumbnailQuality<=100 and .thumbnailSmallWidth<.thumbnailWidth and
    (.languages|type=="array" and length>0 and index("en")!=null and all(.[]; . as $l | test("^[a-z]{2}$") and ($translations[0][$l]!=null))) and
    (.mainSite|test("^https://[a-zA-Z0-9.-]+$")) and (.contactUrl|test("^https://[^\\s]+$"))' "$CONFIG" >/dev/null || die 'Invalid site configuration'
  jq -e 'type=="array" and all(.[]; (.id | test("^[a-z][a-z0-9-]*$")) and (.names|type=="object" and (.en|type=="string" and length>0) and all(.[];type=="string"))) and (map(.id)|length == (unique|length)) and any(.[]; .id=="other")' "$ROOT/config/categories.json" >/dev/null || die 'Invalid categories'
}
lock() {
  exec 9>"$ROOT/state/lock"
  if [[ $(basename -- "$0") == process-wallpapers.sh ]]; then flock -n 9 || { log 'Another operation is running'; exit 0; };
  else flock 9; fi
}
image_tools() {
  # shellcheck disable=SC2034
  if command -v magick >/dev/null; then IM=(magick); IDENTIFY=(magick identify); else IM=(convert); IDENTIFY=(identify); fi
  command -v "${IM[0]}" >/dev/null || die 'ImageMagick is required'
  export MAGICK_CONFIGURE_PATH="$ROOT/config/imagemagick${MAGICK_CONFIGURE_PATH:+:$MAGICK_CONFIGURE_PATH}"
  export MAGICK_MEMORY_LIMIT=256MiB MAGICK_MAP_LIMIT=512MiB MAGICK_DISK_LIMIT=1GiB MAGICK_THREAD_LIMIT=2
  LIMIT=$(cfg commandTimeout)
}
valid_id() { [[ ${1:-} =~ ^[A-Za-z0-9]{16}$ ]] || die 'ID must contain exactly 16 ASCII letters/digits'; }
random_id() {
  local id
  while :; do
    id=$(openssl rand -base64 48 | tr -dc 'A-Za-z0-9' | cut -c1-16)
    [[ ${#id} == 16 ]] || continue
    [[ ! -e "$ROOT/state/records/$id.json" && ! -e "$ROOT/public/images/thumbnails/$id.webp" ]] || continue
    compgen -G "$ROOT/public/images/originals/$id.*" >/dev/null && continue
    printf '%s' "$id"; return
  done
}
catalog() {
  local list
  list=$(mktemp "$ROOT/state/.catalog.XXXXXX")
  find "$ROOT/state/records" -maxdepth 1 -type f -name '*.json' -print0 | sort -z | xargs -0 -r cat > "$list"
  jq -s 'sort_by(.publishedAt) | reverse' "$list" > "$ROOT/state/catalog.json.tmp"
  jq -e --slurpfile cats "$ROOT/config/categories.json" -f "$ROOT/templates/validate-records.jq" "$ROOT/state/catalog.json.tmp" >/dev/null || die 'Invalid private records; current public catalog is retained'
  mv -f -- "$ROOT/state/catalog.json.tmp" "$ROOT/state/catalog.json"
  rm -f -- "$list"
}
snapshot() {
  local target free used required
  free=$(df -PB1 "$ROOT" | awk 'END {print $4}')
  used=$(du -sb "$ROOT/backups" | cut -f1)
  required=$(du -sb "$ROOT/state/records" "$ROOT/config" | awk '{n+=$1} END{print n}')
  (( free > required+$(cfg minFreeBytes) && used+required < $(cfg maxBackupBytes) )) || die 'Insufficient space or backup quota for metadata snapshot'
  target="$ROOT/backups/metadata-$(date -u +%Y%m%dT%H%M%S)-$(openssl rand -hex 3).tar.gz"
  tar -czf "$target.tmp" -C "$ROOT" state/records config
  mv -- "$target.tmp" "$target"
  local -a archives=()
  mapfile -t archives < <(find "$ROOT/backups" -maxdepth 1 -name 'metadata-*.tar.gz' -printf '%f\n' | sort -r)
  local i
  for ((i=$(cfg metadataBackups); i<${#archives[@]}; i++)); do rm -f -- "$ROOT/backups/${archives[i]}"; done
}
dirty() { touch "$ROOT/state/dirty"; }
config_hash() { find "$ROOT/config" "$ROOT/templates" -type f -print0 | sort -z | xargs -0 sha256sum | sha256sum | cut -d' ' -f1; }
thumbnail() {
  local original=$1 id=$2 size
  for size in "$(cfg thumbnailWidth)" "$(cfg thumbnailSmallWidth)"; do
    local variant=''
    [[ $size == "$(cfg thumbnailSmallWidth)" ]] && variant='/small'
    timeout "$LIMIT" "${IM[@]}" "${original}[0]" -auto-orient -strip -resize "${size}x${size}>" -quality "$(cfg thumbnailQuality)" "webp:$ROOT/public/images/thumbnails$variant/.$id.tmp" || return 1
    chmod 0644 "$ROOT/public/images/thumbnails$variant/.$id.tmp" || return 1
    mv -f -- "$ROOT/public/images/thumbnails$variant/.$id.tmp" "$ROOT/public/images/thumbnails$variant/$id.webp" || return 1
  done
}
metadata_valid() {
  jq -e --slurpfile cats "$ROOT/config/categories.json" '
    type == "object" and all(keys[]; IN("title","description","category","tags","author","source","license","localizations")) and
    all(.title?,.description?,.author?,.source?,.license?; . == null or (type == "string" and length <= 4000)) and (.title == null or (.title|length>0)) and
    (.category == null or (.category as $c | any($cats[0][]; .id == $c))) and
    (.tags == null or (.tags | type == "array" and length <= 100 and all(.[]; type == "string" and length <= 200))) and
    (.source == null or .source == "" or (.source | test("^https://[^\\s]+$"))) and
    (.localizations == null or (.localizations | type == "object" and all(.[]; type == "object" and all(keys[]; IN("title","description")) and all(.[]; type == "string" and length <= 4000))))' "$1" >/dev/null
}
publish() { bash "$ROOT/scripts/generate-site.sh" --internal; }
cleanup_pending() {
  local receipt source hash sidecar id
  while IFS= read -r -d '' receipt; do
    source=$(jq -r '.source' "$receipt"); hash=$(jq -r '.sha256' "$receipt")
    id=$(basename "$receipt" .json); valid_id "$id"
    # A kill between receipt creation and record commit must never delete the upload.
    if [[ ! -f "$ROOT/state/records/$id.json" ]] || [[ $(jq -r .sha256 "$ROOT/state/records/$id.json") != "$hash" ]]; then rm -f -- "$receipt"; continue; fi
    case "$source" in "$ROOT/incoming/"*) ;; *) die 'Invalid pending source';; esac
    if [[ -f $source && ! -L $source ]] && [[ $(realpath -- "$source") == "$ROOT/incoming/"* ]] && [[ $(sha256sum < "$source" | cut -d' ' -f1) == "$hash" ]]; then
      rm -f -- "$source"
      sidecar="$source.json"
      if [[ -f $sidecar && ! -L $sidecar ]] && [[ $(sha256sum < "$sidecar" | cut -d' ' -f1) == "$(jq -r '.sidecarHash' "$receipt")" ]]; then rm -f -- "$sidecar"; fi
    fi
    rm -f -- "$receipt"
  done < <(find "$ROOT/state/pending" -type f -name '*.json' -print0)
}
cleanup_deleting() {
  local record id filename
  while IFS= read -r -d '' record; do
    id=$(jq -r .id "$record"); valid_id "$id"
    [[ -f "$ROOT/state/records/$id.json" ]] && continue
    filename=$(jq -r .filename "$record")
    [[ $filename =~ ^[A-Za-z0-9]{16}\.(jpg|png|webp|avif)$ && $filename == "$id."* ]] || die 'Invalid deletion receipt'
    rm -f -- "$ROOT/public/images/originals/$filename" "$ROOT/public/images/thumbnails/$id.webp" "$ROOT/public/images/thumbnails/small/$id.webp" "$record"
  done < <(find "$ROOT/state/deleting" -type f -name '*.json' -print0)
}
if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  [[ ${1:-} == --help ]] && { echo 'Shared Bash library. Source this file from the management scripts; it has no standalone operations.'; exit 0; }
  die 'This is a shared library, not a standalone command; use --help'
fi
