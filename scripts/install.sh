#!/usr/bin/env bash
set -Eeuo pipefail
SOURCE=$(cd -- "$(dirname -- "$0")/.." && pwd -P)
if [[ ${1:-} == --help ]]; then
  echo 'Usage: sudo bash scripts/install.sh [--with-examples] [--origin https://domain]'
  echo 'Low-level static publisher installer. For nginx.org + HTTPS + Russian menu, use the root install.sh.'
  exit 0
fi
examples=0; origin=''
while (( $# )); do
  case $1 in --with-examples) examples=1;; --origin) shift; [[ $# -gt 0 ]] || exit 1; origin=$1;; *) echo 'Unknown argument; use --help' >&2; exit 1;; esac
  shift
done
[[ -z $origin || $origin =~ ^https://[a-zA-Z0-9.-]+$ ]] || { echo 'Invalid origin' >&2; exit 1; }
[[ $EUID == 0 ]] || { echo 'Run as root' >&2; exit 1; }
DEST=/var/www/wallpapers
[[ $SOURCE != "$DEST" ]] || { echo 'Run installer from an unpacked release outside /var/www/wallpapers' >&2; exit 1; }
for path in "$DEST" "$DEST/public" "$DEST/state" "$DEST/config"; do [[ ! -L $path ]] || { echo "Refusing symlink: $path" >&2; exit 1; }; done
apt-get update
apt-get install -y imagemagick jq openssl util-linux coreutils findutils tar gzip
getent passwd kelvorian-wallpapers >/dev/null || useradd --system --home-dir "$DEST" --shell /usr/sbin/nologin kelvorian-wallpapers
install -d -m 0755 "$DEST" "$DEST/public"
chown kelvorian-wallpapers:kelvorian-wallpapers "$DEST/public"
install -d -o kelvorian-wallpapers -g kelvorian-wallpapers -m 0750 "$DEST/state" "$DEST/state/records" "$DEST/state/pending" "$DEST/state/deleting" "$DEST/rejected" "$DEST/backups" "$DEST/logs"
install -d -o kelvorian-wallpapers -g kelvorian-wallpapers -m 2770 "$DEST/incoming"
install -d -o kelvorian-wallpapers -g kelvorian-wallpapers -m 0755 "$DEST/public/images" "$DEST/public/images/originals" "$DEST/public/images/thumbnails" "$DEST/public/images/thumbnails/small"
# Stop the timer and wait for an in-progress publication before replacing program files.
systemctl stop kelvorian-wallpapers.timer 2>/dev/null || true
exec 9>"$DEST/state/lock"; chown kelvorian-wallpapers:kelvorian-wallpapers "$DEST/state/lock"; chmod 0640 "$DEST/state/lock"; flock 9
for dir in scripts templates systemd; do
  install -d -m 0750 -o root -g kelvorian-wallpapers "$DEST/$dir"
  cp -a --no-preserve=mode,ownership -- "$SOURCE/$dir/." "$DEST/$dir/"
  chown -R root:kelvorian-wallpapers "$DEST/$dir"
  find "$DEST/$dir" -type d -exec chmod 0750 '{}' +
  find "$DEST/$dir" -type f -exec chmod 0640 '{}' +
done
chmod 0750 "$DEST"/scripts/*.sh
install -d -o root -g kelvorian-wallpapers -m 0750 "$DEST/config" "$DEST/config/imagemagick"
for file in site.json categories.json i18n.json; do
  if [[ ! -f "$DEST/config/$file" ]]; then install -m 0640 -o root -g kelvorian-wallpapers "$SOURCE/config/$file" "$DEST/config/$file";
  else install -m 0640 -o root -g kelvorian-wallpapers "$SOURCE/config/$file" "$DEST/config/$file.dist"; fi
done
if [[ -n $origin ]]; then
  jq --arg origin "$origin" '.origin=$origin' "$DEST/config/site.json" > "$DEST/config/site.json.tmp"
  chown root:kelvorian-wallpapers "$DEST/config/site.json.tmp"; chmod 0640 "$DEST/config/site.json.tmp"
  mv -f -- "$DEST/config/site.json.tmp" "$DEST/config/site.json"
fi
install -m 0640 -o root -g kelvorian-wallpapers "$SOURCE/config/imagemagick/policy.xml" "$DEST/config/imagemagick/policy.xml"
install -d -m 0750 -o root -g kelvorian-wallpapers "$DEST/config/fixtures"
install -m 0640 -o root -g kelvorian-wallpapers "$SOURCE/config/fixtures/codec.avif" "$DEST/config/fixtures/codec.avif"
cp -a -- "$SOURCE/public/assets" "$DEST/public/"
chown -R root:root "$DEST/public/assets"
find "$DEST/public/assets" -type d -exec chmod 0755 '{}' +
find "$DEST/public/assets" -type f -exec chmod 0644 '{}' +
install -m 0644 "$SOURCE/public/favicon.ico" "$DEST/public/favicon.ico"
if (( examples )); then
  if find "$DEST/state/records" -name '*.json' -print -quit | grep -q .; then echo 'Catalog is not empty; sample import skipped';
  else
    cp -- "$SOURCE"/state/records/*.json "$DEST/state/records/"
    cp -- "$SOURCE"/public/images/originals/* "$DEST/public/images/originals/"
    cp -- "$SOURCE"/public/images/thumbnails/*.webp "$DEST/public/images/thumbnails/"
    cp -- "$SOURCE"/public/images/thumbnails/small/*.webp "$DEST/public/images/thumbnails/small/"
    chown -R kelvorian-wallpapers:kelvorian-wallpapers "$DEST/state/records" "$DEST/public/images"
    find "$DEST/public/images" -type d -exec chmod 0755 '{}' +
    find "$DEST/public/images" -type f -exec chmod 0644 '{}' +
  fi
fi
while IFS= read -r cat; do install -d -o kelvorian-wallpapers -g kelvorian-wallpapers -m 2770 "$DEST/incoming/$cat"; done < <(jq -r '.[].id' "$DEST/config/categories.json")
flock -u 9
cd -- "$DEST"
runuser -u kelvorian-wallpapers -- bash "$DEST/scripts/check-dependencies.sh"
runuser -u kelvorian-wallpapers -- bash "$DEST/scripts/rebuild-catalog.sh"
install -m 0644 "$SOURCE/systemd/kelvorian-wallpapers.service" /etc/systemd/system/
install -m 0644 "$SOURCE/systemd/kelvorian-wallpapers.timer" /etc/systemd/system/
systemctl daemon-reload
systemctl enable --now kelvorian-wallpapers.timer
echo 'Static publisher and wallpaper timer installed in /var/www/wallpapers.'
