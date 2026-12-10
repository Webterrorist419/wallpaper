#!/usr/bin/env bash
set -Eeuo pipefail
ROOT=$(cd -- "$(dirname -- "$0")/.." && pwd)
# shellcheck source=../scripts/nginx-repository.sh
source "$ROOT/scripts/nginx-repository.sh"
stage=$(mktemp -d); trap 'rm -rf -- "$stage"' EXIT
for pair in ubuntu:jammy ubuntu:noble ubuntu:resolute debian:bookworm debian:trixie; do
  printf 'ID=%s\nVERSION_CODENAME=%s\n' "${pair%:*}" "${pair#*:}" > "$stage/os-release"
  nginx_os "$stage/os-release"
done
printf 'ID=centos\nVERSION_CODENAME=stream\n' > "$stage/os-release"
if nginx_os "$stage/os-release" >/dev/null 2>&1; then exit 1; fi
echo 'PASS supported Ubuntu/Debian and rejection of unsupported distributions'
version=$(printf '%s\n' \
  'nginx | 9.9.9-ubuntu | http://archive.ubuntu.com/ubuntu noble/main amd64 Packages' \
  'nginx | 1.99.0-1 | https://nginx.org/packages/mainline/ubuntu noble/nginx amd64 Packages' \
  'nginx | 1.28.3-1~noble | https://nginx.org/packages/ubuntu noble/nginx amd64 Packages' | nginx_official_version ubuntu noble)
[[ $version == 1.28.3-1~noble ]]
[[ -z $(printf 'nginx | 2.0-ubuntu | http://archive.ubuntu.com/ubuntu noble/main amd64 Packages' | nginx_official_version ubuntu noble) ]]
echo 'PASS exact stable nginx.org origin/version selection with no distro fallback'
printf '8540A6F18833A80E9C1653A42FD21310B49F6B46\n' | nginx_check_fingerprints
if printf '0000000000000000000000000000000000000000\n' | nginx_check_fingerprints >/dev/null 2>&1; then exit 1; fi
printf 'pub:::::::::\nfpr:::::::::8540A6F18833A80E9C1653A42FD21310B49F6B46:\nsub:::::::::\nfpr:::::::::IGNORED:\n' | nginx_fingerprints | nginx_check_fingerprints
echo 'PASS primary signing-key allowlist and rejection of unknown fingerprints'
printf 'Remv nginx-core [1.0]\nRemv libnginx-mod-http-image-filter [1.0]\n' | nginx_removed_packages_safe
if printf 'Remv unrelated-vpn-service [1.0]\n' | nginx_removed_packages_safe >/dev/null 2>&1; then exit 1; fi
echo 'PASS unsafe APT removal plan rejected'
bash "$ROOT/install.sh" --help >/dev/null
bash "$ROOT/scripts/manage.sh" --help >/dev/null
echo 'PASS bootstrap and Russian menu command help'
