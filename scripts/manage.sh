#!/usr/bin/env bash
set -Eeuo pipefail
umask 0027
SOURCE=$(cd -- "$(dirname -- "$0")/.." && pwd -P)
DEST=/var/www/wallpapers
SETTINGS=/etc/wallpaper/installer.json
VHOST=/etc/nginx/conf.d/wallpaper.conf
SECURITY=/etc/nginx/snippets/wallpaper-security.conf
OWNER='Webterrorist419/wallpaper'
# shellcheck source=nginx-repository.sh
source "$SOURCE/scripts/nginx-repository.sh"
fail() { printf '\nОшибка: %s\n' "$*" >&2; exit 1; }
usage() {
  printf '%s\n' 'Wallpaper — управление wallpaper.kelvorian.online' \
    'Меню: sudo bash install.sh или sudo wallpaper после установки.' \
    'Действия: --установка, --обновление, --удаление, --статус, --логи, --backup, --пересборка.' \
    'Параметры установки: --domain ДОМЕН --cert /абсолютный/сертификат.pem --key /абсолютный/ключ.pem --with-examples.' \
    'При обновлении сохраняются домен, SSL, изображения, метаданные и конфигурация.' \
    'Nginx: официальный stable-репозиторий nginx.org. Существующие другие виртуальные хосты не заменяются.' \
    'Удаление требует ввести домен; данные перемещаются в закрытый архивный каталог. Общий nginx и SSL остаются.'
}
action=''; domain=''; cert=''; key=''; examples=0
while (( $# )); do
  case $1 in
    --help|--помощь|-h) usage; exit 0;;
    --установка|--install) [[ -z $action ]] || fail 'Выберите одно действие.'; action=install;;
    --обновление|--update) [[ -z $action ]] || fail 'Выберите одно действие.'; action=update;;
    --удаление|--uninstall) [[ -z $action ]] || fail 'Выберите одно действие.'; action=uninstall;;
    --статус|--status) [[ -z $action ]] || fail 'Выберите одно действие.'; action=status;;
    --логи|--logs) [[ -z $action ]] || fail 'Выберите одно действие.'; action=logs;;
    --backup|--резервная-копия) [[ -z $action ]] || fail 'Выберите одно действие.'; action=backup;;
    --пересборка|--rebuild) [[ -z $action ]] || fail 'Выберите одно действие.'; action=rebuild;;
    --domain|--cert|--key) option=$1; shift; (( $# )) || fail "Нет значения $option"; case $option in --domain) domain=$1;; --cert) cert=$1;; --key) key=$1;; esac;;
    --with-examples) examples=1;;
    *) fail "Неизвестный параметр: $1";;
  esac
  shift
done
skip_prompts=0
if [[ -n $cert && -n $key ]]; then skip_prompts=1; fi
(( EUID==0 )) || fail 'Запустите установщик через sudo или от root.'
if [[ -z $action ]]; then
  [[ -t 0 ]] || fail 'Для меню нужен интерактивный терминал; используйте явное действие с параметрами.'
  printf '\n%s\n\n' 'Wallpaper — управление сайтом' \
    '1. Установить сайт' '2. Обновить сайт' '3. Удалить сайт (сохранить данные)' \
    '4. Состояние' '5. Журнал обработки' '6. Резервная копия' '7. Пересобрать каталог' '0. Выйти'
  read -r -p 'Выберите действие: ' choice
  case $choice in 1) action=install;; 2) action=update;; 3) action=uninstall;; 4) action=status;; 5) action=logs;; 6) action=backup;; 7) action=rebuild;; 0) exit 0;; *) fail 'Неизвестный пункт меню.';; esac
fi
if [[ $action == install || $action == update ]] && [[ $SOURCE == "$DEST" ]]; then
  args=("--$action"); [[ -n $domain ]] && args+=(--domain "$domain"); [[ -n $cert ]] && args+=(--cert "$cert"); [[ -n $key ]] && args+=(--key "$key"); (( examples==0 )) || args+=(--with-examples)
  exec bash "$DEST/install.sh" "${args[@]}"
fi
case $action in
  status) systemctl status kelvorian-wallpapers.timer --no-pager || true; systemctl status nginx --no-pager || true; [[ ! -f $SETTINGS ]] || jq '{domain,installedAt,owner}' "$SETTINGS"; exit 0;;
  logs) exec journalctl -u kelvorian-wallpapers.service -n 100 --no-pager;;
  backup|rebuild) [[ -f "$DEST/scripts/lib.sh" ]] || fail 'Сайт ещё не установлен.'; script=backup.sh; [[ $action == backup ]] || script=rebuild-catalog.sh; cd -- "$DEST"; exec runuser -u kelvorian-wallpapers -- bash "$DEST/scripts/$script";;
