# 05. systemd и юниты

## Цель
Запускать и отлаживать сервисы через `systemctl`, читать unit-файлы, понимать зависимости `After`/`Wants`, таймеры (вводно).

---

## Теория

### Что такое systemd

systemd — система инициализации (PID 1) и менеджер служб для большинства современных Linux-дистрибутивов. Заменил SysV init и Upstart.

**Ключевые преимущества:**
- Параллельный запуск сервисов при загрузке
- Единый интерфейс управления (systemctl)
- Встроенный журнал (journald)
- Управление зависимостями между сервисами
- Поддержка cgroup для ограничения ресурсов

### Типы юнитов (unit)

| Тип | Расширение | Назначение |
|-----|-----------|-----------|
| Service | `.service` | запуск демонов и программ |
| Socket | `.socket` | socket activation (лениво запускает сервис) |
| Timer | `.timer` | аналог cron |
| Target | `.target` | группировка юнитов (аналог runlevel) |
| Mount | `.mount` | монтирование ФС |
| Path | `.path` | мониторинг файловой системы |
| Slice | `.slice` | группировка для cgroup |
| Scope | `.scope` | управление внешними процессами |

### Расположение unit-файлов

| Каталог | Приоритет | Назначение |
|---------|----------|-----------|
| `/lib/systemd/system/` | низкий | файлы пакетов (не редактировать!) |
| `/etc/systemd/system/` | высокий | системные переопределения и кастомные юниты |
| `~/.config/systemd/user/` | — | пользовательские юниты |
| `/run/systemd/system/` | — | временные (генерируются при работе) |

### Структура `.service` файла

```ini
[Unit]
Description=My Application Service
Documentation=https://example.com/docs
After=network-online.target postgresql.service
Wants=network-online.target
Requires=postgresql.service

[Service]
Type=simple          # fork, oneshot, notify, dbus, idle
User=myapp
Group=myapp
WorkingDirectory=/opt/myapp
EnvironmentFile=/etc/myapp/env
ExecStartPre=/opt/myapp/migrate.sh
ExecStart=/opt/myapp/bin/server --port 8080
ExecReload=/bin/kill -HUP $MAINPID
Restart=on-failure
RestartSec=5s
TimeoutStartSec=30s
StandardOutput=journal
StandardError=journal

[Install]
WantedBy=multi-user.target
```

### Типы Service.Type

| Тип | Описание |
|-----|---------|
| `simple` | ExecStart — это основной процесс (по умолчанию) |
| `forking` | процесс делает fork и родитель завершается (классические демоны) |
| `oneshot` | выполняется однократно и завершается (RemainAfterExit=yes) |
| `notify` | процесс уведомляет systemd через sd_notify() о готовности |
| `dbus` | процесс сигнализирует готовность через D-Bus |

---

## Задания

### Задание 1. Базовые команды

1. Состояние сервиса:
   ```bash
   systemctl status ssh
   # ● ssh.service - OpenBSD Secure Shell server
   #      Loaded: loaded (/lib/systemd/system/ssh.service; enabled; preset: enabled)
   #      Active: active (running) since Mon 2024-01-15 10:00:00 UTC; 2h ago
   #    Main PID: 1234 (sshd)
   #     CGroup: /system.slice/ssh.service
   #             └─1234 "sshd: /usr/sbin/sshd -D [listener] 0 of 10-100 startups"
   ```

2. Быстрые проверки:
   ```bash
   systemctl is-active ssh       # active/inactive/failed
   systemctl is-enabled ssh      # enabled/disabled/static
   systemctl is-failed ssh       # succeeded/failed
   ```

3. Список сервисов:
   ```bash
   systemctl list-units --type=service           # запущенные
   systemctl list-units --type=service --all     # все, включая stopped
   systemctl list-units --type=service --state=failed  # только failed
   systemctl --failed                            # сокращение для failed
   ```

4. Запуск/остановка/перезапуск:
   ```bash
   sudo systemctl start nginx
   sudo systemctl stop nginx
   sudo systemctl restart nginx    # stop + start (прерывает соединения)
   sudo systemctl reload nginx     # SIGHUP (graceful, если поддерживается)
   sudo systemctl try-reload-or-restart nginx  # reload если active, иначе restart
   ```

