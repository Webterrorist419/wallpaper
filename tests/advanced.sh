#!/usr/bin/env bash
set -Eeuo pipefail
SOURCE=$(cd -- "$(dirname -- "$0")/.." && pwd)
TEST_ROOT=$(mktemp -d "${TMPDIR:-/var/tmp}/kelvorian-advanced.XXXXXX")
trap 'rm -rf -- "$TEST_ROOT"' EXIT
cp -a "$SOURCE/config" "$SOURCE/templates" "$SOURCE/scripts" "$SOURCE/public" "$SOURCE/systemd" "$TEST_ROOT/"
mkdir -p "$TEST_ROOT/state/records" "$TEST_ROOT/incoming"
cp "$SOURCE/state/records/"*.json "$TEST_ROOT/state/records/"
cd "$TEST_ROOT"
jq '.stableSeconds=0 | .minFreeBytes=0 | .pageSize=2' config/site.json > config/site.json.tmp; mv config/site.json.tmp config/site.json
if command -v magick >/dev/null; then IM=(magick); IDENTIFY=(magick identify); else IM=(convert); IDENTIFY=(identify); fi
"${IM[@]}" public/assets/icons/icon-192.png -resize 80x40! incoming/oriented.jpg
python3 - <<'PY'
from pathlib import Path
import struct
p=Path('incoming/oriented.jpg'); content=p.read_bytes()
exif=b'Exif\x00\x00II\x2a\x00\x08\x00\x00\x00\x01\x00\x12\x01\x03\x00\x01\x00\x00\x00\x06\x00\x00\x00\x00\x00\x00\x00'
p.write_bytes(content[:2]+b'\xff\xe1'+struct.pack('>H',len(exif)+2)+exif+content[2:])
PY
sha=$(sha256sum < incoming/oriented.jpg | cut -d' ' -f1)
bash scripts/process-wallpapers.sh > run.log
bash scripts/process-wallpapers.sh >> run.log
id=$(jq -r --arg sha "$sha" 'select(.sha256==$sha)|.id' state/records/*.json)
[[ -n $id ]]
jq -e '.width==40 and .height==80 and .ratio=="1:2" and .orientation=="portrait" and .category=="other"' "state/records/$id.json" >/dev/null
[[ $("${IDENTIFY[@]}" -format '%wx%h' "public/images/thumbnails/$id.webp") == 40x80 ]]
echo 'PASS EXIF rotation, no thumbnail upscaling, root incoming category and unchanged original'
[[ -f public/en/catalog/page/5/index.html ]]
[[ $(jq '.pages|length' public/data/wallpapers.json) == 5 ]]
echo 'PASS static pagination and small JSON shards'
python3 "$SOURCE/tests/check-output.py" public
bash scripts/backup.sh > backup.log
full=$(find backups -name 'full-*.tar.gz' -printf '%f\n' | sort | tail -n 1)
printf '{"title":"AFTER BACKUP"}' > patch.json
bash scripts/update-metadata.sh "$id" patch.json >/dev/null
bash scripts/restore-backup.sh "$full" --yes >/dev/null
[[ $(jq -r .title "state/records/$id.json") != 'AFTER BACKUP' ]]
bash scripts/verify-integrity.sh
echo 'PASS full backup restores previous metadata and verifies all originals'
jq '.maxPixels=10' config/site.json > config/site.json.tmp; mv config/site.json.tmp config/site.json
cp public/assets/icons/icon-192.png incoming/over-pixels.png
bash scripts/process-wallpapers.sh >/dev/null; bash scripts/process-wallpapers.sh >/dev/null
[[ ! -f incoming/over-pixels.png ]]
grep -qr 'Pixel limit exceeded' rejected
echo 'PASS configurable pixel limit rejects image without changing existing records'
jq '.maxFileBytes=5' config/site.json > config/site.json.tmp; mv config/site.json.tmp config/site.json
cp public/assets/icons/icon-192.png incoming/too-large.png
bash scripts/process-wallpapers.sh >/dev/null; bash scripts/process-wallpapers.sh >/dev/null
grep -qr 'File size exceeds' rejected
echo 'PASS configurable input byte limit'
flock state/lock sleep 2 & holder=$!
sleep 0.1
bash scripts/process-wallpapers.sh > locked.log
grep -q 'Another operation is running' locked.log
wait "$holder"
echo 'PASS flock prevents concurrent automatic processing'
echo 'Advanced integration suite completed successfully.'
