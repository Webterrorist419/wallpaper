#!/usr/bin/env bash
set -Eeuo pipefail
source "$(dirname -- "$0")/lib.sh"
[[ ${1:-} == --help ]] && { echo 'Usage: generate-site.sh — regenerate static output from private records'; exit 0; }
init
[[ ${1:-} == --internal ]] || { [[ $# == 0 ]] || die 'Unknown argument'; lock; }
catalog
stage=$(mktemp -d "$ROOT/state/build.XXXXXX")
trap 'rm -rf -- "$stage"' EXIT
# Render everything before touching live HTML. Template errors leave the current site intact.
revision=$(cat "$ROOT/state/catalog.json" "$CONFIG" "$ROOT/config/categories.json" "$ROOT/config/i18n.json" | sha256sum | cut -c1-16)
jq -nr --arg revision "$revision" --slurpfile site "$CONFIG" --slurpfile cats "$ROOT/config/categories.json" --slurpfile i18n "$ROOT/config/i18n.json" --slurpfile catalog "$ROOT/state/catalog.json" -f "$ROOT/templates/render.jq" > "$stage/output.tsv"
while IFS=$'\t' read -r path content; do
  [[ $path =~ ^[a-zA-Z0-9/._-]+$ && $path != *..* && $path != /* ]] || die 'Unsafe generated path'
  mkdir -p -- "$stage/$(dirname -- "$path")"
  printf '%s' "$content" | base64 -d > "$stage/$path"
done < "$stage/output.tsv"
rm "$stage/output.tsv"
[[ -s "$stage/index.html" && -s "$stage/sitemap.xml" && -s "$stage/data/wallpapers.json" ]] || die 'Incomplete build'
find "$stage" -type f -printf '%P\n' | sort > "$stage/manifest"
dirty
# Images already exist. Install pages first, data second, sitemap last. rename(2) is atomic per file.
for group in pages data sitemap; do
  while IFS= read -r path; do
    [[ $path == manifest ]] && continue
    case "$group:$path" in
      pages:data/*|pages:sitemap*|data:sitemap*) continue;;
      data:data/*|sitemap:sitemap*) ;;
      data:*|sitemap:*) continue;;
    esac
    install -d -m 0755 -- "$ROOT/public/$(dirname -- "$path")"
    if [[ -f "$ROOT/public/$path" ]] && cmp -s -- "$stage/$path" "$ROOT/public/$path"; then continue; fi
    chmod 0644 "$stage/$path"
    mv -f -- "$stage/$path" "$ROOT/public/$path"
  done < "$stage/manifest"
done
if [[ -f "$ROOT/state/generated-files" ]]; then
  while IFS= read -r stale; do
    [[ $stale =~ ^[a-zA-Z0-9/._-]+$ && $stale != *..* && $stale != /* && $stale != assets/* && $stale != images/* ]] || continue
    rm -f -- "$ROOT/public/$stale"
  done < <(comm -23 "$ROOT/state/generated-files" "$stage/manifest")
fi
mv -f -- "$stage/manifest" "$ROOT/state/generated-files"
config_hash > "$ROOT/state/config-hash"
rm -f -- "$ROOT/state/dirty"
log "Site generated: $(jq length "$ROOT/state/catalog.json") wallpapers; $(cfg languages | jq length) languages"
