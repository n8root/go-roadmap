# 07. Multi-stage build, healthcheck, non-root

## Цель
Уменьшать размер образа, добавлять healthcheck, запускать от непривилегированного пользователя.

---

## Задания

### Задание 1. Multi-stage Go Dockerfile

Полный production-ready Dockerfile для Go-приложения с distroless runtime:

```dockerfile
# ─── Stage 1: Builder ─────────────────────────────────────────────────────────
FROM golang:1.22-alpine AS builder

# Устанавливаем только необходимые зависимости для сборки
RUN apk add --no-cache git ca-certificates tzdata

WORKDIR /app

# Оптимизация кэша: зависимости отдельно от исходников
COPY go.mod go.sum ./
RUN go mod download

COPY . .

# Статическая сборка: CGO_ENABLED=0 убирает зависимость от libc
# -ldflags="-s -w" убирает отладочные символы и DWARF (уменьшает бинарник)
# -trimpath убирает пути к исходникам из бинарника
RUN CGO_ENABLED=0 GOOS=linux GOARCH=amd64 \
    go build \
    -ldflags="-s -w -extldflags '-static'" \
    -trimpath \
    -o /bin/app \
    ./cmd/server

# ─── Stage 2: Runtime (distroless) ───────────────────────────────────────────
FROM gcr.io/distroless/static-debian12:nonroot

# Копируем только нужное из builder:
COPY --from=builder /etc/ssl/certs/ca-certificates.crt /etc/ssl/certs/
COPY --from=builder /usr/share/zoneinfo /usr/share/zoneinfo
COPY --from=builder /bin/app /app

# distroless:nonroot запускает от uid=65532 по умолчанию
USER nonroot:nonroot

EXPOSE 8080

HEALTHCHECK --interval=10s --timeout=5s --start-period=15s --retries=3 \
    CMD ["/app", "--healthcheck"]

ENTRYPOINT ["/app"]
```

```sh
docker build -t myapp:latest .
docker images | grep myapp
# REPOSITORY   TAG       IMAGE ID       SIZE
# myapp        latest    a1b2c3d4e5f6   8.2MB   ← только бинарник + ca-certs
```

### Задание 2. Сравнение размеров образов

| Базовый образ              | Пример размера | Shell | Package manager | Vulnerabilities |
|----------------------------|----------------|-------|-----------------|-----------------|
| `golang:1.22` (полный)     | ~840 МБ        | bash  | apt             | много           |
| `golang:1.22-alpine`       | ~250 МБ        | sh    | apk             | меньше          |
| `alpine:3.19` (runtime)    | ~7.4 МБ        | sh    | apk             | минимально      |
| `gcr.io/distroless/static` | ~2.3 МБ        | нет   | нет             | очень мало      |
| `scratch`                  | 0 МБ           | нет   | нет             | только бинарник |

Итоговый образ приложения:
```
golang:1.22-alpine (builder, НЕ входит в финальный образ)
  └── distroless:nonroot (~2.3 МБ) + /bin/app (~8-15 МБ) = ~10-18 МБ финального образа
```

> 💡 Подсказка: multi-stage build гарантирует, что весь Go toolchain, промежуточные файлы и исходный код **не попадут** в финальный образ. Только скомпилированный бинарник переносится через `COPY --from=builder`.

### Задание 3. Статическая линковка

```sh
# CGO_ENABLED=0 — отключить CGO (C bindings), получить полностью статический бинарник
# GOOS=linux    — целевая ОС (важно при кросс-компиляции с macOS)
# -s            — убрать symbol table
# -w            — убрать DWARF debug info
# -trimpath     — убрать абсолютные пути к исходникам (безопасность + воспроизводимость)

CGO_ENABLED=0 GOOS=linux go build -ldflags="-s -w" -trimpath -o app .

# Проверка размера:
ls -lh app
# -rwxr-xr-x 1 user user 6.8M app

# С флагами -s -w vs без:
go build -o app-full .    # 9.2M
go build -ldflags="-s -w" -o app-stripped .  # 6.8M  ← на 26% меньше

# Проверка статической линковки:
ldd app
# not a dynamic executable  ← отлично, нет зависимостей от .so
```

