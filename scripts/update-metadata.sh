#!/usr/bin/env bash
set -Eeuo pipefail
# Preserve a caller-relative patch path before the shared library enters ROOT.
if [[ $# == 2 && $2 != /* ]]; then set -- "$1" "$PWD/$2"; fi
source "$(dirname -- "$0")/lib.sh"
[[ ${1:-} == --help ]] && { echo 'Usage: update-metadata.sh ID patch.json — update title/description/category/tags/author/source/license/localizations'; exit 0; }
[[ $# == 2 ]] || die 'Expected ID and JSON patch; use --help'
init; lock; valid_id "$1"; record="$ROOT/state/records/$1.json"
[[ -f $record ]] || die 'Unknown ID'
[[ -f $2 && ! -L $2 ]] && (( $(stat -c '%s' -- "$2") <= 65536 )) && metadata_valid "$2" || die 'Invalid metadata patch'
snapshot
jq --slurpfile patch "$2" '. * ($patch[0] | with_entries(select(.value != null)))' "$record" > "$record.tmp"
dirty; mv -f -- "$record.tmp" "$record"; publish
