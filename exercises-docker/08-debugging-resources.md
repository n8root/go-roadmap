# 08. Отладка, логи, лимиты ресурсов

## Цель
Заходить в контейнер, снимать метрики, ограничивать CPU/RAM, диагностировать типичные ошибки.

---

## Задания

### Задание 1. exec — частые сценарии отладки

```sh
# Интерактивный shell:
docker exec -it docker-lab-redis sh

# Выполнить одну команду:
docker exec docker-lab-redis redis-cli PING
# PONG

# Выполнить команду от другого пользователя:
docker exec -u root docker-lab-redis sh -c 'cat /etc/passwd'

# Подключиться к Redis CLI:
docker exec -it docker-lab-redis redis-cli
# 127.0.0.1:6379> SET foo bar
# OK
# 127.0.0.1:6379> GET foo
# "bar"
# 127.0.0.1:6379> INFO server | grep redis_version

# Проверить переменные окружения в контейнере:
docker exec myapp env | sort

# Проверить открытые порты внутри контейнера:
docker exec myapp sh -c 'ss -tlnp'
# или
docker exec myapp sh -c 'netstat -tlnp 2>/dev/null || cat /proc/net/tcp'

# Проверить DNS из контейнера:
docker exec myapp sh -c 'getent hosts redis && cat /etc/resolv.conf'
```

> 💡 Подсказка: если в контейнере нет shell (distroless), используй ephemeral debug container: `docker debug myapp` (требует Docker Desktop) или sidecar-контейнер с той же сетью (задание 8).

### Задание 2. cp и logs — извлечение данных

```sh
# Вытащить файл из контейнера на хост:
docker cp docker-lab-redis:/data/dump.rdb ./backup/

# Скопировать файл в контейнер:
docker cp ./my-config.conf docker-lab-redis:/tmp/

# Вытащить целую директорию:
docker cp myapp:/var/log/app ./logs/

# Логи с фильтрацией:
docker logs --since 10m docker-lab-redis           # за последние 10 минут
docker logs --since 2024-04-16T12:00:00 myapp       # с конкретного времени
docker logs --tail 100 myapp                         # последние 100 строк
docker logs -f --tail 50 myapp                       # follow последних 50 строк

# Логи нескольких сервисов через compose:
docker compose logs -f --tail 20 app db

# Логи с timestamps:
docker logs --timestamps myapp 2>&1 | grep ERROR
```

### Задание 3. inspect events — мониторинг событий

```sh
# В первом терминале — слушаем события:
docker events --filter container=myapp
# или события Docker в целом:
docker events

# Во втором терминале — перезапускаем:
docker restart myapp

# Вывод events:
# 2024-04-16T12:00:01 container kill myapp (signal=15, ...)
# 2024-04-16T12:00:02 container die myapp (exitCode=0, ...)
# 2024-04-16T12:00:02 container start myapp (...)

# Фильтры events:
docker events --filter type=container --filter event=die
docker events --filter image=postgres --since 30m
```

### Задание 4. stats — мониторинг ресурсов в реальном времени

```sh
# Все контейнеры (обновляется каждую секунду):
docker stats

# Снапшот (без live-обновления):
docker stats --no-stream

# Пример вывода:
# CONTAINER ID   NAME                CPU %   MEM USAGE / LIMIT     MEM %   NET I/O           BLOCK I/O
# a1b2c3d4e5f6   docker-lab-redis    0.12%   7.234MiB / 256MiB     2.82%   1.2kB / 800B      4.1MB / 2.3MB
# b2c3d4e5f6a7   docker-lab-whoami   0.00%   2.113MiB / 7.64GiB    0.03%   648B / 0B         0B / 0B
```

**Интерпретация столбцов**:
- `CPU %` — процент от одного CPU core. >100% = используется несколько ядер
- `MEM USAGE / LIMIT` — текущее потребление / максимум (если лимит не задан — RAM хоста)
- `MEM %` — процент использованного лимита памяти
- `NET I/O` — сетевой трафик (in/out) за жизнь контейнера
- `BLOCK I/O` — дисковый I/O (read/write) за жизнь контейнера

```sh
# Задать лимит памяти при запуске:
docker run -d --name limited-app -m 64m --memory-swap 64m myapp
# --memory-swap = memory + swap; если равно memory — swap не используется

# Проверить лимиты из inspect:
docker inspect myapp --format='{{.HostConfig.Memory}} bytes = {{.HostConfig.Memory | printf "%.0f"}} bytes'
```

