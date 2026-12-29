#!/usr/bin/env bash
set -euo pipefail
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
cd "$(dirname "$0")"
source <(sed -n '/^rotate_update_archives() {/,/^}/p' scripts/manage.sh)
mkdir "$tmp/archives"
old=$tmp/archives/before-update-20261229T000000Z-10.tar.gz
latest=$tmp/archives/before-update-20261229T000001Z-11.tar.gz
touch -d yesterday "$old"
touch "$tmp/archives/manual.tar.gz"
ln -s "$old" "$tmp/archives/before-update-20261229T000000Z-12.tar.gz"
touch "$latest"
if rotate_update_archives "$latest" 2>/dev/null; then exit 1;fi
test -f "$old"
touch "$tmp/cloud.sh"
tar -czf "$latest" -C "$tmp" cloud.sh
rotate_update_archives "$latest"
test ! -f "$old"
test -f "$latest"
test -L "$tmp/archives/before-update-20261229T000000Z-12.tar.gz"
test -f "$tmp/archives/manual.tar.gz"
echo "Wallpaper OK"