### Задание 4. HEALTHCHECK в Dockerfile

```dockerfile
# Вариант 1: через wget (доступен в alpine)
HEALTHCHECK --interval=10s --timeout=5s --start-period=20s --retries=3 \
    CMD wget -qO- http://localhost:8080/healthz || exit 1

# Вариант 2: через curl
HEALTHCHECK --interval=30s --timeout=10s --retries=3 \
    CMD curl -f http://localhost:8080/health || exit 1

# Вариант 3: через сам бинарник (для distroless — нет shell и curl!)
HEALTHCHECK --interval=10s --timeout=5s --start-period=15s --retries=3 \
    CMD ["/app", "--healthcheck"]

# Вариант 4: отключить healthcheck (если задан в базовом образе):
HEALTHCHECK NONE
```

**Параметры**:
- `--interval=10s` — как часто проверять
- `--timeout=5s` — максимальное время ожидания ответа
- `--start-period=20s` — grace period после старта (не считать failure)
- `--retries=3` — сколько consecutive failures → unhealthy

> 💡 Подсказка: в distroless нет shell, wget, curl — только твой бинарник. Реализуй health endpoint в приложении (`/healthz` или `/health`) и вызывай его через сам бинарник с флагом `--healthcheck` или используй отдельный маленький healthcheck-бинарник.

### Задание 5. healthcheck в compose

```yaml
services:
  app:
    image: myapp:latest
    healthcheck:
      # Переопределяет HEALTHCHECK из Dockerfile:
      test: ["CMD", "wget", "-qO-", "http://localhost:8080/healthz"]
      interval: 10s
      timeout: 5s
      retries: 3
      start_period: 20s

  db:
    image: postgres:16-alpine
    healthcheck:
      test: ["CMD-SHELL", "pg_isready -U ${POSTGRES_USER:-postgres}"]
      interval: 5s
      timeout: 3s
      retries: 5
      start_period: 10s
```

### Задание 6. USER и non-root в финальном образе

```dockerfile
# Alpine: создаём системного пользователя без домашней директории и shell
RUN addgroup -S -g 10001 appgroup && \
    adduser -S -u 10001 -G appgroup -H -s /sbin/nologin appuser

USER appuser:appgroup

# Для distroless — uid:gid числом (нет useradd):
USER 65532:65532

# Проверка:
docker run --rm myapp id
# uid=65532(nonroot) gid=65532(nonroot) groups=65532(nonroot)
```

**Порт < 1024 и non-root**: по умолчанию непривилегированный процесс не может слушать порты 1–1023. Решения:
1. Используй порт ≥ 1024 (рекомендуется: 8080, 3000, etc.)
2. В Kubernetes задай `CAP_NET_BIND_SERVICE` в securityContext (нежелательно)
3. Используй iptables redirect (сложно)

### Задание 7. BuildKit secrets для приватных модулей

BuildKit secrets позволяют передать чувствительные данные в процесс сборки, не сохраняя их в слоях образа:

```dockerfile
# syntax=docker/dockerfile:1
FROM golang:1.22-alpine AS builder

WORKDIR /app

COPY go.mod go.sum ./

# Примонтировать SSH-ключ только на время выполнения RUN:
RUN --mount=type=ssh \
    go mod download

# Или использовать токен через secret:
RUN --mount=type=secret,id=github_token \
    GONOSUMCHECK=* GOFLAGS=-mod=mod \
    GITHUB_TOKEN=$(cat /run/secrets/github_token) \
    git config --global url."https://${GITHUB_TOKEN}@github.com/".insteadOf "https://github.com/" && \
    go mod download

COPY . .
RUN CGO_ENABLED=0 go build -o /bin/app .
```

