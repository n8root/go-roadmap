# 08. SSH: ключи, конфиг, туннели

## Цель
Настроить аутентификацию по ключам, использовать `~/.ssh/config`, проброс портов (local/remote), ProxyJump.

---

## Задания

### Задание 1. Ключи

1. Сгенерируй ed25519: `ssh-keygen -t ed25519 -C "you@host"`.
2. Проверь права: `~/.ssh` 700, приватный ключ 600.

```bash
# Генерация ключа ed25519 (современный алгоритм, короткий и безопасный)
$ ssh-keygen -t ed25519 -C "kirill@work-laptop" -f ~/.ssh/id_ed25519
Generating public/private ed25519 key pair.
Enter passphrase (empty for no passphrase): [введи passphrase для защиты ключа]
Enter same passphrase again:
Your identification has been saved in /home/kirill/.ssh/id_ed25519
Your public key has been saved in /home/kirill/.ssh/id_ed25519.pub

# Проверить права доступа
$ ls -la ~/.ssh/
drwx------  2 kirill kirill 4096 Apr 16 12:00 .          # 700 — только owner
-rw-------  1 kirill kirill  411 Apr 16 12:00 id_ed25519  # 600 — приватный ключ
-rw-r--r--  1 kirill kirill   97 Apr 16 12:00 id_ed25519.pub  # 644 — публичный

# Исправить права, если неверные
$ chmod 700 ~/.ssh
$ chmod 600 ~/.ssh/id_ed25519
$ chmod 644 ~/.ssh/id_ed25519.pub
```

> 💡 Подсказка: `ed25519` предпочтительнее `rsa` — короче (251 байт vs 1674 байт), быстрее, не уступает в безопасности при размере RSA 2048. Если сервер требует RSA, используй минимум 4096 бит: `ssh-keygen -t rsa -b 4096`.

### Задание 2. authorized_keys

1. Добавь публичный ключ на тестовый хост (VM) в `~/.ssh/authorized_keys`.
2. Войди без пароля.

```bash
# Способ 1: ssh-copy-id (удобно, если доступ по паролю ещё работает)
$ ssh-copy-id -i ~/.ssh/id_ed25519.pub user@192.168.1.50

# Способ 2: вручную
$ cat ~/.ssh/id_ed25519.pub | ssh user@192.168.1.50 \
  'mkdir -p ~/.ssh && cat >> ~/.ssh/authorized_keys && chmod 700 ~/.ssh && chmod 600 ~/.ssh/authorized_keys'

# Проверить подключение без пароля
$ ssh -o PasswordAuthentication=no user@192.168.1.50 "echo OK"
OK

# Формат строки в authorized_keys:
# ssh-ed25519 AAAA...base64... comment
# Можно добавить ограничения:
# from="192.168.1.*",no-pty,no-port-forwarding ssh-ed25519 AAAA... readonly-key
```

### Задание 3. ssh-agent

1. `eval "$(ssh-agent -s)"` → `ssh-add` — зачем agent forwarding (осторожно с безопасностью)?

```bash
# Запустить агент и добавить ключ
$ eval "$(ssh-agent -s)"
Agent pid 12345
$ ssh-add ~/.ssh/id_ed25519
Enter passphrase for /home/kirill/.ssh/id_ed25519:
Identity added: /home/kirill/.ssh/id_ed25519

# Проверить загруженные ключи
$ ssh-add -l
256 SHA256:abc...xyz kirill@work-laptop (ED25519)

# Agent forwarding: позволяет использовать локальные ключи на промежуточных хостах
$ ssh -A user@bastion  # агент доступен на bastion
# На bastion: можно подключиться к internal без копирования ключей на bastion
[bastion]$ ssh user@internal  # использует ключ с твоего ноутбука
```

**Риски agent forwarding:** если bastion скомпрометирован, злоумышленник может использовать твой агент для подключения к другим хостам. **Альтернатива:** `ProxyJump` (соединение туннелируется через bastion без форвардинга агента).

### Задание 4. Конфиг

1. Создай `~/.ssh/config` с `Host`, `HostName`, `User`, `IdentityFile`, `Port`.

**Пример `~/.ssh/config` с полными аннотациями:**