5. Автозапуск:
   ```bash
   sudo systemctl enable nginx      # создаёт symlink в WantedBy target
   sudo systemctl disable nginx     # удаляет symlink
   sudo systemctl enable --now nginx  # enable + start одновременно
   sudo systemctl mask nginx        # запрет запуска (symlink → /dev/null)
   sudo systemctl unmask nginx
   ```

### Задание 2. Чтение unit-файлов

1. Посмотри содержимое юнита:
   ```bash
   systemctl cat ssh
   systemctl cat cron
   systemctl cat docker 2>/dev/null || echo "docker не установлен"
   ```

2. Разбери секции:
   ```bash
   # [Unit] — метаданные и зависимости
   # Description: — человекочитаемое описание
   # After: — запускать ПОСЛЕ этих юнитов (только порядок)
   # Requires: — жёсткая зависимость (упадём если зависимость упала)
   # Wants: — мягкая зависимость (продолжим если зависимость упала)
   # BindsTo: — как Requires, но и сам останавливается при остановке зависимости

   # [Service] — параметры запуска
   # [Install] — как включить автозапуск (WantedBy, RequiredBy)
   ```

3. `systemctl show` — все свойства юнита (машинный формат):
   ```bash
   systemctl show ssh
   systemctl show ssh --property=MainPID,ActiveState,MemoryCurrent
   ```

4. `daemon-reload`:
   ```bash
   # ОБЯЗАТЕЛЬНО после изменения unit-файлов!
   sudo systemctl daemon-reload
   # Без этого systemd продолжит использовать старые юниты из памяти
   ```

### Задание 3. Создание пользовательского сервиса

1. Создай простой скрипт-демон:
   ```bash
   cat <<'EOF' > ~/my-daemon.sh
   #!/bin/bash
   set -euo pipefail

   LOGFILE="/tmp/my-daemon.log"

   trap 'echo "[$(date -Is)] Stopped" >> "$LOGFILE"; exit 0' TERM INT

   echo "[$(date -Is)] Started, PID $$" >> "$LOGFILE"

   while true; do
     echo "[$(date -Is)] heartbeat" >> "$LOGFILE"
     sleep 10
   done
   EOF
   chmod +x ~/my-daemon.sh
   ```

2. Создай unit-файл:
   ```bash
   mkdir -p ~/.config/systemd/user

   cat <<'EOF' > ~/.config/systemd/user/my-daemon.service
   [Unit]
   Description=My Demo Daemon
   After=default.target

   [Service]
   Type=simple
   ExecStart=%h/my-daemon.sh
   Restart=on-failure
   RestartSec=3s
   StandardOutput=journal
   StandardError=journal

   [Install]
   WantedBy=default.target
   EOF
   ```
   `%h` — макрос systemd для домашнего каталога пользователя.

3. Запусти и проверь:
   ```bash
   systemctl --user daemon-reload
   systemctl --user enable my-daemon
   systemctl --user start my-daemon
   systemctl --user status my-daemon
   journalctl --user -u my-daemon -f    # следи за логами
   ```

4. Системный сервис (требует sudo, `/etc/systemd/system/`):
   ```bash
   cat <<'EOF' | sudo tee /etc/systemd/system/my-app.service
   [Unit]
   Description=My Application
   After=network-online.target
   Wants=network-online.target

   [Service]
   Type=simple
   User=nobody
   Group=nogroup
   ExecStart=/bin/sleep infinity
   Restart=on-failure

   [Install]
   WantedBy=multi-user.target
   EOF

   sudo systemctl daemon-reload
   sudo systemctl start my-app
   sudo systemctl status my-app
   ```

### Задание 4. Restart и ограничения

1. `Restart=` — политика перезапуска:
   ```bash
   # Значения:
   # no           — не перезапускать (по умолчанию)
   # on-failure   — только при ненулевом коде или сигнале
   # on-abnormal  — on-failure + при сигнале, таймауте
   # always       — всегда (кроме явного systemctl stop)
   ```

2. Смоделируй падение и перезапуск:
   ```bash
   cat <<'EOF' > ~/.config/systemd/user/crasher.service
   [Unit]
   Description=Crasher Demo

   [Service]
   Type=simple
   ExecStart=/bin/bash -c 'echo "Running..."; sleep 2; exit 1'
   Restart=on-failure
   RestartSec=2s
   StartLimitIntervalSec=30s
   StartLimitBurst=3    # не более 3 попыток за 30 секунд
   EOF

   systemctl --user daemon-reload
   systemctl --user start crasher
   # Наблюдай: через 2 секунды падает, через 2 секунды перезапускается
   journalctl --user -u crasher -f
   ```

