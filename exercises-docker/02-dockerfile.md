# 02. Dockerfile

## Цель
Писать воспроизводимые образы: инструкции FROM, WORKDIR, COPY, RUN, CMD/ENTRYPOINT, кэш слоёв.

---

## Задания

### Задание 1. Минимальный Dockerfile
1. Создай каталог `lab02` с файлом `main.go` (hello world).
2. Напиши Dockerfile и запусти приложение.

Пример `main.go`:
```go
package main

import (
    "fmt"
    "net/http"
)

func main() {
    http.HandleFunc("/", func(w http.ResponseWriter, r *http.Request) {
        fmt.Fprintln(w, "Hello from Docker!")
    })
    fmt.Println("Listening on :8080")
    http.ListenAndServe(":8080", nil)
}
```

Базовый Dockerfile:
```dockerfile
FROM golang:1.22-alpine

WORKDIR /app

COPY . .

RUN go build -o /bin/app .

EXPOSE 8080

CMD ["/bin/app"]
```

```sh
docker build -t lab02:v1 .
docker run --rm -p 8080:8080 lab02:v1
curl http://localhost:8080
# Hello from Docker!
```

> 💡 Подсказка: `EXPOSE 8080` — это документация, а не реальное открытие порта. Порт реально публикуется флагом `-p 8080:8080` при `docker run`.

### Задание 2. Кэш слоёв и оптимизация зависимостей
1. Раздели COPY: сначала `go.mod`/`go.sum`, `RUN go mod download`, потом остальной исходник.
2. Пересобери без изменений исходников — какие шаги берутся из кэша?

**Оптимизированный Dockerfile с кэшированием зависимостей:**
```dockerfile
FROM golang:1.22-alpine AS builder

WORKDIR /app

# Шаг 1: копируем только файлы зависимостей
# Этот слой кэшируется, пока go.mod/go.sum не изменились
COPY go.mod go.sum ./
RUN go mod download

# Шаг 2: копируем исходный код (инвалидирует кэш только при изменении кода)
COPY . .

RUN CGO_ENABLED=0 GOOS=linux go build -ldflags="-s -w" -o /bin/app .
```

Порядок важен: Docker пересчитывает кэш слоя, если изменился любой файл в `COPY`. Вынося `go.mod` + `go.sum` отдельно, мы гарантируем, что `go mod download` (самый долгий шаг) берётся из кэша при каждой сборке, когда зависимости не менялись.

```
# Первая сборка — всё скачивается:
Step 4/7 : RUN go mod download
 ---> Running in a1b2c3d4e5f6

# Вторая сборка после изменения main.go:
Step 4/7 : RUN go mod download
 ---> Using cache          ← из кэша!
Step 5/7 : COPY . .
 ---> 9f8e7d6c5b4a
Step 6/7 : RUN go build ...
 ---> Running in b2c3d4e5f6a7  ← пересобирается
```

> 💡 Подсказка: слои кэшируются до первого изменения. После изменённого слоя все последующие слои пересчитываются. Поэтому нестабильные инструкции (COPY исходников) ставят в конец.

### Задание 3. ARG vs ENV
1. `ARG VERSION=1` только на этапе build; `ENV PATH=...` — в рантайме.
2. Передай build-arg: `docker build --build-arg VERSION=2 -t lab02:v2 .`.

```dockerfile
ARG VERSION=1
ARG BUILD_DATE

# ENV доступен и во время сборки, и в работающем контейнере
ENV APP_VERSION=${VERSION}
ENV GOPROXY=https://proxy.golang.org,direct
```

```sh
docker build --build-arg VERSION=2 --build-arg BUILD_DATE=$(date -I) -t lab02:v2 .
docker run --rm lab02:v2 env | grep APP_VERSION
# APP_VERSION=2
```

> 💡 Подсказка: `ARG` значение не сохраняется в образе и недоступно в запущенном контейнере. `ENV` — сохраняется. Никогда не передавай секреты через `ARG` — они видны в `docker history`.

### Задание 4. USER
1. Добавь непривилегированного пользователя и `USER app`.
2. Проверь `docker run --rm lab02:v1 id`.

```dockerfile
# В Alpine:
RUN addgroup -S app && adduser -S -G app app
USER app

# В Debian/Ubuntu:
RUN groupadd -r app && useradd -r -g app app
USER app
```

```sh
docker run --rm lab02:v1 id
# uid=1001(app) gid=1001(app) groups=1001(app)
```

> 💡 Подсказка: запуск от root внутри контейнера опасен — при побеге из контейнера (container escape) атакующий получает root на хосте. В kubernetes `runAsNonRoot: true` в securityContext блокирует запуск образов от root.

### Задание 5. .dockerignore
1. Создай `.dockerignore` с `*.md`, `.git` — сравни размер контекста сборки.

Пример `.dockerignore` для Go-проекта:
```
# Контроль версий
.git
.gitignore

# Документация (не нужна в образе)
*.md
docs/

# Артефакты сборки
bin/
dist/
*.exe
*.test

# Среда разработки
.env
.env.local
.vscode/
.idea/

# Docker
Dockerfile
docker-compose*.yml
```

```sh
# Без .dockerignore:
docker build -t lab02:v1 .
# Sending build context to Docker daemon  145.8MB  ← .git папка!

# С .dockerignore:
docker build -t lab02:v1 .
# Sending build context to Docker daemon  12.3kB   ← только нужное
```