> 💡 Подсказка: если `MEM USAGE` приближается к `LIMIT` — жди OOM Kill. При превышении лимита Docker убивает процесс с кодом 137 (SIGKILL). Проверяй через `docker inspect` поле `OOMKilled: true`.

### Задание 5. Top процессов

```sh
# Процессы в контейнере (с PID хоста):
docker top myapp
# UID   PID    PPID   C   STIME   TTY   TIME      CMD
# 1001  12345  12300  0   12:00   ?     00:00:01  /app
# 1001  12346  12345  0   12:00   ?     00:00:00  /app: worker

# PID 12345 на хосте — реальный PID процесса в хостовом пространстве имён
# Внутри контейнера этот же процесс виден как PID 1

# Сопоставление PID контейнера ↔ PID хоста:
docker exec myapp cat /proc/1/status | grep Pid
# Pid:    1       ← PID внутри контейнера
# NSpid:  1 12345 ← NSpid: namespace PID, host PID
```

### Задание 6. Ошибка "no space left on device"

```sh
# Проверить место внутри контейнера:
docker exec myapp df -h
# Filesystem      Size  Used Avail Use% Mounted on
# overlay         50G   48G  2.0G  96% /           ← почти полный!

# Проверить место на хосте (Docker использует /var/lib/docker):
df -h /var/lib/docker

# Найти большие файлы внутри контейнера:
docker exec myapp sh -c 'du -sh /* 2>/dev/null | sort -rh | head -10'

# Очистка Docker:
docker system prune -f            # контейнеры, сети, dangling образы
docker system prune -af           # + все неиспользуемые образы
docker volume prune -f            # неиспользуемые volumes

# Симуляция нехватки места (тест):
docker run --rm -it --storage-opt size=10m alpine sh -c \
  'dd if=/dev/zero of=/bigfile bs=1M count=15; echo "done"'
# dd: error writing '/bigfile': No space left on device
```

### Задание 7. Crash loop — диагностика и отладка

```sh
# Создаём контейнер с постоянным падением:
docker run -d --name crasher --restart=on-failure:5 \
  alpine sh -c 'echo "Starting..."; sleep 2; echo "Crashing!"; exit 1'

# Смотрим на crash loop:
docker ps -a
# NAME      STATUS                        RESTARTS
# crasher   Restarting (1) 2 seconds ago  3 (last: 5s ago)

# Ключевые поля из docker inspect:
docker inspect crasher --format='
State:
  Status:       {{.State.Status}}
  ExitCode:     {{.State.ExitCode}}
  OOMKilled:    {{.State.OOMKilled}}
  RestartCount: {{.RestartCount}}
  Error:        {{.State.Error}}'

# Логи предыдущего запуска:
docker logs crasher
# Starting...
# Crashing!

# Пошаговая диагностика crash loop:
# 1. Проверить код выхода:
docker inspect crasher --format='ExitCode: {{.State.ExitCode}}'
# ExitCode: 1  (приложение упало), 137 (OOM/SIGKILL), 139 (segfault)

# 2. Проверить OOM:
docker inspect crasher --format='OOMKilled: {{.State.OOMKilled}}'
# OOMKilled: true → нужно увеличить лимит памяти

# 3. Читать логи с --previous (предыдущий запуск):
# (нет встроенной команды, но логи сохраняются)
docker logs crasher 2>&1 | tail -50
```

**Коды выхода**:
| Код | Причина |
|-----|---------|
| 0   | Успешное завершение |
| 1   | Общая ошибка приложения |
| 2   | Неправильное использование команды |
| 125 | Ошибка самого Docker |
| 126 | Команда найдена, но не может выполниться |
| 127 | Команда не найдена |
| 137 | SIGKILL (OOM или принудительная остановка) |
| 139 | Segmentation fault |
| 143 | SIGTERM (graceful shutdown) |

> 💡 Подсказка: для отладки падающего контейнера переопредели entrypoint: `docker run --entrypoint sh -it myapp` — попадёшь в shell вместо запуска приложения. Так можно исследовать файловую систему образа.

### Задание 8. Sidecar debug container — отладка сети

