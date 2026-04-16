# 06. Docker в CI: сборка, теги, registry

## Цель

Собрать образ в пайплайне, проставить теги (**git SHA**, semver), отправить в **container registry**; понимать multi-stage build и когда образ — основной артефакт.

---

## Задания

### Задание 1. Dockerfile для сервиса

Убедись, что есть минимальный multi-stage Dockerfile: сборка → тонкий runtime-образ. Повтори идеи из `../exercises-docker/`.

**Минимальный multi-stage Dockerfile для Go:**

```dockerfile
# Stage 1: сборка
FROM golang:1.22-alpine AS builder
WORKDIR /app
COPY go.mod go.sum ./
RUN go mod download
COPY . .
ARG GIT_SHA=unknown
RUN CGO_ENABLED=0 GOOS=linux go build \
    -ldflags="-X main.version=${GIT_SHA}" \
    -o /app/server ./cmd/server

# Stage 2: минимальный runtime-образ
FROM gcr.io/distroless/static-debian12
COPY --from=builder /app/server /server
ENTRYPOINT ["/server"]
```

Итоговый образ на `distroless` весит ~10 МБ вместо ~300 МБ у `golang:alpine` — нет shell, нет пакетного менеджера, меньше attack surface.

### Задание 2. Теги

1. Почему тег `:latest` плохо для продакшена?
2. Какие теги использовать: `:sha-abc1234`, `:v1.2.3`, оба?

`:latest` — мутабельный тег: сегодня образ один, завтра другой. Это делает деплои непредсказуемыми и затрудняет откат: невозможно точно сказать, что именно запущено в проде.

Рекомендуемая стратегия тегов:

| Тег | Когда ставить | Назначение |
|---|---|---|
| `:sha-abc1234` | Каждый коммит | Точная воспроизводимость |
| `:v1.2.3` | При пуше semver-тега | Стабильный релизный тег |
| `:main` | При пуше в `main` | «Последний в main» для staging |
| `:latest` | Только для dev-образов | Никогда в прод |

> 💡 Подсказка: Для прода используй неизменяемый тег (SHA или semver). Для staging можно использовать `:main` как «всегда актуальный» но с пониманием, что образ меняется.

### Задание 3. Логин в registry

В CI нужно выполнить `docker push`. Как **не** класть пароль в репозиторий? (OIDC, `docker login` с секретом, credential helper.)

Три безопасных подхода:

1. **GitHub Actions OIDC + GHCR** — не нужен пароль вообще, токен выдаётся автоматически через `GITHUB_TOKEN`:
   ```yaml
   - uses: docker/login-action@v3
     with:
       registry: ghcr.io
       username: ${{ github.actor }}
       password: ${{ secrets.GITHUB_TOKEN }}
   ```

2. **Секрет CI + `docker login`** — пароль хранится в секретах CI, передаётся через stdin:
   ```bash
   echo "$DOCKER_PASS" | docker login -u "$DOCKER_USER" --password-stdin
   ```

3. **OIDC для AWS ECR / GCP Artifact Registry** — временные credentials через OIDC federation, пароль не хранится нигде.

### Задание 4. Практика

**Полный workflow: build + tag + push в GitHub Container Registry:**

```yaml
name: Docker

on:
  push:
    branches: [main]
    tags: ["v*.*.*"]

env:
  REGISTRY: ghcr.io
  IMAGE_NAME: ${{ github.repository }}

jobs:
  build-and-push:
    runs-on: ubuntu-latest
    permissions:
      contents: read
      packages: write

    steps:
      - name: Checkout
        uses: actions/checkout@v4

      - name: Log in to GHCR
        uses: docker/login-action@v3
        with:
          registry: ${{ env.REGISTRY }}
          username: ${{ github.actor }}
          password: ${{ secrets.GITHUB_TOKEN }}

      - name: Extract metadata (tags, labels)
        id: meta
        uses: docker/metadata-action@v5
        with:
          images: ${{ env.REGISTRY }}/${{ env.IMAGE_NAME }}
          tags: |
            type=sha,prefix=sha-,format=short
            type=semver,pattern={{version}}
            type=ref,event=branch

      - name: Build and push
        uses: docker/build-push-action@v5
        with:
          context: .
          push: true
          tags: ${{ steps.meta.outputs.tags }}
          labels: ${{ steps.meta.outputs.labels }}
          build-args: GIT_SHA=${{ github.sha }}
          cache-from: type=gha
          cache-to: type=gha,mode=max
```

Пример тегов, которые создаст `docker/metadata-action` при пуше коммита `abc1234` в `main`:
```
ghcr.io/myorg/myapp:sha-abc1234
ghcr.io/myorg/myapp:main
```

При пуше тега `v1.2.3`:
```
ghcr.io/myorg/myapp:v1.2.3
ghcr.io/myorg/myapp:1.2.3
ghcr.io/myorg/myapp:sha-abc1234
```

> 💡 Подсказка: `github.sha` — полный 40-символьный SHA коммита. Для тега удобнее использовать первые 7 символов: `${{ github.sha }}` → `${{ github.sha[0:7] }}` или через `docker/metadata-action` с `format=short`.

### Задание 5. Scan образа

Запусти сканирование уязвимостей образа (`trivy`, `grype` или встроенное в registry). Куда в пайплайне логично вставить этот шаг?

**Шаг сканирования `trivy` после сборки образа:**

```yaml
- name: Run Trivy vulnerability scanner
  uses: aquasecurity/trivy-action@master
  with:
    image-ref: ${{ env.REGISTRY }}/${{ env.IMAGE_NAME }}:sha-${{ github.sha }}
    format: table
    exit-code: 1             # упасть при CRITICAL/HIGH уязвимостях
    ignore-unfixed: true
    vuln-type: os,library
    severity: CRITICAL,HIGH
```

Логичное место: **после** `docker push` (чтобы сканировать собранный образ из registry) и **до** `deploy`. Если scan падает — деплой не происходит.

> 💡 Подсказка: `ignore-unfixed: true` исключает уязвимости, для которых ещё нет патча — они не могут быть исправлены и только создают шум в отчёте.

### Задание 6. Кэш слоёв

Что такое BuildKit cache и `cache-from` в CI? Зачем кэшировать слои зависимостей?

BuildKit — современный бэкенд для `docker build`, поддерживающий параллельную сборку слоёв и внешний кэш. В GitHub Actions с `type=gha` кэш слоёв хранится в Actions Cache.

Смысл: слой `go mod download` обычно занимает 30-90 секунд. Если кэшировать слои правильным порядком (`COPY go.mod go.sum ./` → `RUN go mod download` → `COPY . .`), то при изменении только исходного кода (без изменения зависимостей) этот слой берётся из кэша и сборка ускоряется в разы.

---

## Полезные ссылки

- [docker/build-push-action](https://github.com/docker/build-push-action)
- [docker/metadata-action — автоматические теги](https://github.com/docker/metadata-action)
- [GitHub Container Registry (GHCR)](https://docs.github.com/en/packages/working-with-a-github-packages-registry/working-with-the-container-registry)
- [Trivy — сканер уязвимостей](https://github.com/aquasecurity/trivy-action)
- [Docker BuildKit cache — документация](https://docs.docker.com/build/cache/)

---

## Чекпоинты готовности

- [ ] Собираю и пушу образ с осмысленным тегом
- [ ] Знаю, как передаётся аутентификация в registry без секретов в git
- [ ] Понимаю место security-scan в конвейере