esac
if ! command -v jq >/dev/null || ! command -v openssl >/dev/null; then apt-get update; apt-get install -y --no-install-recommends jq openssl ca-certificates; fi
saved() { if [[ -f $SETTINGS ]]; then jq -er --arg key "$1" '.[$key] // empty' "$SETTINGS"; fi; }
if [[ -f $SETTINGS ]]; then [[ $(saved owner) == "$OWNER" ]] || fail 'Настройки принадлежат другому установщику.'; fi
[[ -n $domain ]] || domain=$(saved domain || true)
[[ -n $domain ]] || domain=wallpaper.kelvorian.online
[[ -n $cert ]] || cert=$(saved cert || true)
[[ -n $key ]] || key=$(saved key || true)
owned_file() { [[ ! -e $1 ]] || { [[ -f $1 && ! -L $1 ]] && grep -Fq 'Managed by Webterrorist419/wallpaper' "$1"; }; }
for path in "$VHOST" "$SECURITY"; do owned_file "$path" || fail "Чужой или символьный файл $path не заменён."; done
if [[ -f /etc/systemd/system/kelvorian-wallpapers.service ]] && ! grep -Fxq 'WorkingDirectory=/var/www/wallpapers' /etc/systemd/system/kelvorian-wallpapers.service; then fail 'Имя systemd-сервиса занято другой программой.'; fi
if [[ -f /etc/systemd/system/kelvorian-wallpapers.timer ]] && ! grep -Fxq 'Unit=kelvorian-wallpapers.service' /etc/systemd/system/kelvorian-wallpapers.timer; then fail 'Имя systemd-таймера занято другой программой.'; fi
if [[ $action == uninstall ]]; then
  [[ -f $SETTINGS && -d $DEST ]] || fail 'Установка Wallpaper не найдена.'
  [[ ! -L $DEST && $(realpath -- "$DEST") == /var/www/wallpapers ]] || fail 'Некорректный каталог сайта.'
  [[ -t 0 ]] || fail 'Удаление требует интерактивного подтверждения.'
  printf 'Удалить сайт %s? Данные будут сохранены в /var/backups/wallpaper.\n' "$domain"
  read -r -p 'Для подтверждения введите домен: ' answer
  [[ $answer == "$domain" ]] || fail 'Удаление отменено.'
  archive="/var/backups/wallpaper/removed-$(date -u +%Y%m%dT%H%M%S)-$$"
  install -d -m 0700 "$archive"
  systemctl stop kelvorian-wallpapers.timer
  exec 9>"$DEST/state/lock"; flock 9
  for path in "$VHOST" "$SECURITY"; do [[ ! -f $path ]] || mv -- "$path" "$archive/$(basename "$path")"; done
  if ! nginx -t; then
    for path in "$VHOST" "$SECURITY"; do [[ ! -f "$archive/$(basename "$path")" ]] || mv -- "$archive/$(basename "$path")" "$path"; done
    systemctl start kelvorian-wallpapers.timer; fail 'nginx -t не прошёл; виртуальный хост восстановлен.'
  fi
  if systemctl is-active --quiet nginx; then systemctl reload nginx; fi
  systemctl disable --now kelvorian-wallpapers.timer
  for path in /etc/systemd/system/kelvorian-wallpapers.service /etc/systemd/system/kelvorian-wallpapers.timer; do
    [[ ! -f $path ]] || mv -- "$path" "$archive/$(basename "$path")"
  done
  systemctl daemon-reload
  mv -- "$DEST" "$archive/site"
  mv -- /etc/wallpaper "$archive/settings"
  if [[ -f /usr/local/bin/wallpaper ]] && grep -Fq '# Managed by Webterrorist419/wallpaper' /usr/local/bin/wallpaper; then rm -- /usr/local/bin/wallpaper; fi
  chmod 0700 "$archive/site"
  printf 'Сайт удалён. Данные: %s/site. Общий nginx и сертификаты сохранены.\n' "$archive"
  exit 0