```sh
# Сборка с секретом (секрет НЕ сохраняется в слоях образа):
docker buildx build \
  --secret id=github_token,src=$HOME/.config/gh/token \
  -t myapp:latest .

# Или через SSH:
eval $(ssh-agent)
ssh-add ~/.ssh/id_rsa
docker buildx build --ssh default -t myapp:latest .
```

> 💡 Подсказка: без `--mount=type=secret` секрет пришлось бы передавать через `ARG` или `ENV`, и он был бы виден в `docker history` и в кэше BuildKit. `--mount=type=secret` монтирует файл только на время выполнения команды.

### Задание 8. Проверка состояния healthcheck

```sh
# Статус контейнера с healthcheck:
docker ps
# NAME      STATUS                    PORTS
# myapp     Up 30 seconds (healthy)   0.0.0.0:8080->8080/tcp
# mydb      Up 10 seconds (starting)  5432/tcp   ← ещё в start_period

# Подробная информация о healthcheck:
docker inspect --format='{{json .State.Health}}' myapp | jq
# {
#   "Status": "healthy",
#   "FailingStreak": 0,
#   "Log": [
#     {
#       "Start": "2024-04-16T12:00:10Z",
#       "End": "2024-04-16T12:00:10.123Z",
#       "ExitCode": 0,
#       "Output": "ok\n"
#     }
#   ]
# }

# Если unhealthy:
# "Status": "unhealthy",
# "FailingStreak": 3,
# "ExitCode": 1
```

### Задание 9. depends_on с condition: service_healthy

```yaml
services:
  api:
    image: myapp/api
    depends_on:
      db:
        condition: service_healthy      # API стартует только после healthy DB
      redis:
        condition: service_healthy

  db:
    image: postgres:16-alpine
    healthcheck:
      test: ["CMD-SHELL", "pg_isready -U postgres"]
      interval: 5s
      timeout: 3s
      retries: 5
      start_period: 10s

  redis:
    image: redis:7-alpine
    healthcheck:
      test: ["CMD", "redis-cli", "ping"]
      interval: 5s
      timeout: 3s
      retries: 3
```

```sh
docker compose up -d
# [+] Running 3/3
#  ✔ Container project-db-1     Healthy     ← ждали ~15s
#  ✔ Container project-redis-1  Healthy     ← ждали ~5s
#  ✔ Container project-api-1    Started     ← стартовал после обоих
```

### Задание 10. Чеклист production-образа

Семь обязательных пунктов для production-ready образа:

```
✅ 1. Non-root user
      USER 65532:65532 или USER appuser:appgroup

✅ 2. Минимальный базовый образ
      distroless > alpine > slim > full

✅ 3. HEALTHCHECK
      Проверка реальной готовности приложения (не только tcp-connect)

✅ 4. Нет секретов в слоях
      Используй --mount=type=secret или runtime env, не ARG/ENV для паролей

✅ 5. Pinned версии FROM
      FROM golang:1.22.3-alpine3.19  (не latest!)
      FROM gcr.io/distroless/static-debian12@sha256:abc123...  (digest ещё надёжнее)

✅ 6. Статическая линковка и trimpath
      CGO_ENABLED=0 GOOS=linux go build -ldflags="-s -w" -trimpath

✅ 7. Сканирование уязвимостей
      docker scout cves myapp:latest
      # или: trivy image myapp:latest
      # или: grype myapp:latest
```

---

## Полезные ссылки

- [Multi-stage builds](https://docs.docker.com/build/building/multi-stage/)
- [Distroless containers — Google](https://github.com/GoogleContainerTools/distroless)
- [BuildKit secrets](https://docs.docker.com/build/building/secrets/)
- [HEALTHCHECK instruction](https://docs.docker.com/engine/reference/builder/#healthcheck)
- [Docker Scout — vulnerability scanning](https://docs.docker.com/scout/)

---

## Чекпоинты готовности

- [ ] Пишу multi-stage Dockerfile для Go
- [ ] Настраиваю HEALTHCHECK в образе и compose
- [ ] Запускаю контейнер от non-root
- [ ] Понимаю trade-off базовых образов
- [ ] Знаю про BuildKit secrets
