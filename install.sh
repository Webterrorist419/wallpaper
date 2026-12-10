#!/usr/bin/env bash
set -Eeuo pipefail
# Bootstrap: download the current repository and open the Russian management menu.
REPOSITORY=Webterrorist419/wallpaper
if [[ ${1:-} == --help || ${1:-} == --помощь || ${1:-} == -h ]]; then
  printf '%s\n' 'Wallpaper — установщик wallpaper.kelvorian.online' \
    'Без параметров: русское меню установки, обновления, удаления, состояния и резервного копирования.' \
    'Действия: --установка, --обновление, --удаление, --статус, --логи, --backup, --пересборка.' \
    'Установка: Ubuntu 22.04/24.04/26.04, Debian 12/13; amd64/arm64.' \
    'Nginx: только подписанные пакеты официального stable-репозитория nginx.org.' \
    'SSL: существующий сертификат и ключ; Telegram и веб-кабинета нет.'
  exit 0
fi
root_run() { if (( EUID==0 )); then "$@"; else sudo -- "$@"; fi; }
if (( EUID!=0 )) && ! command -v sudo >/dev/null; then echo 'Нужны root или sudo.' >&2; exit 1; fi
missing=()
for cmd in curl tar; do command -v "$cmd" >/dev/null || missing+=("$cmd"); done
if (( ${#missing[@]} )); then
  root_run apt-get update
  root_run apt-get install -y --no-install-recommends "${missing[@]}" ca-certificates
fi
stage=$(mktemp -d -t wallpaper-download-XXXXXXXX)
trap 'rm -rf -- "$stage"' EXIT
echo 'Загружаю актуальный Wallpaper с GitHub…'
curl --proto '=https' --tlsv1.2 -fsSL --retry 3 --connect-timeout 15 --max-time 180 \
  "https://codeload.github.com/$REPOSITORY/tar.gz/refs/heads/main" -o "$stage/source.tar.gz"
mkdir "$stage/source"
tar -xzf "$stage/source.tar.gz" --strip-components=1 --no-same-owner -C "$stage/source"
[[ -f "$stage/source/scripts/manage.sh" ]] || { echo 'В архиве отсутствует установщик.' >&2; exit 1; }
if [[ -t 0 ]]; then root_run bash "$stage/source/scripts/manage.sh" "$@";
elif [[ -r /dev/tty ]] && ( : </dev/tty ) 2>/dev/null; then root_run bash "$stage/source/scripts/manage.sh" "$@" </dev/tty;
else root_run bash "$stage/source/scripts/manage.sh" "$@"; fi
