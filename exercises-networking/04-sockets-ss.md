# 04. Сокеты, `ss`, прослушивание портов

## Цель
Видеть открытые порты, состояния TCP, понимать LISTEN, ESTABLISHED, backlog; связывать с процессами.

---

## Задания

### Задание 1. ss

1. `ss -lntp` — все listening TCP с PID/процессом (нужен sudo для всех процессов).
2. `ss -lunp` — UDP listening.

**Аннотированный вывод `ss -lntp`:**

```bash
$ sudo ss -lntp
State    Recv-Q  Send-Q  Local Address:Port   Peer Address:Port  Process
LISTEN   0       128     0.0.0.0:22           0.0.0.0:*          users:(("sshd",pid=892,fd=3))
# ^состояние ^принято ^backlog ^слушает на всех IPv4 ^от кого угодно ^процесс(PID, дескриптор)
LISTEN   0       128     0.0.0.0:80           0.0.0.0:*          users:(("nginx",pid=1234,fd=6))
LISTEN   0       511     0.0.0.0:443          0.0.0.0:*          users:(("nginx",pid=1234,fd=7))
# backlog 511 — nginx принимает больше соединений в очередь
LISTEN   0       128     127.0.0.1:5432       0.0.0.0:*          users:(("postgres",pid=2341,fd=5))
# 127.0.0.1 — слушает только на loopback (не доступен снаружи)
LISTEN   0       128     :::22                :::*               users:(("sshd",pid=892,fd=4))
# ::: — слушает на всех IPv6-адресах (и IPv4 через dual-stack, если не отключено)
```

**Расшифровка флагов `ss`:**
- `-l` — только listening (слушающие) сокеты
- `-n` — не резолвить имена (показывать числа: порты, IP)
- `-t` — только TCP
- `-u` — только UDP
- `-p` — показать процессы (требует sudo для чужих процессов)
- `-a` — все сокеты (включая ESTABLISHED)

**Сравнение `ss` и `lsof -i`:**

| Задача                              | `ss`                            | `lsof -i`                          |
|-------------------------------------|---------------------------------|------------------------------------|
| Все listening TCP                   | `ss -lntp`                      | `lsof -iTCP -sTCP:LISTEN`         |
| Кто занял порт 8080                 | `ss -lntp sport = :8080`        | `lsof -iTCP:8080 -sTCP:LISTEN`    |
| Все соединения к хосту              | `ss -tnp dst 1.2.3.4`           | `lsof -i@1.2.3.4`                 |
| Unix-сокеты                         | `ss -xlp`                       | `lsof -U`                         |
| Скорость                            | Очень быстро (netlink)          | Медленнее (чтение /proc)          |
| Доп. инфо о файлах                  | Нет                             | Да (все файлы процесса)           |

> 💡 Подсказка: `ss` быстрее `netstat` (устаревший) и `lsof` для сетевых задач, так как использует netlink API ядра напрямую. На высоконагруженных серверах разница заметна.

### Задание 2. Состояния TCP

1. Список: LISTEN, SYN-SENT, SYN-RECEIVED, ESTABLISHED, FIN-WAIT-1/2, CLOSE-WAIT, TIME-WAIT — кратко что означает каждое.
2. Почему много `TIME_WAIT` после нагрузочного теста?

**Упрощённая диаграмма TCP-автомата:**

```
                    CLOSED
                      |
         (passive     |      (active open
          open)       |       — клиент)
            ↓    listen()     ↓
          LISTEN ←────────────|
            |                 |
     SYN    |          SYN    |
   получен  |         отправлен
            ↓                 ↓
       SYN-RECEIVED       SYN-SENT
            |                 |
     SYN+ACK отправлен   SYN+ACK получен
     ACK получен         ACK отправлен
            ↓                 ↓
         ESTABLISHED ←────────┘
            |
     (закрытие соединения)
            |
     ┌──────┴──────┐
  Активная       Пассивная
  сторона        сторона
  (первой        (ждёт FIN)
  шлёт FIN)
     ↓               ↓
  FIN-WAIT-1      CLOSE-WAIT
     ↓               ↓
  FIN-WAIT-2      LAST-ACK
     ↓               ↓
  TIME-WAIT      CLOSED
     ↓
  CLOSED (через 2*MSL ≈ 60–120 сек)
```

**Что означает каждое состояние:**

