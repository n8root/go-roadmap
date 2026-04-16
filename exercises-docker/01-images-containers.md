# 01. Образы и контейнеры

## Цель
Различать image, container, layer; запускать контейнеры с разными опциями; понимать read-only слои и copy-on-write.

---

## Задания

### Задание 1. Первая команда
1. `docker run --rm hello-world` — прочитай вывод: откуда скачан образ?
2. `docker images` — список локальных образов.

```
REPOSITORY    TAG       IMAGE ID       CREATED        SIZE
hello-world   latest    d2c94e258dcb   12 months ago  13.3kB
alpine        latest    05455a08881e   2 months ago   7.38MB
```

> 💡 Подсказка: строка `Unable to find image 'hello-world:latest' locally` в выводе означает, что Docker скачал образ с Docker Hub. При повторном запуске этой строки не будет — образ уже в локальном кэше.

### Задание 2. Интерактивный контейнер
1. `docker run -it --rm alpine sh` — попади в shell; `uname -a`, `cat /etc/os-release`; выйди `exit`.
2. Почему `--rm` удобен для одноразовых задач?

```sh
# Внутри контейнера:
/ # uname -a
Linux 3e4f1a2b 6.8.0-50-generic #51-Ubuntu SMP ... x86_64 Linux
/ # cat /etc/os-release
NAME="Alpine Linux"
ID=alpine
VERSION_ID=3.19.1
```

> 💡 Подсказка: флаг `-it` — это сокращение от `--interactive --tty`. Без него контейнер не получит псевдотерминал и stdin будет закрыт. Без `--rm` после `exit` контейнер останется в состоянии `Exited` и засоряет `docker ps -a`.

### Задание 3. Имя и hostname
1. `docker run --rm --name demo -h myhost alpine hostname` — ожидаемый вывод?

```
myhost
```

> 💡 Подсказка: `--name` задаёт имя контейнера в Docker (видно в `docker ps`), а `-h` / `--hostname` задаёт hostname внутри контейнера (виден в `hostname` и `/etc/hostname`). Это разные вещи.

### Задание 4. Команда и entrypoint
1. `docker run --rm alpine echo hi` — что является CMD?
2. Переопредели entrypoint: `docker run --rm --entrypoint whoami alpine`.

```sh
# Вывод первой команды:
hi

# Вывод второй команды:
root
```

Docker запускает: `<ENTRYPOINT> <CMD>`. У alpine по умолчанию `ENTRYPOINT` не задан, поэтому `echo hi` становится полной командой. При переопределении через `--entrypoint` исходный CMD игнорируется.

### Задание 5. Список контейнеров
1. Запусти `docker run -d --name sleeper alpine sleep 300`.
2. `docker ps` vs `docker ps -a` — разница.
3. Останови и удали: `docker stop sleeper && docker rm sleeper` (или `docker rm -f sleeper`).

```sh
# docker ps — только запущенные:
CONTAINER ID   IMAGE    COMMAND       CREATED         STATUS         NAMES
a1b2c3d4e5f6   alpine   "sleep 300"   5 seconds ago   Up 4 seconds   sleeper

# docker ps -a — все, включая остановленные:
CONTAINER ID   IMAGE    COMMAND       CREATED          STATUS                      NAMES
a1b2c3d4e5f6   alpine   "sleep 300"   30 seconds ago   Exited (137) 5 seconds ago  sleeper
```

> 💡 Подсказка: код выхода 137 = 128 + 9 (SIGKILL). `docker stop` сначала отправляет SIGTERM, ждёт 10 секунд и затем SIGKILL.

### Задание 6. Логи
1. `docker run -d --name logger alpine sh -c 'while true; do echo tick; sleep 2; done'`.
2. `docker logs -f logger` — останови follow Ctrl+C; удали контейнер.

```sh
docker logs --tail 5 --timestamps logger
# 2024-04-16T12:00:01.123Z tick
# 2024-04-16T12:00:03.124Z tick
# 2024-04-16T12:00:05.125Z tick
```

> 💡 Подсказка: Docker собирает stdout/stderr контейнера через logging driver (по умолчанию `json-file`). Логи хранятся в `/var/lib/docker/containers/<id>/<id>-json.log`. В проде часто используют `--log-driver=journald` или внешние системы (Loki, Fluentd).

### Задание 7. Inspect
1. `docker inspect alpine` — найди Architecture, Os, RootFS Layers (если есть).

Пример аннотированного вывода `docker inspect alpine`:

