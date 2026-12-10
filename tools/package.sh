#!/usr/bin/env bash
# Development release packager; deliberately excludes private runtime state/backups/uploads.
set -Eeuo pipefail
[[ ${1:-} == --help ]] && { echo 'Usage: package.sh [absolute-output.tar.gz] — package code, built pages and bundled sample records'; exit 0; }
[[ $# -le 1 ]] || { echo 'Too many arguments' >&2; exit 1; }
SOURCE=$(cd -- "$(dirname -- "$0")/.." && pwd)
target=${1:-"$SOURCE/../kelvorian-wallpapers.tar.gz"}
[[ $target == /* && $target == *.tar.gz ]] || { echo 'Expected absolute .tar.gz path' >&2; exit 1; }
stage=$(mktemp -d "${TMPDIR:-/var/tmp}/kelvorian-package.XXXXXX"); trap 'rm -rf -- "$stage"' EXIT
release="$stage/kelvorian-wallpapers"
mkdir "$release"
for path in config templates scripts public systemd deploy install.sh docs tests tools README.md NOTICE.md TEST-REPORT.md .gitignore; do cp -a -- "$SOURCE/$path" "$release/"; done
mkdir -p "$release"/{state/records,state/pending,state/deleting,incoming,rejected,backups,logs}
cp -- "$SOURCE/state/records/"*.json "$release/state/records/"
while IFS= read -r cat; do mkdir "$release/incoming/$cat"; done < <(jq -r '.[].id' "$SOURCE/config/categories.json")
find "$release" -type d -exec chmod 0755 '{}' +
find "$release" -type f -exec chmod 0644 '{}' +
find "$release/config" "$release/state" -type d -exec chmod 0750 '{}' +
find "$release/config" "$release/state" -type f -exec chmod 0640 '{}' +
chmod 0750 "$release"/scripts/*.sh "$release"/tools/*.sh "$release"/tests/*.sh
chmod 0755 "$release/install.sh"
tar --owner=0 --group=0 -czf "$target.tmp" -C "$stage" kelvorian-wallpapers
mv -f -- "$target.tmp" "$target"
printf 'Release: %s\n' "$target"