3. Ограничения ресурсов в юните:
   ```bash
   cat <<'EOF' >> ~/.config/systemd/user/my-daemon.service

   [Service]
   # Добавить к существующему [Service]:
   MemoryMax=64M           # лимит памяти
   CPUQuota=20%            # максимум 20% CPU
   LimitNOFILE=1024        # максимум открытых файлов
   EOF
   # (На практике — редактируй файл, добавляй в секцию [Service])
   ```

### Задание 5. Зависимости

1. Понимание `After`, `Wants`, `Requires`:
   ```
   After=B      → A запускается после B (только порядок, не зависимость)
   Wants=B      → B пытается запуститься, но A запустится даже без B
   Requires=B   → если B упала, A тоже падает
   BindsTo=B    → жёстче Requires: A останавливается при остановке B
   Conflicts=B  → A и B не могут работать одновременно
   ```

2. Граф зависимостей:
   ```bash
   systemctl list-dependencies ssh         # что нужно ssh
   systemctl list-dependencies --reverse ssh  # что зависит от ssh
   ```

3. Типичные target-зависимости:
   ```bash
   # network.target       — сетевой стек поднят
   # network-online.target — IP-адреса настроены (медленнее, но надёжнее)
   # multi-user.target    — система готова к многопользовательскому режиму
   # graphical.target     — GUI запущен
   ```

4. Добавь зависимость к своему сервису:
   ```bash
   # Отредактируй ~/.config/systemd/user/my-daemon.service
   # В секцию [Unit] добавь:
   # After=network-online.target
   # Wants=network-online.target
   systemctl --user daemon-reload
   ```

### Задание 6. Таймеры (аналог cron)

1. Посмотри системные таймеры:
   ```bash
   systemctl list-timers               # все таймеры с next/last
   systemctl list-timers --all         # включая inactive
   ```

2. Создай пару timer + service:
   ```bash
   # Сервис (то, что запускается)
   cat <<'EOF' > ~/.config/systemd/user/hello-timer.service
   [Unit]
   Description=Hello from timer

   [Service]
   Type=oneshot
   ExecStart=/bin/bash -c 'echo "[$(date -Is)] Timer fired" >> /tmp/timer.log'
   EOF

   # Таймер (когда запускать)
   cat <<'EOF' > ~/.config/systemd/user/hello-timer.timer
   [Unit]
   Description=Run hello every minute

   [Timer]
   OnCalendar=minutely          # каждую минуту
   # OnCalendar=*-*-* *:*:00    # то же самое
   # OnCalendar=Mon..Fri 09:00  # рабочие дни в 9:00
   # OnBootSec=5min             # через 5 минут после загрузки
   # OnUnitActiveSec=1h         # каждый час после последнего запуска
   Persistent=true              # запустить пропущенные тригеры после перезагрузки

   [Install]
   WantedBy=timers.target
   EOF

   systemctl --user daemon-reload
   systemctl --user enable --now hello-timer.timer
   systemctl --user list-timers hello-timer.timer
   tail -f /tmp/timer.log   # жди минуту
   ```

3. Cron-синтаксис для `OnCalendar`:
   ```
   minutely   = *-*-* *:*:00
   hourly     = *-*-* *:00:00
   daily      = *-*-* 00:00:00
   weekly     = Mon *-*-* 00:00:00
   monthly    = *-*-01 00:00:00

   # Каждые 15 минут:
   OnCalendar=*:0/15
   # В конкретное время:
   OnCalendar=Mon..Fri 08:30:00
   ```

### Задание 7. Цели (targets)

1. Текущая цель загрузки:
   ```bash
   systemctl get-default            # multi-user.target или graphical.target
   sudo systemctl set-default multi-user.target  # изменить (без GUI)
   ```

2. Переключение targets:
   ```bash
   sudo systemctl isolate rescue.target    # аварийный режим (требует root пароль)
   sudo systemctl isolate multi-user.target  # вернуть обратно
   ```

3. Аналоги SysV runlevel:
   ```
   Runlevel 0 = poweroff.target
   Runlevel 1 = rescue.target
   Runlevel 2,3,4 = multi-user.target
   Runlevel 5 = graphical.target
   Runlevel 6 = reboot.target
   ```

4. `systemctl rescue` / `systemctl emergency` — для диагностики при проблемах с загрузкой.

