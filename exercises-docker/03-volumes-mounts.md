# 03. Тома и bind-mount

## Цель
Сохранять данные в named volumes, монтировать каталоги хоста, понимать права UID/GID в контейнере.

---

## Задания

### Задание 1. Named volume
1. `docker volume create lab-data`
2. `docker run --rm -v lab-data:/data alpine touch /data/file.txt`
3. `docker run --rm -v lab-data:/data alpine ls -la /data` — файл на месте?

```sh
docker volume create lab-data
# lab-data

docker run --rm -v lab-data:/data alpine touch /data/file.txt

docker run --rm -v lab-data:/data alpine ls -la /data
# total 8
# drwxr-xr-x    2 root     root          4096 Apr 16 12:00 .
# drwxr-xr-x    1 root     root          4096 Apr 16 12:00 ..
# -rw-r--r--    1 root     root             0 Apr 16 12:00 file.txt
```

> 💡 Подсказка: данные в named volume переживают удаление контейнера (`docker rm`). Это ключевое отличие от RW-слоя контейнера, который удаляется вместе с ним.

### Задание 2. Bind mount
1. В каталоге хоста `mkdir hostdir && echo hi > hostdir/a.txt`.
2. `docker run --rm -v "$PWD/hostdir:/mnt" alpine cat /mnt/a.txt`

```sh
mkdir hostdir && echo "Hello from host" > hostdir/a.txt

docker run --rm -v "$PWD/hostdir:/mnt" alpine cat /mnt/a.txt
# Hello from host

# Запись из контейнера на хост:
docker run --rm -v "$PWD/hostdir:/mnt" alpine sh -c 'echo "from container" > /mnt/b.txt'
ls hostdir/
# a.txt  b.txt   ← файл создан контейнером, виден на хосте
```

> 💡 Подсказка: bind-mount монтирует конкретный путь хоста. Изменения мгновенно видны с обеих сторон — это удобно для разработки (hot reload), но опасно в продакшене: контейнер имеет прямой доступ к файловой системе хоста.

### Задание 3. Только чтение
1. `docker run --rm -v "$PWD/hostdir:/mnt:ro" alpine sh -c 'echo x > /mnt/b.txt'` — ожидаемая ошибка?

```sh
docker run --rm -v "$PWD/hostdir:/mnt:ro" alpine sh -c 'echo x > /mnt/b.txt'
# sh: can't create /mnt/b.txt: Read-only file system
```

Флаг `:ro` (read-only) делает точку монтирования доступной только для чтения внутри контейнера. Используй его для конфигурационных файлов и секретов, которые контейнер должен читать, но не изменять.

### Задание 4. Где лежит volume

```sh
docker volume inspect lab-data
```

Пример вывода `docker volume inspect`:
```json
[
    {
        "CreatedAt": "2024-04-16T12:00:00Z",
        "Driver": "local",
        "Labels": {},
        "Mountpoint": "/var/lib/docker/volumes/lab-data/_data",
        "Name": "lab-data",
        "Options": {},
        "Scope": "local"
    }
]
```

`Mountpoint` — реальный путь на хосте, где Docker хранит данные тома. На Linux доступен напрямую (обычно требует sudo). На macOS/Windows Docker Desktop запускает Linux VM, поэтому путь находится внутри VM, а не на хосте.

### Задание 5. Права и UID — проблема и решение

Типичная проблема: контейнер создаёт файлы с UID, отличным от UID владельца на хосте.

```sh
# Запуск от пользователя 1000:
docker run --rm --user 1000:1000 -v "$PWD/hostdir:/mnt" alpine touch /mnt/newfile.txt
ls -la hostdir/newfile.txt
# -rw-r--r-- 1 kirill kirill 0 Apr 16 12:00 hostdir/newfile.txt
# UID 1000 = пользователь на хосте ← ОК

# Запуск от root (по умолчанию):
docker run --rm -v "$PWD/hostdir:/mnt" alpine touch /mnt/rootfile.txt
ls -la hostdir/rootfile.txt
# -rw-r--r-- 1 root root 0 Apr 16 12:00 hostdir/rootfile.txt
# UID 0 = root ← файл принадлежит root, нельзя редактировать без sudo!
```

**Решение**: передавай `--user $(id -u):$(id -g)` или задавай `USER` в Dockerfile с тем же UID, что и на хосте.

```sh
docker run --rm --user "$(id -u):$(id -g)" -v "$PWD/hostdir:/mnt" alpine touch /mnt/ok.txt
```

> 💡 Подсказка: в Linux UID/GID — это просто числа. Docker не знает о пользователях хоста. Если контейнер пишет как UID 999, а на хосте нет пользователя с UID 999, файл будет принадлежать «анонимному» UID 999.

### Задание 6. Анонимные тома
1. Объясни, когда Dockerfile создаёт `VOLUME` и зачем анонимный volume для данных БД.

