#!/usr/bin/env bash
# Regression: dropped-privilege commands must not retain an inaccessible cwd.
set -Eeuo pipefail
SOURCE=$(cd -- "$(dirname -- "$0")/.." && pwd -P)
(( EUID==0 )) || { echo 'Run this privilege-boundary regression with sudo.' >&2; exit 1; }
stage=$(mktemp -d /var/tmp/wallpaper-cwd.XXXXXX)
trap 'cd /; rm -rf -- "$stage"' EXIT
chmod 0755 "$stage"
mkdir "$stage/project" "$stage/private"
chmod 0700 "$stage/private"
cp -a -- "$SOURCE/config" "$SOURCE/templates" "$SOURCE/scripts" "$SOURCE/public" "$stage/project/"
mkdir -p "$stage/project/state/records"
cp -- "$SOURCE/state/records/"*.json "$stage/project/state/records/"
uid=$(id -u nobody); gid=$(id -g nobody)
chown -R "$uid:$gid" "$stage/project"
cd "$stage/private"
if runuser -u nobody -- test -x .; then echo 'FAIL: test cwd must be inaccessible'; exit 1; fi
runuser -u nobody -- bash "$stage/project/scripts/check-dependencies.sh" > "$stage/codecs.log" 2>&1
runuser -u nobody -- bash "$stage/project/scripts/rebuild-catalog.sh" > "$stage/rebuild.log" 2>&1
[[ -s "$stage/project/public/en/index.html" ]]
runuser -u nobody -- bash "$stage/project/scripts/verify-integrity.sh" > "$stage/integrity.log" 2>&1
if grep -Ei 'failed to restore initial working directory|permission denied' "$stage/"*.log; then exit 1; fi
grep -q 'Site generated:' "$stage/rebuild.log"
echo 'PASS unprivileged codec check, rebuild and find traversal from inaccessible inherited cwd'
mkdir "$stage/external"; chmod 0755 "$stage/external"
printf '{"title":"Caller-relative metadata patch"}\n' > "$stage/external/patch.json"
chmod 0644 "$stage/external/patch.json"
record=$(find "$stage/project/state/records" -name '*.json' -print -quit)
id=$(jq -r .id "$record")
cd "$stage/external"
runuser -u nobody -- bash "$stage/project/scripts/update-metadata.sh" "$id" patch.json > "$stage/update.log" 2>&1
[[ $(jq -r .title "$record") == 'Caller-relative metadata patch' ]]
echo 'PASS caller-relative metadata patch survives the shared working-directory change'
