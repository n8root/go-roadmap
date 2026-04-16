# 07. Тесты и ворота качества в CI

## Цель

Настроить **пороги качества**: unit-тесты, покрытие, статический анализ; понимать разницу между блокирующими и информативными проверками.

---

## Задания

### Задание 1. Пирамида тестов

Нарисуй (текстом или схемой) пирамиду: unit / integration / e2e. Какие тесты должны быть быстрыми и частыми в CI?

```
        /\
       /  \
      / e2e \       ← мало, медленные, запускать нечасто (ночные прогоны)
     /--------\
    /integration\   ← средний слой, требуют внешних сервисов
   /--------------\
  /   unit tests   \ ← много, быстрые, запускать при каждом коммите
 /------------------\
```

В CI на каждый PR должны бежать минимум unit-тесты. Интеграционные — желательно, но с учётом времени (< 5 мин — приемлемо). e2e лучше вынести в ночные или pre-release прогоны.

> 💡 Подсказка: Если интеграционные тесты занимают больше 10 минут, рассмотри параллельный запуск с unit-тестами или вынос в отдельный workflow с триггером `schedule`.

### Задание 2. Coverage

1. Запусти `go test -cover ./...` (или аналог). Что показывает процент?
2. Почему «100% coverage» не гарантирует отсутствие багов?
3. (Опционально) Включи `-coverprofile` и открой отчёт в IDE или `go tool cover -html`.

Команды:

```bash
# Базовое покрытие по пакетам
go test -cover ./...

# Детальный профиль
go test -coverprofile=coverage.out ./...
go tool cover -func=coverage.out          # процент по функциям
go tool cover -html=coverage.out -o coverage.html  # HTML-отчёт
```

Пример вывода `go test -cover`:
```
ok  github.com/myorg/myapp/internal/auth    coverage: 78.3% of statements
ok  github.com/myorg/myapp/internal/store   coverage: 91.2% of statements
FAIL github.com/myorg/myapp/internal/api   [build failed]
```

100% покрытие не гарантирует отсутствие багов: тест может вызвать функцию, но не проверять граничные кейсы, значения возвращаемых ошибок или конкурентное поведение.

### Задание 3. Порог покрытия

Настрой в CI провал сборки, если покрытие ниже **X%** (любой инструмент: codecov, встроенный скрипт, `go-test-coverage`). Обоснуй выбор X для учебного проекта.

**Скрипт проверки порога покрытия (bash):**

```bash
#!/usr/bin/env bash
set -euo pipefail

THRESHOLD=70  # минимально допустимое покрытие, %

go test -coverprofile=coverage.out ./...
COVERAGE=$(go tool cover -func=coverage.out \
  | grep '^total:' \
  | awk '{print $3}' \
  | tr -d '%')

echo "Coverage: ${COVERAGE}%"

if (( $(echo "$COVERAGE < $THRESHOLD" | bc -l) )); then
  echo "Coverage ${COVERAGE}% is below threshold ${THRESHOLD}%"
  exit 1
fi
echo "Coverage OK: ${COVERAGE}% >= ${THRESHOLD}%"
```

**В GitHub Actions:**

```yaml
- name: Test with coverage
  run: |
    go test -coverprofile=coverage.out ./...
    bash scripts/check-coverage.sh

- name: Upload coverage to Codecov
  uses: codecov/codecov-action@v4
  with:
    files: coverage.out
    fail_ci_if_error: false   # только информативно, не блокирует
```

Для учебного проекта 60–70% — разумный старт. Для production-библиотек — 80%+. Важно не само число, а отсутствие непокрытых **критических** путей (обработчики ошибок, авторизация).

> 💡 Подсказка: Codecov и аналоги умеют показывать diff-coverage (покрытие только новых строк в PR). Это эффективнее абсолютного порога: нельзя добавить непокрытый код, но и не нужно покрывать весь legacy.

### Задание 4. Интеграционные тесты

Опиши, как запускать интеграционные тесты с **Docker Compose** или testcontainers в CI.

В Go интеграционные тесты принято отделять build-тегом:

```go
//go:build integration

package store_test

import (
    "testing"
    // ...
)

func TestPostgresStore_Create(t *testing.T) {
    // тест с реальной БД
}
```

Запуск: `go test -tags=integration ./...`

**GitHub Actions job с PostgreSQL service:**

```yaml
jobs:
  integration-test:
    runs-on: ubuntu-latest
    services:
      postgres:
        image: postgres:16-alpine
        env:
          POSTGRES_USER: testuser
          POSTGRES_PASSWORD: testpass
          POSTGRES_DB: testdb
        ports:
          - 5432:5432
        options: >-
          --health-cmd pg_isready
          --health-interval 10s
          --health-timeout 5s
          --health-retries 5

    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-go@v5
        with:
          go-version: "1.22"
      - name: Run integration tests
        env:
          DATABASE_URL: postgres://testuser:testpass@localhost:5432/testdb?sslmode=disable
        run: go test -tags=integration -count=1 ./...
```

> 💡 Подсказка: `options: --health-cmd pg_isready` гарантирует, что тесты стартуют только после готовности базы. Без health check тест может упасть с connection refused при медленном старте postgres.

### Задание 5. Статический анализ

Подключи `golangci-lint` (или линтер для своего языка). Отличие **error** vs **warning** в конфиге линтера.

**Минимальный `.golangci.yml`:**

```yaml
run:
  timeout: 5m
  go: "1.22"

linters:
  enable:
    - errcheck       # проверка необработанных ошибок
    - govet          # встроенный go vet
    - staticcheck    # расширенный статический анализ
    - gosimple
    - ineffassign
    - unused

linters-settings:
  errcheck:
    check-type-assertions: true

issues:
  exclude-rules:
    - path: "_test\\.go"
      linters:
        - errcheck    # в тестах допустимо игнорировать ошибки
```

`errcheck` (ошибка) — блокирует PR: необработанная ошибка — потенциальный баг. `godot` (предупреждение) — комментарии без точки, информативно, не блокирует.

### Задание 6. Качество vs скорость

Команда жалуется на 40-минутный пайплайн. Перечисли **три** меры без отказа от проверок (кэш, шардинг тестов, ночные тяжёлые job'ы).

1. **Кэш зависимостей и артефактов** — `actions/cache` для `go build` кэша экономит 2–5 мин; BuildKit layer cache для Docker — ещё 5–10 мин.
2. **Параллельный запуск** — разнести `lint`, `unit test`, `integration test` по разным job'ам; они бегут одновременно. Сквозное время становится `max(lint, test)` вместо `lint + test`.
3. **Ночные прогоны для тяжёлых тестов** — e2e, stress tests, security scans выносятся в `schedule: cron`, не бегут на каждый PR.

---

## Полезные ссылки

- [go test — флаги покрытия](https://pkg.go.dev/cmd/go#hdr-Testing_flags)
- [golangci-lint — конфигурация](https://golangci-lint.run/usage/configuration/)
- [GitHub Actions — Service containers (PostgreSQL)](https://docs.github.com/en/actions/writing-workflows/choosing-what-your-workflow-does/running-jobs-in-a-container)
- [codecov/codecov-action](https://github.com/codecov/codecov-action)
- [testcontainers-go — интеграционные тесты на Go](https://golang.testcontainers.org/)

---

## Чекпоинты готовности

- [ ] Настроил хотя бы один отчёт coverage или линтер в CI
- [ ] Объясняю, почему e2e не должны доминировать в каждом PR
- [ ] Знаю паттерн отделения интеграционных тестов