```sh
# Запуск netshoot в сети другого контейнера:
docker run --rm -it \
  --network container:docker-lab-whoami \
  nicolaka/netshoot

# Внутри netshoot — полный арсенал сетевых инструментов:
# ping, curl, dig, nslookup, tcpdump, ss, netstat, iftop, iperf3, etc.

# Проверить DNS:
dig redis
# ;; ANSWER SECTION:
# redis.   600  IN  A  172.20.0.3

# Проверить HTTP-соединение:
curl -v http://app:8080/health

# Сниффинг трафика:
tcpdump -i any -nn port 8080 -w /tmp/capture.pcap

# Проверить открытые соединения:
ss -tlnp
# State  Recv-Q Send-Q  Local Address:Port
# LISTEN 0      128     0.0.0.0:8080
```

**Для distroless/scratch контейнеров** (без shell):
```sh
# Docker Desktop — ephemeral debug container:
docker debug myapp --image nicolaka/netshoot

# Или через nsenter на хосте (нужен root):
PID=$(docker inspect myapp --format='{{.State.Pid}}')
nsenter -t $PID -n ss -tlnp  # войти в сетевое пространство имён
```

> 💡 Подсказка: `--network container:<name>` монтирует сетевой стек другого контейнера. Sidecar видит те же сетевые интерфейсы, порты и DNS что и основной контейнер — как будто вы внутри него.

### Задание 9. Права на volume — permission denied

```sh
# Симптом: контейнер не может писать в bind-mount
docker run --rm -v /data/myapp:/app/data myapp
# open /app/data/config.json: permission denied

# Диагностика:
ls -la /data/myapp
# drwxr-x--- 2 root root 4096 ...  ← директория принадлежит root

docker inspect myapp --format='{{.Config.User}}'
# 10001  ← контейнер работает как uid=10001, но dir принадлежит root

# Решения:
# 1. Изменить владельца директории на хосте:
sudo chown -R 10001:10001 /data/myapp

# 2. Добавить права на запись:
sudo chmod 775 /data/myapp

# 3. Задать пользователя при запуске:
docker run --rm --user 0 -v /data/myapp:/app/data myapp  # root (не рекомендуется)

# 4. init-контейнер для смены прав (в compose):
services:
  init-permissions:
    image: alpine
    command: chown -R 10001:10001 /data
    volumes:
      - mydata:/data
    user: root

  app:
    depends_on:
      init-permissions:
        condition: service_completed_successfully

# 5. SELinux: добавить :Z для relabeling:
docker run -v /data/myapp:/app/data:Z myapp
```

### Задание 10. Плейбук инцидента: контейнер не отвечает

```
Шаг 1: Проверить состояние контейнера
─────────────────────────────────────
docker ps -a | grep myapp
→ Up? Exited? Restarting?

Шаг 2: Читать логи
──────────────────
docker logs --tail 100 myapp
docker compose logs --since 5m myapp
→ Паника? OOM? Ошибка подключения к БД?

Шаг 3: Inspect — детали состояния
───────────────────────────────────
docker inspect myapp --format='
  Status:       {{.State.Status}}
  ExitCode:     {{.State.ExitCode}}
  OOMKilled:    {{.State.OOMKilled}}
  RestartCount: {{.RestartCount}}
  Health:       {{.State.Health.Status}}'

Шаг 4: Проверить ресурсы
─────────────────────────
docker stats --no-stream myapp
→ MEM% близко к 100%? CPU% аномально высокий?

Шаг 5: Проверить сеть
──────────────────────
docker run --rm --network container:myapp nicolaka/netshoot curl -v http://localhost:8080/health
docker exec myapp getent hosts db  # резолвится ли имя БД?

Шаг 6: Проверить диск
───────────────────────
docker exec myapp df -h
docker system df

Шаг 7: Проверить хост
───────────────────────
free -h          # нет ли нехватки RAM на хосте?
df -h            # нет ли нехватки диска?
dmesg | grep -i oom  # OOM killer на уровне ядра?
```

---

## Полезные ссылки

- [docker exec reference](https://docs.docker.com/engine/reference/commandline/exec/)
- [docker stats reference](https://docs.docker.com/engine/reference/commandline/stats/)
- [nicolaka/netshoot — network troubleshooting](https://github.com/nicolaka/netshoot)
- [Runtime metrics — cgroups](https://docs.docker.com/config/containers/runmetrics/)
- [Logging drivers overview](https://docs.docker.com/config/containers/logging/configure/)

---

## Чекпоинты готовности

- [ ] Уверенно использую `exec`, `logs`, `inspect`
- [ ] Ставлю лимиты памяти/CPU и читаю `stats`
- [ ] Знаю типичные причины crash loop и disk full
- [ ] Умею отлаживать сеть через sidecar
- [ ] Понимаю проблемы прав на volume