| Состояние      | Описание                                                    |
|----------------|-------------------------------------------------------------|
| `LISTEN`       | Сервер ждёт входящих соединений                            |
| `SYN-SENT`     | Клиент отправил SYN, ждёт SYN-ACK                          |
| `SYN-RECEIVED` | Сервер получил SYN, отправил SYN-ACK, ждёт ACK             |
| `ESTABLISHED`  | Соединение установлено, данные передаются                  |
| `FIN-WAIT-1`   | Активная сторона отправила FIN, ждёт ACK                   |
| `FIN-WAIT-2`   | ACK получен, ждёт FIN от другой стороны                    |
| `CLOSE-WAIT`   | Получен FIN, приложение ещё не закрыло сокет               |
| `LAST-ACK`     | Пассивная сторона отправила FIN, ждёт финального ACK       |
| `TIME-WAIT`    | Ждём 2*MSL (60–120с), чтобы убедиться в доставке последнего ACK |
| `CLOSED`       | Соединение полностью закрыто                               |

**Почему много `TIME_WAIT`:** каждое закрытое соединение остаётся в `TIME_WAIT` ~60 секунд. После нагрузочного теста с тысячами коротких соединений — тысячи сокетов в `TIME_WAIT`. Это нормально. Патологии: исчерпание ephemeral-портов (все ~28 000 заняты `TIME_WAIT`).

```bash
# Подсчёт состояний
$ ss -tan | awk 'NR>1 {print $1}' | sort | uniq -c | sort -rn
   1842 TIME-WAIT
    156 ESTABLISHED
      8 LISTEN
      2 CLOSE-WAIT
```

### Задание 3. Соединение с сервером

1. Запусти `nc -l 0.0.0.0 7777` в одном терминале, подключись `nc localhost 7777` с другого.
2. В третьем терминале: `ss -tnp | grep 7777` — состояние соединения.

```bash
# Терминал 1 — сервер
$ nc -l 0.0.0.0 7777

# Терминал 2 — клиент
$ nc localhost 7777

# Терминал 3 — наблюдение
$ ss -tnp | grep 7777
ESTAB  0  0  127.0.0.1:7777   127.0.0.1:48210  users:(("nc",pid=5432,fd=4))
ESTAB  0  0  127.0.0.1:48210  127.0.0.1:7777   users:(("nc",pid=5433,fd=3))
# Оба конца соединения видны: сервер (7777) и клиент (случайный ephemeral порт)
```

### Задание 4. Локальные сокеты

1. `ss -xlp` — Unix domain sockets; найди сокет docker или ssh-agent.

```bash
$ ss -xlp
Netid  State   Recv-Q  Send-Q  Local Address:Port                     Peer Address:Port
u_str  LISTEN  0       128     /var/run/docker.sock 0                 * 0
u_str  LISTEN  0       128     /run/user/1000/ssh-9AbCdE/agent.12345  * 0
u_str  LISTEN  0       4096    /run/systemd/private/journal.socket    * 0
```

Unix-сокеты используются для **межпроцессного взаимодействия на одном хосте** — быстрее TCP-сокетов (нет сетевого стека), безопаснее (права доступа файловой системы).

### Задание 5. Backlog

1. Прочитай `man listen` — параметр backlog; что происходит при переполнении очереди accept?

**Как работает backlog:**

```
Входящие SYN          Очередь SYN            Очередь accept()
                      (incomplete queue)      (complete queue)
                                             backlog = 128
  SYN →→→→→→→  [SYN-RECEIVED × N]  →→→→  [ESTABLISHED × backlog]
                      ↓                           ↓
                (SYN-ACK отправлен)      app вызывает accept()
                                         и забирает соединение

  Что происходит при переполнении:
  - Очередь accept() полна → новый ESTABLISHED игнорируется
  - Клиент ждёт, повторяет попытку (backoff)
  - В логах сервера: "accept: Too many open files" или просто потери
```

Параметры ядра, влияющие на backlog:
```bash
# Максимальная глубина очереди accept (ограничивает backlog)
sysctl net.core.somaxconn         # обычно 128 или 4096

# Максимум SYN в очереди (incomplete)
sysctl net.ipv4.tcp_max_syn_backlog  # обычно 512 или 1024
```

> 💡 Подсказка: для высоконагруженных серверов (nginx, PostgreSQL) увеличивают `net.core.somaxconn` до 1024–65535 и соответственно backlog в конфиге приложения. Иначе при пике соединений появляются `connection refused` или задержки установки.

### Задание 6. `lsof -i`

1. `sudo lsof -iTCP:22 -sTCP:LISTEN` — кто слушает SSH.

