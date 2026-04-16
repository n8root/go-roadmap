# 03. GitHub Actions: основы

## Цель

Прочитать и написать простой **workflow**: файл в `.github/workflows/`, job, шаги, использование секретов и кэша на базовом уровне.

---

## Задания

### Задание 1. Анатомия файла

Изучи документацию GitHub Actions (разделы *Workflow syntax* и *Contexts*).

1. Что задают ключевые поля: `on`, `jobs`, `runs-on`, `steps`?
2. Чем `run` отличается от `uses`?

Ключевые поля:
- `on` — события-триггеры (push, pull_request, schedule и др.)
- `jobs` — именованные задачи; каждая запускается на отдельном раннере и по умолчанию параллельно
- `runs-on` — тип раннера (`ubuntu-latest`, `windows-latest`, `self-hosted`)
- `steps` — последовательность шагов внутри job'а

`run` выполняет shell-команду (bash/powershell), `uses` ссылается на готовое действие из репозитория (`actions/checkout@v4`) или локального пути.

### Задание 2. Первый workflow

В своём репозитории создай `.github/workflows/ci.yml`, который на `push` и `pull_request`:

1. Проверяет версию Go (`go version`).
2. Запускает `go test ./...` (или `go vet` + тесты).

**Полный минимальный CI workflow для Go-проекта:**

```yaml
name: CI

on:
  push:
    branches: [main]
  pull_request:
    branches: [main]

jobs:
  test:
    name: Test
    runs-on: ubuntu-latest

    steps:
      - name: Checkout code
        uses: actions/checkout@v4

      - name: Set up Go
        uses: actions/setup-go@v5
        with:
          go-version: "1.22"

      - name: Print Go version
        run: go version

      - name: Vet
        run: go vet ./...

      - name: Test
        run: go test -race -count=1 ./...
```

Закоммить и убедись, что workflow **зелёный** в вкладке Actions.

> 💡 Подсказка: Флаг `-race` включает детектор гонок — это бесплатная проверка, которую стоит делать всегда в CI даже ценой незначительного замедления.

### Задание 3. Матрица

Расширь workflow: **matrix** по двум версиям Go (например, последняя и предыдущая minor). Объясни, зачем это нужно библиотекам.

**Пример matrix strategy:**

```yaml
jobs:
  test:
    name: Test (Go ${{ matrix.go-version }})
    runs-on: ubuntu-latest
    strategy:
      fail-fast: false          # не останавливать остальные версии при падении одной
      matrix:
        go-version: ["1.21", "1.22"]

    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-go@v5
        with:
          go-version: ${{ matrix.go-version }}
      - run: go test ./...
```

Матрица создаёт отдельный job для каждой комбинации параметров. Для библиотек это критично: пользователи могут использовать любую поддерживаемую версию Go, и поломка на `1.21` при зелёном `1.22` — реальный сценарий при использовании новых API.

> 💡 Подсказка: `fail-fast: false` позволяет увидеть результаты **всех** версий из матрицы, даже если одна упала. По умолчанию (`true`) остальные job'ы отменяются при первом падении.

### Задание 4. Кэш модулей

Подключи `actions/cache` (или встроенный кэш для `setup-go`) для ускорения `go mod download`. Зафиксируй, уменьшилось ли время (хотя бы качественно).

**Конфигурация кэша Go-модулей через `actions/cache`:**

```yaml
- name: Cache Go modules
  uses: actions/cache@v4
  with:
    path: |
      ~/.cache/go-build
      ~/go/pkg/mod
    key: ${{ runner.os }}-go-${{ matrix.go-version }}-${{ hashFiles('**/go.sum') }}
    restore-keys: |
      ${{ runner.os }}-go-${{ matrix.go-version }}-
      ${{ runner.os }}-go-
```

Начиная с `actions/setup-go@v4` кэш включён по умолчанию при указании `cache: true`. Ключ кэша строится по хэшу `go.sum` — при изменении зависимостей кэш инвалидируется автоматически.

> 💡 Подсказка: `hashFiles('**/go.sum')` вычисляет SHA256 файла `go.sum`. Пока зависимости не менялись, кэш восстанавливается и `go mod download` пропускается полностью.

### Задание 5. Артефакты

Собери бинарник (`go build`) и загрузи как **artifact** job'ы (опционально — шаг `actions/upload-artifact`). Когда артефакт полезен, а когда достаточно только Docker-образа?

```yaml
- name: Build binary
  run: |
    CGO_ENABLED=0 GOOS=linux GOARCH=amd64 \
      go build -o dist/app-linux-amd64 ./cmd/server

- name: Upload artifact
  uses: actions/upload-artifact@v4
  with:
    name: app-linux-amd64
    path: dist/app-linux-amd64
    retention-days: 7
```

Артефакт (бинарник) полезен, когда деплой происходит без Docker — например, на голый сервер через scp или когда нужно передать результат сборки между job'ами одного workflow. Docker-образ достаточен, когда целевая среда — Kubernetes или любой container runtime.

### Задание 6. Ограничения бесплатного тарифа (обзор)

Кратко: лимиты минут, приватные репозитории, self-hosted runners — где искать актуальные правила в документации GitHub.

Актуальные лимиты: для публичных репозиториев минуты не ограничены. Для приватных — бесплатный план даёт 2 000 минут/месяц на `ubuntu-latest`. Windows/macOS-раннеры потребляют минуты с повышающим коэффициентом (×2 и ×10 соответственно). Self-hosted runners расходуют только ресурсы хост-машины, минуты GitHub не тратятся.

Актуальные данные: `Settings → Billing → Actions` или [docs.github.com/billing/managing-billing-for-github-actions](https://docs.github.com/en/billing/managing-billing-for-github-actions).

---

## Полезные ссылки

- [GitHub Actions — Workflow syntax](https://docs.github.com/en/actions/writing-workflows/workflow-syntax-for-github-actions)
- [actions/setup-go — официальный action](https://github.com/actions/setup-go)
- [actions/cache — кэширование зависимостей](https://github.com/actions/cache)
- [GitHub Actions — Contexts (github.*, env.*, secrets.*)](https://docs.github.com/en/actions/writing-workflows/choosing-what-your-workflow-does/accessing-contextual-information-about-workflow-runs)
- [GitHub Actions — Matrix strategy](https://docs.github.com/en/actions/writing-workflows/choosing-what-your-workflow-does/running-variations-of-jobs-in-a-workflow)

---

## Чекпоинты готовности

- [ ] Создаю workflow с нуля и читаю логи упавшего шага
- [ ] Понимаю `on` / `jobs` / `steps` и контекст `github.*`
- [ ] Знаю, зачем матрица и кэш зависимостей
