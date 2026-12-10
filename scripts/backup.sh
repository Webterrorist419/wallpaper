#!/usr/bin/env bash
set -Eeuo pipefail
source "$(dirname -- "$0")/lib.sh"
[[ ${1:-} == --help ]] && { echo 'Usage: backup.sh — full backup of originals, private metadata, code, assets, templates, configuration'; exit 0; }
[[ $# == 0 ]] || die 'Unknown argument'
init; lock
free=$(df -PB1 "$ROOT" | awk 'END {print $4}')
required=$(du -sb "$ROOT/public/images/originals" "$ROOT/state/records" | awk '{n+=$1} END{print n}')
(( free > required+$(cfg minFreeBytes) )) || die 'Not enough free space for a full backup'
used=$(du -sb "$ROOT/backups" | cut -f1)
(( used+required < $(cfg maxBackupBytes) )) || die 'Backup quota exceeded; copy older backups off-server first'
target="$ROOT/backups/full-$(date -u +%Y%m%dT%H%M%S)-$(openssl rand -hex 3).tar.gz"
trap 'rm -f -- "$target.tmp"' EXIT
items=(public/images/originals state/records config templates scripts public/assets systemd)
[[ ! -d "$ROOT/deploy" ]] || items+=(deploy)
[[ ! -f "$ROOT/install.sh" ]] || items+=(install.sh)
tar -czf "$target.tmp" -C "$ROOT" "${items[@]}"
mv -- "$target.tmp" "$target"
mapfile -t archives < <(find "$ROOT/backups" -maxdepth 1 -name 'full-*.tar.gz' -printf '%f\n' | sort -r)
for ((i=$(cfg fullBackups); i<${#archives[@]}; i++)); do rm -f -- "$ROOT/backups/${archives[i]}"; done
log "Backup created: $(basename "$target")"