```bash
$ sudo lsof -iTCP:22 -sTCP:LISTEN
COMMAND  PID  USER  FD  TYPE DEVICE SIZE/OFF NODE NAME
sshd     892  root  3u  IPv4  19234  0t0      TCP  *:ssh (LISTEN)
sshd     892  root  4u  IPv6  19235  0t0      TCP  *:ssh (LISTEN)
```

### Задание 7. ephemeral ports

1. Диапазон локальных портов для исходящих соединений: `sysctl net.ipv4.ip_local_port_range`.

```bash
$ sysctl net.ipv4.ip_local_port_range
net.ipv4.ip_local_port_range = 32768   60999
# ~28 000 портов для исходящих соединений
```

При исчерпании ephemeral-портов новые исходящие соединения получают `EADDRINUSE`. Решение:
```bash
# Расширить диапазон (временно)
sudo sysctl -w net.ipv4.ip_local_port_range="10000 65535"
```

### Задание 8. IPv6 mapped

1. `ss -ltnp` показывает `:::port` — что значит `:::`?

`:::22` означает слушать на **всех IPv6-адресах**, но при включённом `IPV6_V6ONLY=0` (по умолчанию на Linux) — также и на IPv4 через **IPv4-mapped IPv6-адреса** (`::ffff:0.0.0.0`).

Соединение с `127.0.0.1:22` будет отображено как источник `::ffff:127.0.0.1` в IPv6-сокете. Можно принудительно разделить:
```bash
sysctl net.ipv6.bindv6only=1  # только чистый IPv6
```

### Задание 9. Практика отладки

1. Симптом: «порт уже занят» — команды, чтобы найти PID и убить процесс безопасно.

```bash
# Найти, кто занял порт 8080
$ sudo ss -lntp sport = :8080
LISTEN  0  128  *:8080  *:*  users:(("my-server",pid=12345,fd=7))

# Или через lsof
$ sudo lsof -iTCP:8080 -sTCP:LISTEN
COMMAND    PID  USER  ...
my-server  12345 app  ...

# Сначала пробуем graceful shutdown
$ kill -SIGTERM 12345

# Ждём несколько секунд, проверяем
$ ss -lntp sport = :8080  # если ещё занят:

# Принудительное завершение (крайний случай)
$ kill -SIGKILL 12345
```

> 💡 Подсказка: после `kill -SIGKILL` сокет в `TIME_WAIT` всё равно занят 60 секунд. Чтобы немедленно переиспользовать порт: `sysctl net.ipv4.tcp_tw_reuse=1` или `SO_REUSEADDR` в коде сервера.

### Задание 10. Сводка

1. Таблица: симптом (не коннектится / слушает не тот процесс) → команда → что смотреть в выводе.

| Симптом                              | Команда                              | На что смотреть                        |
|--------------------------------------|--------------------------------------|----------------------------------------|
| «Connection refused» на порту        | `ss -lntp sport = :PORT`             | Есть ли `LISTEN`? Правильный PID?      |
| Порт занят при запуске               | `ss -lntp sport = :PORT`             | Кто слушает, `kill` по PID             |
| Соединение зависает (не ESTABLISHED) | `ss -tn dst HOST`                    | Состояние: SYN-SENT (нет ответа)?      |
| Много `CLOSE_WAIT`                   | `ss -tn state close-wait`            | Приложение не закрывает сокеты         |
| Слушает не тот интерфейс             | `ss -lntp`                           | Local Address: `127.0.0.1` vs `0.0.0.0`|
| Unix-сокет недоступен                | `ss -xlp`, `ls -la /var/run/docker.sock` | Права доступа к файлу сокета        |

---

## Полезные ссылки

- [ss man page](https://man7.org/linux/man-pages/man8/ss.8.html) — официальная документация
- [TCP State Diagram (RFC 793)](https://www.rfc-editor.org/rfc/rfc793#section-3.2) — оригинальная диаграмма состояний
- [Cloudflare: SYN packet handling in the wild](https://blog.cloudflare.com/syn-packet-handling-in-the-wild/) — детальный разбор backlog и SYN flood
- [Linux TCP tuning](https://cromwell-intl.com/open-source/performance-tuning/tcp.html) — настройка параметров ядра для производительности
- [lsof man page](https://man7.org/linux/man-pages/man8/lsof.8.html) — документация lsof

---

## Чекпоинты готовности

- [ ] Использую `ss -lntp` и связываю порт с PID
- [ ] Понимаю основные состояния TCP и TIME_WAIT
- [ ] Знаю Unix-сокеты и когда они применяются
- [ ] Понимаю backlog accept
- [ ] Умею диагностировать «address already in use»