```
# ~/.ssh/config
# Права: chmod 600 ~/.ssh/config

# ---- НАСТРОЙКИ ПО УМОЛЧАНИЮ ----
Host *
    # Алгоритмы ключей в порядке предпочтения
    HostKeyAlgorithms ssh-ed25519,ecdsa-sha2-nistp256,rsa-sha2-512,rsa-sha2-256
    # Таймаут установки соединения (секунды)
    ConnectTimeout 10
    # Кол-во попыток аутентификации
    NumberOfPasswordPrompts 1
    # Keepalive: пинговать сервер каждые 60 сек, макс 3 пропуска
    ServerAliveInterval 60
    ServerAliveCountMax 3
    # Переиспользовать соединение (ControlMaster)
    ControlMaster auto
    ControlPath ~/.ssh/control/%r@%h:%p
    ControlPersist 10m

# ---- ПРОДАКШН БАСТИОН ----
Host bastion
    HostName 203.0.113.10          # реальный IP или DNS
    User deploy                    # пользователь на сервере
    Port 22                        # порт SSH (по умолчанию 22)
    IdentityFile ~/.ssh/id_ed25519 # приватный ключ
    # Не форвардить агент на бастион (безопаснее)
    ForwardAgent no

# ---- ВНУТРЕННИЙ СЕРВЕР (через бастион) ----
Host internal-db
    HostName 10.0.1.50             # внутренний IP (недоступен напрямую)
    User postgres
    IdentityFile ~/.ssh/id_ed25519
    # Прыгаем через бастион
    ProxyJump bastion

# ---- DEV СЕРВЕР ----
Host dev
    HostName dev.example.com
    User kirill
    Port 2222                      # нестандартный порт
    IdentityFile ~/.ssh/id_ed25519_dev
    # Пробросить локальный порт (8080 → 80 на dev)
    LocalForward 8080 localhost:80

# ---- ЛОКАЛЬНАЯ VM ----
Host vm-*
    User vagrant
    IdentityFile ~/.vagrant.d/insecure_private_key
    StrictHostKeyChecking no       # для тестовых VM (не в продакшне!)
    UserKnownHostsFile /dev/null   # не сохранять fingerprint VM
```

```bash
# Использование после настройки конфига:
$ ssh bastion          # вместо: ssh -i ~/.ssh/id_ed25519 deploy@203.0.113.10
$ ssh internal-db      # вместо: ssh -J deploy@203.0.113.10 postgres@10.0.1.50
$ ssh dev              # вместо: ssh -p 2222 kirill@dev.example.com
```

### Задание 5. Local port forward

1. `ssh -L 8080:localhost:80 user@remote` — доступ к вебу на remote через localhost:8080.

**Диаграмма Local Port Forward (`-L`):**

```
Ноутбук (localhost)              Remote сервер (203.0.113.10)
                                         |
[браузер]→→→→→→→→→→→→→→→→→→→→→→→→→→→→→→→→→→→|→→→→→[внутренний сервис :80]
     :8080                     SSH-туннель    |
                                             |
Команда: ssh -L 8080:localhost:80 user@203.0.113.10
              ^локальный   ^куда на remote   ^через какой хост SSH

# Более сложный вариант: доступ к третьему хосту через SSH-сервер
# ssh -L 5432:db.internal:5432 user@bastion
# localhost:5432 → bastion → db.internal:5432
```

```bash
# Подключиться к PostgreSQL на remote (недоступен напрямую)
$ ssh -N -L 5432:localhost:5432 user@remote-server
# -N = не запускать команду, только туннель
# -f = уйти в фон (с -N)

# В другом терминале:
$ psql -h localhost -p 5432 -U postgres mydb
# Подключается к PostgreSQL на remote через туннель

# Доступ к панели управления Kubernetes, которая только внутри кластера:
$ ssh -N -L 8001:localhost:8001 user@k8s-node
$ kubectl --server=https://localhost:8001 get pods
```

> 💡 Подсказка: `-N` не запускает shell, только поднимает туннель. Добавь `-f` чтобы отправить в фон: `ssh -fN -L 8080:localhost:80 user@remote`. Закрыть туннель: `pkill -f 'ssh -fN'`.

### Задание 6. Remote port forward

1. `ssh -R 9000:localhost:3000 user@remote` — когда нужен доступ извне к локальному сервису (понимание рисков).

```
Remote сервер (203.0.113.10)         Ноутбук (localhost)
         |                                    |
[внешний клиент]→:9000→→→→→SSH-туннель→→→→→:3000→→→[локальный dev-сервер]

Команда: ssh -R 9000:localhost:3000 user@203.0.113.10
              ^remote порт  ^local:порт   ^SSH сервер
```

**Риски Remote Forward:** любой, кто может подключиться к `remote:9000`, получает доступ к твоему локальному сервису. По умолчанию слушает только `127.0.0.1:9000` на remote. Чтобы слушать все интерфейсы — нужно `GatewayPorts yes` в `sshd_config` на remote.

### Задание 7. Dynamic SOCKS

1. `ssh -D 1080 user@remote` + `curl --socks5 localhost:1080` — базовый прокси.

```bash
# Создать SOCKS5 прокси через remote
$ ssh -fN -D 1080 user@remote

# Использовать прокси
$ curl --socks5 localhost:1080 https://ifconfig.me
203.0.113.10  # ← видит IP remote, не твой

# Можно настроить браузер на SOCKS5 localhost:1080
# или использовать proxychains
```