```json
[
  {
    "Id": "sha256:05455a08881ea9cf0e752bc48e61bbd71a34c029bb13df01e40e3e70e0d007bd",
    "RepoTags": ["alpine:latest"],
    "Architecture": "amd64",      // архитектура CPU: amd64, arm64
    "Os": "linux",                 // ОС образа
    "Size": 7737399,               // размер в байтах (~7.4 MB)
    "RootFS": {
      "Type": "layers",
      "Layers": [
        // каждый слой — sha256 diff-а слоя
        "sha256:d4fc045c9e3a848011de66f34d81261a2688f4a22993c82cc2e55e35427a02a0"
      ]
    },
    "Config": {
      "Cmd": ["/bin/sh"],          // команда по умолчанию
      "Env": ["PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"]
    }
  }
]
```

Каждый хеш в `Layers` — это слой файловой системы. Alpine состоит из одного слоя; Ubuntu — из 3–5 слоёв.

### Задание 8. Copy-on-Write и commit (антипаттерн, но полезно понимать)
1. Запусти контейнер alpine, создай файл в `/tmp/x`, сделай `docker commit` в образ `my-alpine:dirty`.
2. Почему в production предпочитают Dockerfile вместо commit?

```sh
docker run -it --name cow-demo alpine sh
# внутри:
echo "hello" > /tmp/x
exit

docker commit cow-demo my-alpine:dirty
docker images my-alpine
# REPOSITORY   TAG     IMAGE ID       SIZE
# my-alpine    dirty   a1b2c3d4e5f6   7.52MB
```

**Принцип Copy-on-Write (CoW)**: все слои образа — read-only. При записи в контейнере Docker копирует изменённый файл из образа в тонкий read-write слой контейнера (верхний слой). Исходный слой не меняется. Благодаря этому тысячи контейнеров могут разделять один и тот же образ без дублирования данных.

```
┌──────────────────────────────┐
│  Container RW layer          │  ← только изменения (CoW)
├──────────────────────────────┤
│  Image Layer 3 (ro): /app    │
├──────────────────────────────┤
│  Image Layer 2 (ro): /usr    │
├──────────────────────────────┤
│  Image Layer 1 (ro): base    │
└──────────────────────────────┘
```

> 💡 Подсказка: `docker commit` фиксирует RW-слой контейнера как новый слой образа, но результат нельзя воспроизвести — неизвестно, какие команды выполнялись. Dockerfile обеспечивает воспроизводимость и аудит каждого шага.

### Задание 9. Очистка
1. `docker system df` — занятое место.
2. `docker image prune` / `docker container prune` — что удаляет (осторожно)?

```sh
docker system df
# TYPE            TOTAL     ACTIVE    SIZE      RECLAIMABLE
# Images          12        3         1.23GB    890MB (72%)
# Containers      5         2         45.2kB    22.1kB
# Local Volumes   3         1         512MB     256MB
# Build Cache     18        0         234MB     234MB

# Удалить всё неиспользуемое (образы, контейнеры, сети, кэш):
docker system prune -af --volumes
```

> 💡 Подсказка: `docker image prune` удаляет только «dangling» образы (без тега). `docker image prune -a` удаляет все образы, не используемые ни одним контейнером — будь осторожен на рабочей машине.

### Задание 10. Сравнение с VM

| Характеристика         | Контейнер (Docker)      | Виртуальная машина       |
|------------------------|-------------------------|--------------------------|
| Время старта           | ~50–200 мс              | ~20–60 секунд            |
| Накладные расходы RAM  | 1–10 МБ (процесс)       | 256 МБ+ (гостевая ОС)   |
| Изоляция               | Пространства имён ядра  | Гипервизор (полная)      |
| Ядро ОС                | Shared (хостовое)       | Собственное              |
| Плотность на хосте     | Сотни контейнеров       | Десятки VM               |
| Безопасность           | Средняя (namespace)     | Высокая (ring -1)        |
| Размер образа          | Мегабайты               | Гигабайты                |
| Снапшоты               | CoW-слои (мгновенно)    | Полные снапшоты (долго)  |

Контейнеры не заменяют VM там, где требуется жёсткая изоляция (мультиарендность, разные ядра ОС). Kubernetes использует контейнеры внутри VM для сочетания обеих сильных сторон.

---

## Полезные ссылки

- [Docker overview — официальная документация](https://docs.docker.com/get-started/overview/)
- [Understand image layers](https://docs.docker.com/storage/storagedriver/)
- [docker inspect reference](https://docs.docker.com/engine/reference/commandline/inspect/)
- [Containers vs VMs — Red Hat](https://www.redhat.com/en/topics/containers/containers-vs-vms)
- [Copy-on-write strategy](https://docs.docker.com/storage/storagedriver/#the-copy-on-write-cow-strategy)

---

## Чекпоинты готовности

- [ ] Объясняю разницу image и container
- [ ] Умею `run`, `-it`, `--rm`, `-d`, `--name`
- [ ] Читаю `logs` и `inspect`
- [ ] Понимаю, зачем Dockerfile вместо `docker commit`
- [ ] Знаю базовые команды очистки
