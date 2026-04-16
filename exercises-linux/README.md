# Упражнения по Linux

Практические задания для системного мышления: файловая система, права, процессы, systemd, журналы, пакеты, скрипты, диски, основы изоляции.

## Окружение

Рекомендуется **VM** (VirtualBox, QEMU/KVM, Multipass) или **WSL2** с Ubuntu/Debian. Часть заданий требует root или `sudo`.

### Docker (Alpine)

В каталоге есть образ на **Alpine** без Ubuntu: OpenRC, `apk`, `openssh`, rsyslog, типичные CLI-утилиты. Удобно для файлов, прав, процессов, пайпов, дисков с loop (нужен `privileged` в compose).

```bash
docker compose up -d --build
ssh -p 2222 lab@localhost   # пароль: lab
# или: docker compose exec linux-lab bash
```

Ограничения относительно учебных текстов: **systemd** (`systemctl`, `journalctl`) и **apt/dpkg** в заданиях — это стек Debian/Ubuntu; в контейнере — **OpenRC** (`rc-service`, `rc-update`), **`apk`**, логи в **`/var/log`** и rsyslog. Для полного совпадения с модулями 05–07 используй VM с Ubuntu/Debian.

```bash
# Версия ядра и дистрибутива
uname -a
cat /etc/os-release
```

## Структура

| #  | Тема | Фокус |
|----|------|-------|
| 01 | Файлы, пути, поиск | `ls`, `find`, `tree`, glob, inode (обзор) |
| 02 | Права, владельцы, ACL | `chmod`, `chown`, `umask`, ACL, sticky bit |
| 03 | Потоки, пайпы, текст | редиректы, `grep`, `sed`, `awk`, `xargs` |
| 04 | Процессы и сигналы | `ps`, `pgrep`, `kill`, `nice`, `jobs` |
| 05 | systemd и юниты | `systemctl`, unit-файлы, зависимости |
| 06 | Журналы и ротация | `journalctl`, logrotate, rsyslog |
| 07 | Пакеты и репозитории | `apt`, `dpkg`, pinning, бэкапы |
| 08 | Bash-скрипты | переменные, условия, циклы, `set -euo pipefail` |
| 09 | Диски, ФС, монтирование | `lsblk`, `mkfs`, `mount`, fstab, swap |
| 10 | Лимиты, cgroups, namespaces | `ulimit`, обзор контейнерных примитивов |

Каждый файл содержит задания с возрастающей сложностью и чекпоинты для самопроверки.

## Связь с другими модулями

- Сети: каталог `../exercises-networking/`
- Контейнеры: `../exercises-docker/`
- Планировщик Go: `../exercises-go-runtime/`