### Задание 8. ProxyJump

1. Подключение через бастион: `ssh -J bastion user@internal`.

**`ProxyJump` vs Agent Forwarding:**

```
ProxyJump (-J):
Ноутбук → SSH-соединение к bastion → SSH-туннель к internal
[приватный ключ остаётся на ноутбуке, используется для обоих hop'ов]
Bastion видит: входящее соединение с ноутбука, исходящее к internal

Agent Forwarding (-A):
Ноутбук → SSH к bastion → SSH к internal (через агент на bastion)
[агент доступен на bastion — риск при компрометации]
```

```bash
# Одноразовое использование
$ ssh -J deploy@bastion.example.com kirill@10.0.1.50

# Несколько хопов
$ ssh -J bastion,internal-gw kirill@final-target

# В конфиге (рекомендуется):
# Host final-target
#     ProxyJump bastion,internal-gw

# Копирование файлов через бастион
$ scp -J bastion kirill@10.0.1.50:/path/to/file ./local/
```

### Задание 9. Безопасность

1. Отключи вход по паролю на тестовой VM (`PasswordAuthentication no`) — только после проверки ключей.
2. Зачем `AllowUsers` / fail2ban?

**Минимальный безопасный `/etc/ssh/sshd_config`:**

```
# /etc/ssh/sshd_config

# Порт (смена порта — не безопасность, но снижает спам в логах)
Port 22

# Слушать только на нужных адресах (если несколько интерфейсов)
# ListenAddress 0.0.0.0

# Только SSH v2
Protocol 2

# Отключить вход по паролю (ТОЛЬКО после настройки ключей!)
PasswordAuthentication no

# Отключить root логин
PermitRootLogin no

# Разрешить только конкретных пользователей
AllowUsers kirill deploy

# Максимум попыток аутентификации на одно соединение
MaxAuthTries 3

# Таймаут для ввода пароля/ключа (секунды)
LoginGraceTime 30

# Отключить X11 forwarding (если не нужен)
X11Forwarding no

# Не показывать системную информацию при входе
PrintLastLog no

# Использовать современные алгоритмы
HostKeyAlgorithms ssh-ed25519,ecdsa-sha2-nistp256
KexAlgorithms curve25519-sha256,ecdh-sha2-nistp256

# После изменения — проверить синтаксис и перезапустить:
# sudo sshd -t  # проверка конфига без перезапуска
# sudo systemctl reload sshd
```

**Зачем fail2ban:** автоматически блокирует IP после N неудачных попыток входа по SSH. Защита от brute-force атак. Смотри `/var/log/auth.log` или `journalctl -u ssh` для примеров атак.

### Задание 10. Сводка

1. Нарисуй схему: ноутбук → бастион → внутренний сервис с `-L` и `-J`.

```
╔══════════════════════════════════════════════════════════════════════╗
║  Схема: доступ к внутренней БД через бастион                        ║
╠══════════════════════════════════════════════════════════════════════╣
║                                                                      ║
║  [Ноутбук]                [Бастион]              [PostgreSQL]        ║
║  localhost:5432   ←SSH-туннель→  10.0.0.5:22   →→→  10.0.1.50:5432 ║
║       |                                                   |          ║
║  psql -h localhost:5432                          только внутри VPC   ║
║                                                                      ║
║  Команды:                                                            ║
║  # 1. Поднять туннель через бастион к PostgreSQL                     ║
║  ssh -fN -J deploy@bastion.example.com \                             ║
║      -L 5432:10.0.1.50:5432 \                                        ║
║      deploy@10.0.1.50                                                ║
║                                                                      ║
║  # 2. Подключиться к PostgreSQL "локально"                           ║
║  psql -h localhost -p 5432 -U myapp mydb                             ║
╚══════════════════════════════════════════════════════════════════════╝
```

---

## Полезные ссылки

- [ssh_config man page](https://man.openbsd.org/ssh_config) — все опции конфига SSH клиента
- [sshd_config man page](https://man.openbsd.org/sshd_config) — все опции конфига SSH сервера
- [SSH Tunneling Explained](https://goteleport.com/blog/ssh-tunneling-explained/) — наглядный разбор всех типов туннелей
- [Mozilla SSH Security Guidelines](https://infosec.mozilla.org/guidelines/openssh) — рекомендации по безопасной настройке
- [ssh-audit](https://github.com/jtesta/ssh-audit) — аудит безопасности SSH-сервера

---

## Чекпоинты готовности

- [ ] Настроил ключи и минимальный ssh config
- [ ] Понимаю local/remote port forwarding
- [ ] Умею использовать ProxyJump
- [ ] Знаю риски agent forwarding и remote forward
- [ ] Могу усилить sshd на учебном сервере