### Задание 8. Отладка сервиса

1. Намеренно сломай путь и посмотри ошибку:
   ```bash
   cat <<'EOF' > ~/.config/systemd/user/broken.service
   [Unit]
   Description=Broken Service

   [Service]
   ExecStart=/nonexistent/binary
   EOF

   systemctl --user daemon-reload
   systemctl --user start broken
   systemctl --user status broken   # статус: failed, код ошибки
   journalctl --user -u broken -n 20 --no-pager
   ```

2. Инструменты диагностики:
   ```bash
   # Статус с последними логами
   systemctl --user status my-daemon -l

   # Развёрнутый журнал с пояснениями
   journalctl -xe --no-pager | head -50

   # Анализ загрузки (что долго стартует)
   systemd-analyze blame | head -20
   systemd-analyze critical-chain

   # Проверить синтаксис юнита (без запуска)
   systemd-analyze verify my-daemon.service
   ```

3. Override файлы (правильный способ изменить пакетный юнит):
   ```bash
   # НЕ редактируй /lib/systemd/system/ — перезатрётся при обновлении
   sudo systemctl edit nginx     # создаёт /etc/systemd/system/nginx.service.d/override.conf
   # или вручную:
   sudo mkdir -p /etc/systemd/system/nginx.service.d/
   cat <<'EOF' | sudo tee /etc/systemd/system/nginx.service.d/limits.conf
   [Service]
   LimitNOFILE=65536
   EOF
   sudo systemctl daemon-reload
   sudo systemctl restart nginx
   ```

### Задание 9. Автоматическое обновление и перезапуск сервисов

1. Почему важно перезапускать сервисы после обновления:
   ```bash
   # apt обновил shared library (например libssl)
   # Но запущенный nginx всё ещё использует старую версию из памяти!

   # Найти сервисы, требующие перезапуска
   sudo needrestart   # если установлен
   # или вручную:
   sudo lsof | grep "DEL.*lib" | awk '{print $1}' | sort -u
   ```

2. `unattended-upgrades` — автоматические security-обновления:
   ```bash
   cat /etc/apt/apt.conf.d/50unattended-upgrades 2>/dev/null | head -30
   sudo unattended-upgrades --dry-run --debug 2>&1 | head -20
   ```

### Задание 10. Схема загрузки системы

Нарисуй цепочку (дополни своими наблюдениями):

```
UEFI/BIOS
    │
    ▼
GRUB/systemd-boot
    │
    ▼
Ядро Linux (vmlinuz)
    │
    ▼
initramfs (монтирует root ФС)
    │
    ▼
/sbin/init → /lib/systemd/systemd (PID 1)
    │
    ├─► sysinit.target  (hostname, fsck, монтирование ФС)
    │
    ├─► basic.target (udev, таймеры, сокеты)
    │
    ├─► network.target (сетевые интерфейсы)
    │
    ├─► multi-user.target (большинство сервисов)
    │
    └─► [graphical.target] (X11/Wayland)
```

Команды для изучения:
```bash
systemd-analyze                      # общее время загрузки
systemd-analyze blame                # сколько занял каждый юнит
systemd-analyze plot > /tmp/boot.svg # визуальный граф (если есть браузер)
```

---

## Типичные ошибки

- **Забыть `daemon-reload`** после изменения unit-файла — systemd продолжает использовать старую версию.
- **Редактировать `/lib/systemd/system/`** напрямую — перезаписывается при обновлении пакета. Используй `/etc/systemd/system/` или `systemctl edit`.
- **`enable` без `start`** — сервис будет запущен только при следующей загрузке.
- **`Type=forking` для не-форкающихся демонов** — systemd решит, что сервис не запустился.
- **Отсутствие `After=network-online.target`** у сервисов, работающих с сетью — старт до поднятия сети.

---

## Чекпоинты готовности

- [ ] Умею читать `systemctl status` и находить причину failed
- [ ] Пишу минимальный `.service` и включаю user-unit (`--user`)
- [ ] Понимаю `daemon-reload`, `enable` vs `start`, `mask` vs `disable`
- [ ] Знаю, где смотреть логи: `journalctl -u servicename`
- [ ] Понимаю разницу `After`/`Wants`/`Requires`
- [ ] Умею создать таймер как альтернативу cron
- [ ] Использую override-файлы вместо редактирования пакетных юнитов
- [ ] Умею анализировать время загрузки через `systemd-analyze blame`