> 💡 Подсказка: папка `.git` может весить десятки мегабайт. Без `.dockerignore` она передаётся в Docker daemon при каждой сборке, замедляя её. `.dockerignore` работает по аналогии с `.gitignore`.

### Задание 6. CMD vs ENTRYPOINT
1. Эксперимент: ENTRYPOINT `["/bin/app"]` и CMD `["--port","8080"]` — как комбинируются при `docker run image --help`?

```dockerfile
ENTRYPOINT ["/bin/app"]
CMD ["--port", "8080"]
```

```sh
# Запуск по умолчанию: /bin/app --port 8080
docker run myapp

# Переопределение CMD — добавляем флаг:
docker run myapp --port 9090
# Выполняется: /bin/app --port 9090

# Вывод справки — CMD заменяется на --help:
docker run myapp --help
# Выполняется: /bin/app --help
```

ENTRYPOINT фиксирует исполняемый файл, CMD задаёт аргументы по умолчанию. Это удобно для CLI-инструментов, где пользователь может передавать разные флаги.

### Задание 7. Shell vs exec form и сигналы

`CMD ./script.sh` — **shell form**: процесс запускается как `/bin/sh -c "./script.sh"`. PID 1 — это `/bin/sh`, а не приложение.

`CMD ["/bin/script.sh"]` — **exec form**: процесс запускается напрямую. PID 1 — само приложение.

```
Shell form:                    Exec form:
PID 1: /bin/sh                 PID 1: /bin/app
  └─ PID 42: /bin/app

SIGTERM → /bin/sh             SIGTERM → /bin/app
  (sh не пробрасывает сигнал)    (app обрабатывает graceful shutdown)
  app получает SIGKILL через 10s
```

```sh
# Shell form — приложение не получает SIGTERM:
CMD ./app        # или CMD sh -c "./app"

# Exec form — приложение получает SIGTERM напрямую:
CMD ["/app"]
ENTRYPOINT ["/app"]
```

> 💡 Подсказка: для graceful shutdown (корректное завершение соединений, слив буферов) **всегда** используй exec form. В Go-приложении обрабатывай `os.Signal` через `signal.NotifyContext`.

### Задание 8. Плохие практики
1. Почему `apt-get update && apt-get install` в одном RUN лучше, чем два RUN подряд?
2. Почему не хранить секреты в ENV в образе?

```dockerfile
# ПЛОХО: два отдельных RUN создают два слоя
RUN apt-get update
RUN apt-get install -y curl

# ХОРОШО: один слой — кэш не устареет
RUN apt-get update && apt-get install -y \
    curl \
    git \
    && rm -rf /var/lib/apt/lists/*

# ПЛОХО: секрет виден в docker history и docker inspect
ENV DB_PASSWORD=supersecret

# ХОРОШО: секрет передаётся при запуске или через BuildKit secrets
# docker run -e DB_PASSWORD=$DB_PASSWORD myapp
```

> 💡 Подсказка: `rm -rf /var/lib/apt/lists/*` в конце того же RUN уменьшает размер слоя — кэш apt не нужен в образе. Если сделать `rm` в отдельном RUN, файлы всё равно останутся в предыдущем слое.

### Задание 9. Линтер Hadolint
1. Установи `hadolint` и проверь Dockerfile.

```sh
# Установка (Linux/macOS):
curl -L https://github.com/hadolint/hadolint/releases/latest/download/hadolint-Linux-x86_64 \
  -o /usr/local/bin/hadolint && chmod +x /usr/local/bin/hadolint

# Через Docker (без установки):
docker run --rm -i hadolint/hadolint < Dockerfile

# Пример вывода:
# Dockerfile:3 DL3006 warning: Always tag the version of the image you use
# Dockerfile:7 DL3008 warning: Pin versions in apt get install
# Dockerfile:7 SC2086 info: Double quote to prevent globbing and word splitting
```

Hadolint проверяет Dockerfile по правилам — от безопасности (не использовать latest) до эффективности (объединять RUN).

### Задание 10. Сводка
1. Задокументируй в README внутри `lab02` команды build/run.

```markdown
## lab02 — Docker build/run

### Сборка
```sh
docker build -t lab02:v1 .
```

### Запуск
```sh
docker run --rm -p 8080:8080 lab02:v1
```

### Проверка
```sh
curl http://localhost:8080
```
```

---

## Полезные ссылки

- [Dockerfile reference](https://docs.docker.com/engine/reference/builder/)
- [Best practices for writing Dockerfiles](https://docs.docker.com/develop/develop-images/dockerfile_best-practices/)
- [hadolint — Dockerfile linter](https://github.com/hadolint/hadolint)
- [Docker BuildKit documentation](https://docs.docker.com/build/buildkit/)
- [Понимание слоёв и кэша](https://docs.docker.com/build/cache/)

---

## Чекпоинты готовности

- [ ] Пишу Dockerfile с COPY/RUN/CMD и кэшем зависимостей
- [ ] Различаю ARG/ENV, USER, .dockerignore
- [ ] Понимаю exec vs shell form для PID 1
- [ ] Знаю базовые правила безопасности (не root, нет секретов в слоях)
