#!/usr/bin/env bash
# Real codec/filesystem integration tests. Never run against production data.
set -Eeuo pipefail
SOURCE=$(cd -- "$(dirname -- "$0")/.." && pwd)
TEST_ROOT=$(mktemp -d "${TMPDIR:-/var/tmp}/kelvorian-test.XXXXXX")
trap 'rm -rf -- "$TEST_ROOT"' EXIT
cp -a "$SOURCE/config" "$SOURCE/templates" "$SOURCE/scripts" "$SOURCE/public" "$SOURCE/systemd" "$TEST_ROOT/"
mkdir -p "$TEST_ROOT/state/records" "$TEST_ROOT/incoming/space"
find "$TEST_ROOT/public/images" -type f -delete
cd "$TEST_ROOT"
jq '.stableSeconds=0 | .minFreeBytes=0' config/site.json > config/site.json.tmp; mv config/site.json.tmp config/site.json
IM=magick; command -v magick >/dev/null || IM=convert
pass() { printf 'PASS %s\n' "$1"; }
count() { find state/records -name '*.json' | wc -l; }
run() { bash scripts/process-wallpapers.sh > "$TEST_ROOT/run.log" 2>&1 || { cat "$TEST_ROOT/run.log"; return 1; }; }
configset() { jq "$1" config/site.json > config/site.json.tmp; mv config/site.json.tmp config/site.json; }
for format in jpg png webp; do "$IM" public/assets/icons/icon-192.png -resize 64x32! "incoming/space/test.$format"; done
cp config/fixtures/codec.avif incoming/space/test.avif
printf '<svg xmlns="http://www.w3.org/2000/svg"/>' > incoming/reject.svg
printf '\211PNG\r\n\032\ncorrupt' > incoming/broken.png
cp public/assets/icons/icon-192.png incoming/upload.png.filepart
ln -s "$SOURCE/public/assets/icons/icon-192.png" incoming/link.png
cat > incoming/space/test.jpg.json <<'JSON'
{"title":"<script>alert(1)</script> & \"image\"","description":"Safe <b>text</b>","localizations":{"ru":{"title":"Тестовые обои"}},"author":"A & B","license":"CC0"}
JSON
run; [[ $(count) == 0 ]]; pass 'Uploads require two unchanged observations; filepart/symlink ignored'
run; [[ $(count) == 4 ]]; pass 'JPEG PNG WebP AVIF decoded and batch published'
[[ -f incoming/upload.png.filepart && -L incoming/link.png ]]
[[ $(find rejected -name reason.txt | wc -l) == 2 ]]; pass 'Corrupt PNG and SVG rejected'
jq -s -e 'all(.[]; (.id|test("^[A-Za-z0-9]{16}$")) and .category=="space" and .width==64 and .height==32)' state/records/*.json >/dev/null
pass 'Random IDs, dimensions, category and original format stored'
id=$(jq -r 'select(.format=="jpg")|.id' state/records/*.json)
grep -q '&lt;script&gt;' "public/en/wallpaper/$id/index.html"
! grep -q '<script>alert' "public/en/wallpaper/$id/index.html"
grep -q 'Тестовые обои' "public/ru/wallpaper/$id/index.html"; pass 'HTML escaping and localized image metadata'
original=$(jq -r .original "state/records/$id.json")
cp "public$original" incoming/duplicate.jpg
run; run; [[ $(count) == 4 ]]; pass 'SHA-256 duplicate not published'
mtime=$(stat -c '%Y' public/en/index.html); sleep 1; run
[[ $(stat -c '%Y' public/en/index.html) == "$mtime" ]]; pass 'Idle run does not regenerate HTML'
ids=$(jq -r .id state/records/*.json | sort)
bash scripts/rebuild-catalog.sh >/dev/null
[[ $(jq -r .id state/records/*.json | sort) == "$ids" ]]; pass 'Rebuild preserves identifiers'
printf '{"category":"abstract","title":"Changed","tags":["test"]}' > patch.json
bash scripts/update-metadata.sh "$id" patch.json >/dev/null
[[ $(jq -r .category "state/records/$id.json") == abstract ]]; pass 'Metadata and category update regenerate pages'
printf '{"source":"javascript:alert(1)"}' > patch.json
if bash scripts/update-metadata.sh "$id" patch.json >/dev/null 2>&1; then echo 'FAIL unsafe source'; exit 1; fi
pass 'Unsafe links rejected'
configset '.minFreeBytes=999999999999999'; "$IM" public/assets/icons/icon-192.png -resize 71x31! incoming/lowspace.png
run; run; [[ -f incoming/lowspace.png && $(count) == 4 ]]; pass 'Low disk space preserves upload and catalog'
rm incoming/lowspace.png; configset '.minFreeBytes=0'
# Force a generator failure after metadata commit. Retry must recover without ID changes.
"$IM" public/assets/icons/icon-192.png -resize 72x31! 'incoming/$(touch HACKED).png'
run
cp templates/render.jq templates/render.saved
printf '\ninvalid jq !!!\n' >> templates/render.jq
# Mark config as current to make the failure occur after processing, not during startup.
source scripts/lib.sh; config_hash > state/config-hash
if run >/dev/null 2>&1; then echo 'FAIL expected generator failure'; exit 1; fi
[[ -f 'incoming/$(touch HACKED).png' && ! -f HACKED && $(count) == 5 && -f state/dirty ]]
new_ids=$(jq -r .id state/records/*.json | sort)
mv templates/render.saved templates/render.jq
run
[[ ! -f 'incoming/$(touch HACKED).png' && $(jq -r .id state/records/*.json | sort) == "$new_ids" ]]; pass 'Interrupted publication recovers; hostile filename never executed'
bash scripts/remove-wallpaper.sh "$id" --yes >/dev/null
[[ $(count) == 4 && ! -f "public/en/wallpaper/$id/index.html" && ! -f "public$original" ]]; pass 'Deletion removes all pages and original after backup'
bash scripts/restore-backup.sh "deleted-$id.tar.gz" --yes >/dev/null
[[ $(count) == 5 && -f "public$original" ]]; pass 'Deleted image restored with same ID'
bash scripts/verify-integrity.sh; pass 'SHA-256 and orphan integrity audit'
for sitemap in public/sitemap*.xml; do xmllint --noout "$sitemap"; done; pass 'All sitemap XML is well formed'
for script in scripts/*.sh; do bash "$script" --help >/dev/null; done; pass 'Every script supports --help'
printf 'Integration suite completed successfully.\n'