```dockerfile
# Dockerfile PostgreSQL (пример):
VOLUME /var/lib/postgresql/data
```

При запуске контейнера Docker автоматически создаёт анонимный volume для этой точки монтирования. Анонимные тома имеют случайное имя (хеш).

```sh
docker run -d --name pg postgres:16
docker volume ls
# DRIVER    VOLUME NAME
# local     a1b2c3d4e5f6a7b8c9d0e1f2a3b4c5d6e7f8a9b0c1d2e3f4a5b6c7d8e9f0a1b2
```

**Зачем**: данные БД не должны теряться при остановке контейнера. VOLUME в Dockerfile — защитный механизм: даже если пользователь не указал `-v`, данные будут сохранены (хотя найти volume потом сложно — лучше явно указывать имя).

### Задание 7. Удаление данных
1. `docker volume rm lab-data` — когда получишь ошибку "in use"?

```sh
# Если volume используется запущенным или остановленным контейнером:
docker volume rm lab-data
# Error response from daemon: remove lab-data: volume is in use - [a1b2c3d4...]

# Сначала удали контейнер:
docker rm container-name
docker volume rm lab-data

# Или принудительно:
docker rm -f container-name && docker volume rm lab-data

# Удалить все неиспользуемые volumes:
docker volume prune
```

> 💡 Подсказка: `docker compose down` удаляет контейнеры и сети, но **не** volumes. Для удаления volumes добавь флаг: `docker compose down -v`. Это защищает от случайной потери данных БД.

### Задание 8. tmpfs — временная файловая система в памяти

```sh
docker run --rm --tmpfs /tmp:rw,size=64m alpine df -h /tmp
# Filesystem                Size      Used Available Use% Mounted on
# tmpfs                    64.0M         0     64.0M   0% /tmp
```

**Когда использовать tmpfs**:
- Временные файлы, которые не должны попасть на диск (чувствительные данные)
- Высокоскоростной I/O (tmpfs в памяти быстрее SSD)
- Unit-тесты, которые создают много временных файлов
- Сессионные данные в stateless сервисах

```sh
# В docker compose:
services:
  app:
    tmpfs:
      - /tmp:size=128m
      - /run:size=10m
```

> 💡 Подсказка: данные в tmpfs **не переживают** перезапуск контейнера — они хранятся только в RAM. Это не баг, а фича: используй для секретов в памяти или scratch-пространства.

### Задание 9. Named volume vs Bind-mount — сравнение

| Характеристика           | Named Volume                    | Bind Mount                          |
|--------------------------|---------------------------------|-------------------------------------|
| Управление               | Docker (абстракция)             | Пользователь (путь на хосте)        |
| Портируемость            | Высокая (путь не важен)         | Низкая (зависит от структуры хоста) |
| Производительность       | Оптимизирован Docker            | Зависит от ФС хоста                 |
| Права доступа            | Docker управляет init           | Берёт UID/GID с хоста               |
| Windows/NTFS             | Работает корректно              | Проблемы с правами POSIX            |
| Использование            | БД, постоянные данные           | Разработка, hot reload              |
| Backup                   | `docker run ... tar cvf ...`    | Стандартные инструменты ОС          |
| Сеть (NFS, CIFS)         | Через volume driver             | Монтирование на хосте               |

**Почему для PostgreSQL рекомендуют named volume, а не bind-mount на NTFS (Windows)**: PostgreSQL использует специфичные POSIX-права на файлы и символические ссылки. NTFS не поддерживает эти метаданные в полном объёме, что приводит к ошибкам прав доступа и повреждению данных.

### Задание 10. Практика с Redis
1. Подними Redis с персистентным volume из `docker-compose.yml` репозитория, запиши ключ, `docker compose down`, снова `up` — данные на месте?

```sh
cd exercises-docker
docker compose up -d

# Запись данных:
docker exec docker-lab-redis redis-cli SET mykey "hello persistent world"
docker exec docker-lab-redis redis-cli GET mykey
# "hello persistent world"

# Остановка (volumes сохраняются):
docker compose down

# Повторный запуск:
docker compose up -d

# Данные на месте?
docker exec docker-lab-redis redis-cli GET mykey
# "hello persistent world"  ← ДА, если volume настроен
```

---

## Полезные ссылки

- [Docker volumes overview](https://docs.docker.com/storage/volumes/)
- [Use bind mounts](https://docs.docker.com/storage/bind-mounts/)
- [Use tmpfs mounts](https://docs.docker.com/storage/tmpfs/)
- [Storage drivers](https://docs.docker.com/storage/storagedriver/select-storage-driver/)
- [Manage data in Docker](https://docs.docker.com/storage/)

---

## Чекпоинты готовности

- [ ] Различаю named volume и bind-mount
- [ ] Умею `:ro` и понимаю права UID/GID
- [ ] Знаю `docker volume inspect` и удаление
- [ ] Понимаю роль tmpfs
- [ ] Могу объяснить персистентность для БД