fi
[[ $action != update || -f $SETTINGS ]] || fail 'Для обновления сначала установите сайт через новое меню.'
nginx_os /etc/os-release
if [[ -t 0 && $action == install && $skip_prompts == 0 ]]; then
  read -r -p "Домен [$domain]: " value; domain=${value:-$domain}
  if [[ -z $cert && -f /etc/nginx/conf.d/kelvorian.conf ]]; then cert=$(awk '$1=="ssl_certificate"{gsub(/[;"]/,"",$2);print $2;exit}' /etc/nginx/conf.d/kelvorian.conf); fi
  if [[ -z $key && -f /etc/nginx/conf.d/kelvorian.conf ]]; then key=$(awk '$1=="ssl_certificate_key"{gsub(/[;"]/,"",$2);print $2;exit}' /etc/nginx/conf.d/kelvorian.conf); fi
  read -r -p "Путь к существующему SSL-сертификату${cert:+ [$cert]}: " value; cert=${value:-$cert}
  read -r -p "Путь к существующему SSL-ключу${key:+ [$key]}: " value; key=${value:-$key}
  if (( examples==0 )); then read -r -p 'Добавить восемь собственных примеров в пустой каталог? [y/N]: ' value; case $value in y|Y|д|Д) examples=1;; esac; fi
