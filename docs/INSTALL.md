# Установка и управление Wallpaper

Сайт: `https://wallpaper.kelvorian.online`. Репозиторий: [Webterrorist419/wallpaper](https://github.com/Webterrorist419/wallpaper). Установщик по образцу основного Kelvorian, без Telegram-бота, кабинета и паролей администратора.

## Быстрая установка

Выполните в Bash на своём сервере:

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/Webterrorist419/wallpaper/main/install.sh)
```

Или из локальной копии:

```bash
git clone https://github.com/Webterrorist419/wallpaper.git
cd wallpaper
sudo bash scripts/manage.sh --установка
```

Меню: установка, обновление, удаление с сохранением данных, состояние, журнал, backup и пересборка каталога. После установки оно доступно через `sudo wallpaper`.

При установке укажите домен (по умолчанию `wallpaper.kelvorian.online`), существующий сертификат и приватный ключ. При наличии `/etc/nginx/conf.d/kelvorian.conf` пути из него предлагаются по умолчанию. Можно повторно использовать подходящий wildcard `*.kelvorian.online`. Проверяются домен сертификата, срок действия и совпадение публичного ключа. Ключ должен читаться без пароля. Пути — абсолютные, без пробелов и специальных символов; SSL храните вне проекта, например в `/etc/ssl`.

Certbot/ACME не запускаются, новые сертификаты не выпускаются и ключи не копируются в GitHub/public. DNS A/AAAA настройте на свой сервер. Тестовый сертификат в отчёте использовался только для локального QA и в проект не входит.

Неинтерактивная установка с явными параметрами:

```bash
sudo bash scripts/manage.sh --установка \
  --domain wallpaper.kelvorian.online \
  --cert /etc/ssl/kelvorian/fullchain.pem \
  --key /etc/ssl/kelvorian/privkey.pem \
  --with-examples
