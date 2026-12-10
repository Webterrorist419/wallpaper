#!/usr/bin/env bash
# Official nginx.org repository handling; no distribution nginx fallback.
set -Eeuo pipefail
NGINX_MARKER='# Wallpaper: official nginx.org repository'
nginx_fail() { printf 'Ошибка nginx: %s\n' "$*" >&2; return 1; }
nginx_os() {
  local file=${1:-/etc/os-release}
  NGINX_OS=$(sed -n 's/^ID=//p' "$file" | tr -d '"')
  NGINX_CODENAME=$(sed -n 's/^VERSION_CODENAME=//p' "$file" | tr -d '"')
  case "$NGINX_OS:$NGINX_CODENAME" in ubuntu:jammy|ubuntu:noble|ubuntu:resolute|debian:bookworm|debian:trixie) ;;
    *) nginx_fail 'Поддерживаются Ubuntu 22.04/24.04/26.04 и Debian 12/13.'; return 1;; esac
}
nginx_fingerprints() {
  awk -F: '$1=="pub"{primary=1} $1=="sub"{primary=0} $1=="fpr" && primary {print $10;primary=0}'
}
nginx_check_fingerprints() {
  local fingerprint seen=0
  while IFS= read -r fingerprint; do
    case "$fingerprint" in
      8540A6F18833A80E9C1653A42FD21310B49F6B46|573BFD6B3D8FBC641079A6ABABF5BD827BD9BF62|9E9BE90EACBCDE69FE9B204CBCDCD8A38D88A2B3) seen=1;;
      *) nginx_fail 'Неизвестный отпечаток ключа подписи nginx.org.'; return 1;;
    esac
  done
  (( seen )) || { nginx_fail 'Отпечатки ключа не найдены.'; return 1; }
}
nginx_official_version() {
  local os=$1 codename=$2
  awk -F'|' -v url="https://nginx.org/packages/$os" -v suite="$codename" '
    {for(i=1;i<=NF;i++)gsub(/^[ \t]+|[ \t]+$/,"",$i)}
    $1=="nginx" && $2~/^[A-Za-z0-9.+:~_-]+$/ && index($3,url" "suite"/")==1 && !found {print $2;found=1}'
}
nginx_removed_packages_safe() {
  local pkg
  while IFS= read -r pkg; do
    [[ $pkg =~ ^(nginx(-[a-z0-9-]+)?|libnginx-mod-[a-z0-9-]+)(:[a-z0-9]+)?$ ]] || { nginx_fail "APT требует удалить сторонний пакет: $pkg"; return 1; }
  done < <(awk '$1=="Remv"{print $2}')
}
nginx_install_official() {
  (( EUID==0 )) || { nginx_fail 'Нужен root.'; return 1; }
  nginx_os /etc/os-release
  local arch stage keyring source pin version file existing=0
  arch=$(dpkg --print-architecture)
  [[ $arch == amd64 || $arch == arm64 ]] || { nginx_fail 'Поддерживаются amd64 и arm64.'; return 1; }
  if [[ -d /etc/nginx/modules-enabled ]] && find /etc/nginx/modules-enabled -mindepth 1 -maxdepth 1 -print -quit | grep -q .; then
    nginx_fail 'Обнаружены подключённые модули из пакетов ОС. Перенесите их на совместимые модули nginx.org перед сменой пакета.'; return 1
  fi
  if [[ -f /etc/nginx/nginx.conf ]] && ! grep -Eq 'include[[:space:]]+/etc/nginx/conf\.d/\*\.conf[[:space:]]*;' /etc/nginx/nginx.conf; then
    nginx_fail 'nginx.conf не подключает /etc/nginx/conf.d/*.conf. Добавьте include в http; другие конфигурации не изменены.'; return 1
  fi
  export DEBIAN_FRONTEND=noninteractive
  apt-get update
  apt-get install -y --no-install-recommends curl ca-certificates gnupg
  stage=$(mktemp -d -t wallpaper-nginx-XXXXXXXX)
  # No global trap: this function is also used by the manager's rollback handling.
  if ! curl --proto '=https' --tlsv1.2 -fsSL --retry 3 --connect-timeout 15 --max-time 60 https://nginx.org/keys/nginx_signing.key -o "$stage/signing.asc"; then rm -rf -- "$stage"; return 1; fi
  if ! gpg --batch --homedir "$stage" --with-colons --show-keys "$stage/signing.asc" 2>/dev/null | nginx_fingerprints | nginx_check_fingerprints; then rm -rf -- "$stage"; return 1; fi
  gpg --batch --yes --homedir "$stage" --dearmor --output "$stage/signing.gpg" "$stage/signing.asc"
  keyring=/usr/share/keyrings/nginx-archive-keyring.gpg
  source=/etc/apt/sources.list.d/wallpaper-nginx.list
  pin=/etc/apt/preferences.d/wallpaper-nginx
  for file in "$source" "$pin"; do
    if [[ -e $file ]] && ! grep -Fq "$NGINX_MARKER" "$file"; then rm -rf -- "$stage"; nginx_fail "Файл $file принадлежит другой настройке."; return 1; fi
  done
  # Reuse the standard signed source installed by Kelvorian or the official guide.
  # Differing Signed-By values for the same URI/suite would otherwise break apt.
  shopt -s nullglob
  for file in /etc/apt/sources.list /etc/apt/sources.list.d/*.list /etc/apt/sources.list.d/*.sources; do
    [[ -f $file && $file != "$source" ]] || continue
    if grep -Eq "^[^#]*https?://nginx\.org/packages/$NGINX_OS([[:space:]]|/)" "$file"; then
      if ! grep -Fq "$keyring" "$file" || grep -Eiq 'trusted[[:space:]]*=[[:space:]]*yes|Trusted:[[:space:]]*yes|allow-insecure[[:space:]]*=[[:space:]]*yes' "$file"; then
        rm -rf -- "$stage"; nginx_fail "Проверьте подпись/Signed-By существующего источника: $file. Он не был заменён."; return 1
      fi
      existing=1
    fi
  done
  shopt -u nullglob
  if [[ -e $keyring ]]; then
    if ! gpg --batch --homedir "$stage" --with-colons --show-keys "$keyring" 2>/dev/null | nginx_fingerprints | nginx_check_fingerprints; then rm -rf -- "$stage"; return 1; fi
  else install -m 0644 "$stage/signing.gpg" "$keyring"; fi
  if (( existing==0 )); then
    printf '%s\ndeb [arch=%s signed-by=%s] https://nginx.org/packages/%s %s nginx\n' "$NGINX_MARKER" "$arch" "$keyring" "$NGINX_OS" "$NGINX_CODENAME" > "$stage/source"
    install -m 0644 "$stage/source" "$source"
  fi
  printf '%s\nPackage: nginx nginx-module-*\nPin: origin nginx.org\nPin-Priority: 1001\n' "$NGINX_MARKER" > "$stage/pin"
  install -m 0644 "$stage/pin" "$pin"
  apt-get update
  version=$(apt-cache madison nginx | nginx_official_version "$NGINX_OS" "$NGINX_CODENAME")
  [[ -n $version ]] || { rm -rf -- "$stage"; nginx_fail 'Пакет nginx.org для этой ОС не найден; пакет Ubuntu/Debian не устанавливался.'; return 1; }
  dpkg --compare-versions "$version" ge 1.25.1 || { rm -rf -- "$stage"; nginx_fail 'Нужен современный пакет nginx.org с директивой http2.'; return 1; }
  apt-get -s install --allow-downgrades "nginx=$version" > "$stage/plan"
  if ! nginx_removed_packages_safe < "$stage/plan"; then rm -rf -- "$stage"; return 1; fi
  if [[ -d /etc/nginx ]]; then
    install -d -m 0700 /var/backups/wallpaper
    tar -czf "/var/backups/wallpaper/nginx-before-$(date -u +%Y%m%dT%H%M%S)-$$.tar.gz" -C /etc nginx
    chmod 0600 /var/backups/wallpaper/nginx-before-*.tar.gz
  fi
  apt-get -o Dpkg::Options::=--force-confold install -y --allow-downgrades --no-install-recommends "nginx=$version"
  [[ $(dpkg-query -W '-f=${Version}' nginx) == "$version" ]] || { rm -rf -- "$stage"; nginx_fail 'Установленная версия не совпала с пакетом nginx.org.'; return 1; }
  rm -rf -- "$stage"
  printf 'Nginx установлен из nginx.org: %s\n' "$version"
}
if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  if [[ ${1:-} == --help ]]; then echo 'Shared official-nginx.org installer library; used by manage.sh.'; exit 0; fi
  echo 'Запустите install.sh или scripts/manage.sh.' >&2; exit 1
fi