fi
[[ ${#domain} -le 253 && $domain == *.* && $domain =~ ^[a-z0-9]([a-z0-9.-]*[a-z0-9])?$ && $domain != *..* ]] || fail 'Некорректный домен. Используйте строчные латинские буквы и punycode.'
IFS=. read -r -a labels <<< "$domain"
for label in "${labels[@]}"; do [[ ${#label} -le 63 && $label =~ ^[a-z0-9]([a-z0-9-]*[a-z0-9])?$ ]] || fail 'Некорректная DNS-метка домена.'; done
for path in "$cert" "$key"; do
  [[ $path =~ ^/[A-Za-z0-9._/-]+$ && -f $path ]] || fail 'Укажите существующие абсолютные пути SSL без пробелов и специальных символов.'
  resolved=$(realpath -- "$path")
  case "$resolved" in "$DEST"/*|"$SOURCE"/*|/var/backups/wallpaper/*) fail 'SSL храните вне каталога проекта и его резервных копий.';; esac
done
cert=$(realpath -- "$cert"); key=$(realpath -- "$key")
[[ $cert =~ ^/[A-Za-z0-9._/-]+$ && $key =~ ^/[A-Za-z0-9._/-]+$ ]] || fail 'Пути назначения символьных ссылок SSL содержат недопустимые символы.'
openssl x509 -in "$cert" -noout -checkhost "$domain" >/dev/null || fail 'Сертификат не соответствует домену.'
openssl x509 -in "$cert" -noout -checkend 0 >/dev/null || fail 'Срок действия сертификата истёк.'
start=$(openssl x509 -in "$cert" -noout -startdate); start=${start#notBefore=}
(( $(date -u -d "$start" +%s) <= $(date -u +%s) )) || fail 'Сертификат ещё не действует.'
certpub=$(openssl x509 -in "$cert" -pubkey -noout | openssl pkey -pubin -outform DER | sha256sum)
keypub=$(openssl pkey -in "$key" -passin pass: -pubout -outform DER 2>/dev/null | sha256sum) || fail 'Не удалось прочитать SSL-ключ без пароля.'
[[ $certpub == "$keypub" ]] || fail 'SSL-ключ не соответствует сертификату.'
printf '\nДомен: %s\nКаталог: %s\nNginx: официальный stable nginx.org\n' "$domain" "$DEST"
nginx_install_official
nginx -t
if [[ -d $DEST && ! -f "$DEST/scripts/process-wallpapers.sh" ]]; then fail 'Каталог /var/www/wallpapers занят посторонними файлами.'; fi
install -d -m 0700 /var/backups/wallpaper
backup=''
if [[ -d "$DEST/config" ]]; then
  systemctl stop kelvorian-wallpapers.timer 2>/dev/null || true
  exec 9>"$DEST/state/lock"; flock 9
  backup="/var/backups/wallpaper/before-update-$(date -u +%Y%m%dT%H%M%S)-$$.tar.gz"
  tar -czf "$backup" -C "$DEST" config scripts templates state/records
  chmod 0600 "$backup"
  flock -u 9
fi
args=(--origin "https://$domain"); (( examples==0 )) || args+=(--with-examples)
bash "$SOURCE/scripts/install.sh" "${args[@]}"
install -m 0750 -o root -g kelvorian-wallpapers "$SOURCE/install.sh" "$DEST/install.sh"
install -d -m 0750 -o root -g kelvorian-wallpapers "$DEST/deploy/nginx"
install -m 0640 -o root -g kelvorian-wallpapers "$SOURCE/deploy/nginx/"* "$DEST/deploy/nginx/"
stage=$(mktemp -d -t wallpaper-vhost-XXXXXXXX)
trap 'rm -rf -- "$stage"' EXIT
for path in "$VHOST" "$SECURITY"; do [[ ! -f $path ]] || cp -a -- "$path" "$stage/$(basename "$path").old"; done
v6http=''; v6https=''
if [[ -f /proc/net/if_inet6 ]] && grep -q '[0-9a-f]' /proc/net/if_inet6; then v6http='    listen [::]:80;'; v6https='    listen [::]:443 ssl;'; fi
sed -e "s|__DOMAIN__|$domain|g" -e "s|__CERT__|$cert|g" -e "s|__KEY__|$key|g" \
  -e "s|__IPV6_HTTP__|$v6http|g" -e "s|__IPV6_HTTPS__|$v6https|g" "$SOURCE/deploy/nginx/wallpaper.conf.template" > "$stage/wallpaper.conf"
install -d -m 0755 /etc/nginx/conf.d /etc/nginx/snippets
install -m 0644 "$stage/wallpaper.conf" "$VHOST.tmp"; mv -f -- "$VHOST.tmp" "$VHOST"
install -m 0644 "$SOURCE/deploy/nginx/security.conf" "$SECURITY.tmp"; mv -f -- "$SECURITY.tmp" "$SECURITY"
rollback() {
  for path in "$VHOST" "$SECURITY"; do
    if [[ -f "$stage/$(basename "$path").old" ]]; then cp -a -- "$stage/$(basename "$path").old" "$path"; else rm -f -- "$path"; fi
  done
}
if ! nginx -t; then rollback; fail 'Проверка nginx не прошла; прежний виртуальный хост восстановлен. Другие сайты не изменены.'; fi
systemctl enable nginx
if systemctl is-active --quiet nginx; then
  if ! systemctl reload nginx; then rollback; nginx -t && systemctl reload nginx; fail 'Reload nginx не удался; прежний хост восстановлен.'; fi
else
  if ! systemctl start nginx; then rollback; fail 'Nginx не запустился; прежний хост восстановлен. Проверьте journalctl -u nginx.'; fi
fi
install -d -m 0700 /etc/wallpaper
jq -n --arg owner "$OWNER" --arg domain "$domain" --arg cert "$cert" --arg key "$key" --arg date "$(date -u +%FT%TZ)" '{owner:$owner,domain:$domain,cert:$cert,key:$key,installedAt:$date}' > "$stage/settings.json"
install -m 0600 "$stage/settings.json" "$SETTINGS"
if [[ -e /usr/local/bin/wallpaper ]] && ! grep -Fq '# Managed by Webterrorist419/wallpaper' /usr/local/bin/wallpaper; then
  echo 'Команда /usr/local/bin/wallpaper занята. Используйте bash /var/www/wallpapers/scripts/manage.sh.'
else
  printf '%s\n' '#!/usr/bin/env bash' '# Managed by Webterrorist419/wallpaper' 'exec /bin/bash /var/www/wallpapers/scripts/manage.sh "$@"' > "$stage/command"
  install -m 0755 "$stage/command" /usr/local/bin/wallpaper
fi
# Rotate only the automatic pre-update archives after Nginx accepted the site.
rotate_update_archives() {
  local latest=$1 directory=${1%/*} old
  [[ -f $latest && ! -L $latest && $(realpath -e "$directory") == "$directory" ]] || return 0
  tar -tzf "$latest" >/dev/null || return 1
  for old in "$directory"/before-update-*.tar.gz; do
    [[ ${old##*/} =~ ^before-update-[0-9]{8}T[0-9]{6}Z-[0-9]+\.tar\.gz$ ]] || continue
    [[ -f $old && ! -L $old && $old -ot $latest ]] || continue
    rm -f -- "$old" || return 1
  done
}
if [[ $action == update && -n $backup ]]; then
  rotate_update_archives "$backup" || echo 'Не удалось очистить старые архивы обновлений.' >&2
fi
printf '\nГотово: https://%s\nЗагрузка WinSCP: %s/incoming/\nМеню управления: sudo wallpaper\n' "$domain" "$DEST"