```

Последний флаг добавляет восемь собственных примеров CC0 только в пустой каталог. Без него начальная коллекция пуста. Root/sudo нужны для системной установки; изображения обрабатывает непривилегированный `kelvorian-wallpapers`.

## Nginx из nginx.org

Поддерживаются Ubuntu 22.04/24.04/26.04, Debian 12/13, amd64/arm64. Перед изменениями проверяются ОС, архитектура, подключённые модули и include `/etc/nginx/conf.d/*.conf`. Установщик:

- Проверяет основные GPG-отпечатки ключа по опубликованным [официально](https://nginx.org/en/linux_packages.html).
- Подключает подписанный stable-источник для своей ОС и приоритет nginx.org. Существующий стандартный подписанный источник основного Kelvorian переиспользуется; отличающаяся настройка Signed-By не заменяется автоматически.
- Выбирает точную версию через `apt-cache madison` только по HTTPS URL nginx.org и нужному codename. Дистрибутивный nginx не является fallback.
- Проверяет план APT: удаление посторонних пакетов запрещено. При подключённых модулях из ОС останавливается, чтобы не сломать существующий nginx.
- Сохраняет `/etc/nginx` в закрытом `/var/backups/wallpaper`, устанавливает пакет с `--force-confold` и сверяет установленную версию.

`nginx.conf`, чужие хосты, VPN/Xray/3x-ui не переписываются. Создаются только `/etc/nginx/conf.d/wallpaper.conf` и `/etc/nginx/snippets/wallpaper-security.conf`. Файлы с этими именами без маркера Wallpaper не заменяются. После записи выполняется `nginx -t`; при ошибке проверки/reload прежние файлы Wallpaper восстанавливаются. Смена общего пакета nginx может затронуть его зависимости/службу: автоматического обхода несовместимых модулей нет.

Хост обслуживает static GET/HEAD, перенаправляет HTTP на HTTPS, включает TLS 1.2/1.3, HTTP/2, gzip, security headers, Range и 404. У оригиналов/миниатюр immutable cache; HTML, JSON и общие ассеты требуют повторной проверки кеша. Brotli отдельно не устанавливается — его можно включить вручную с совместимым модулем. CDN настраивается владельцем; после изменения/удаления данных учитывайте его кеш.

## Управление

```bash
sudo wallpaper
sudo wallpaper --статус
sudo wallpaper --логи
sudo wallpaper --обновление
sudo wallpaper --backup
sudo wallpaper --пересборка
sudo wallpaper --удаление
```

Обновление загружает код с GitHub, использует `/etc/wallpaper/installer.json`, сохраняет оригиналы, ID, метаданные и incoming. Текущие конфигурационные файлы не затираются: стандартные версии пишутся как `.dist`; выбранный домен обновляет `origin` и SEO URL. Перед обновлением код, конфигурация и записи архивируются без копирования всей коллекции. Полный backup — отдельный пункт меню.

Удаление требует ввести домен в интерактивном терминале. Убираются только хост и сервисы Wallpaper; `/var/www/wallpapers` и настройки перемещаются в закрытый `/var/backups/wallpaper/removed-…/`. Общий nginx, его APT-источник, сертификаты и пользователь обработчика остаются. Данные можно восстановить вручную. Установочные архивы в `/var/backups/wallpaper` контролируйте отдельно от квоты резервных копий коллекции и переносите с сервера.

## WinSCP и права

Загрузка: `/var/www/wallpapers/incoming/<категория>/`. Включите `.filepart` и переименование после завершения. Sidecar `photo.jpg.json` загружайте первым. Для SFTP-пользователя:

```bash
sudo usermod -aG kelvorian-wallpapers ВАШ_SFTP_ПОЛЬЗОВАТЕЛЬ
```

Переподключитесь после изменения группы. Incoming: 2770, файлы рекомендуются 0660. Код и конфигурация принадлежат root. Обработчик читает их и пишет только данные. Public: директории 0755, файлы 0644. Пользователь nginx (обычно `nginx` у nginx.org) не должен быть владельцем public или членом группы обработчика. HTTP-корень — только `/var/www/wallpapers/public`.

Новые категории добавляются в `config/categories.json`; создайте incoming-директорию с теми же владельцем/правами. Метаданные и ручные операции описаны в [README.md](../README.md).

## Проверки и восстановление

```bash
sudo nginx -t
systemctl status nginx kelvorian-wallpapers.timer --no-pager
systemctl list-timers kelvorian-wallpapers.timer
journalctl -u kelvorian-wallpapers.service -n 100 --no-pager
sudo -u kelvorian-wallpapers bash /var/www/wallpapers/scripts/check-dependencies.sh
sudo -u kelvorian-wallpapers bash /var/www/wallpapers/scripts/verify-integrity.sh
```

Таймер — oneshot каждую минуту, через минуту после загрузки. flock исключает параллельную обработку. Лимиты: память 1 GiB, CPU 100%, ограниченная партия, ImageMagick policy. Журнал — systemd journal с системной ротацией. После реальной перезагрузки подтвердите enabled/active таймера и обработку тестовой загрузки; при разработке VPS не перезагружался.

Прерванная публикация восстанавливается по `state/dirty`/pending на следующем запуске. При серьёзной ошибке остановите таймер и восстановите полный backup через `scripts/restore-backup.sh`; backup метаданных достаточен только при сохранных оригиналах. SHA-аудит показывает повреждения и неучтённые файлы, ничего не удаляя. Ограничения частичных транзакций описаны в README и TEST-REPORT.

На реальном домене проверьте desktop/mobile, обе темы, языки, скачивание, HTTP 206 Range, 404, запрет POST/PUT/PATCH/DELETE, недоступность `/incoming/`, `/state/`, `/scripts/`, `/config/`, `/backups/` и кеш CDN. Локальные результаты: [TEST-REPORT.md](../TEST-REPORT.md).

Если nginx хотите настроить вручную, доступен низкоуровневый путь `sudo bash scripts/install.sh --origin https://wallpaper.kelvorian.online`: только генератор и таймер, без nginx.org/HTTPS. Основной рекомендуемый вход — корневой `install.sh`.

### Ошибка find при запуске из /root

Сообщение `find: Failed to restore initial working directory: /root: Permission denied` в ранней версии означало, что непривилегированный обработчик унаследовал закрытый рабочий каталог root. Это исправлено: команды переходят в каталог проекта до обхода файлов. Повторно загрузите актуальный корневой установщик и выберите «Установить сайт»; существующие оригиналы и метаданные сохраняются. Менять разрешения `/root` не нужно. Для старой локальной копии временный обход — запускать её из `/tmp`.
