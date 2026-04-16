# 05. Стадии пайплайна: lint, test, build, publish

## Цель

Спроектировать **линейный и параллельный** пайплайн: порядок стадий, кэш, артефакты, когда останавливать пайплайн после первой ошибки.

---

## Задания

### Задание 1. Типичный порядок

Расставь в логичном порядке (и обоснуй): `lint`, `unit tests`, `integration tests`, `build binary`, `build Docker image`, `deploy to staging`. Что можно распараллелить?

Рекомендуемый порядок:

```
lint ──┐
       ├──► unit tests ──► build binary ──► build Docker image ──► deploy to staging
       │
       └── (параллельно с unit tests)
integration tests ──► (только после build, если нужен бинарник)
```

**Обоснование порядка:**
- `lint` и `unit tests` — самые быстрые, дают мгновенную обратную связь. Можно запускать **параллельно** друг с другом.
- `integration tests` — требуют внешних зависимостей (БД, брокеры), запускаются после `lint`/`unit` чтобы не тратить ресурсы при явных ошибках кода.
- `build binary` → `build Docker image` — линейно: образ включает бинарник.
- `deploy to staging` — только после успешной сборки образа.

**Диаграмма зависимостей стадий (текстовая форма):**

```
[lint]           [unit-test]
    \                /
     \              /
      [integration-test]
            |
         [build]
            |
     [docker-build]
            |
    [deploy-staging]
```

### Задание 2. Fail fast

Почему линтер и быстрые unit-тесты часто ставят **раньше** долгих e2e? Исключения?

Принцип fail fast: если код не компилируется или нарушает стиль, нет смысла тратить ресурсы на 30-минутные e2e. Быстрая обратная связь (lint за 30 сек, unit за 2 мин) позволяет разработчику исправить ошибку, не ожидая полного прогона.

**Конфигурация fail-fast в GitHub Actions:**

```yaml
strategy:
  fail-fast: true   # отменить остальные job'ы матрицы при первом падении
```

**Исключения:** если нужно собрать полный отчёт о всех проблемах (например, при ночном аудите качества), `fail-fast: false` позволяет увидеть полную картину даже при частичных падениях.

> 💡 Подсказка: Линтер дешевле теста: он не поднимает сервисы, не создаёт данные. Вложи в lint максимум проверок — это самый дешёвый gate качества.

### Задание 3. Артефакты

1. Что сохраняют как артефакт: jar, бинарник, отчёт coverage, `docker save` tarball?
2. Сколько дней обычно хранят артефакты и зачем политика очистки?

Типичные артефакты и срок хранения:

| Тип артефакта | Типичный срок | Причина |
|---|---|---|
| Бинарник / JAR | 7–30 дней | Нужен для деплоя из истории |
| Отчёт coverage (HTML) | 7 дней | Только для инспекции в PR |
| Docker tarball (`docker save`) | Редко хранят | Тяжёлый, проще пересобрать |
| Тестовый XML-отчёт | 30 дней | Аналитика трендов тестов |

Политика очистки нужна, чтобы не тратить дорогостоящее хранилище. GitHub Actions удаляет артефакты через `retention-days`; в Jenkins — настройка `Discard old builds`.

### Задание 4. Кэш между прогонами

Что кэшируют: `~/.cache/go-build`, `node_modules`, Docker layer cache? Что может пойти не так при «битом» кэше?

| Что кэшируют | Ключ инвалидации | Риски |
|---|---|---|
| `~/.cache/go-build` | хэш `go.sum` | Редко, но кэш может быть для другой платформы |
| `~/go/pkg/mod` | хэш `go.sum` | Изменение модуля без обновления sum |
| `node_modules` | хэш `package-lock.json` | Нативные модули под другую ОС |
| Docker BuildKit layers | хэш содержимого слоя | Инструкция `RUN apt-get` кэшируется и содержит старые пакеты |

При «битом» кэше: удали ключ вручную через UI CI или измени суффикс ключа (`v2-go-...`).

### Задание 5. Практика (один инструмент)

В **GitHub Actions** или **Jenkins** добавь отдельную стадию `lint` (`golangci-lint`, `eslint`, и т.д.). Убедись, что падение линтера **красит** сборку.

```yaml
jobs:
  lint:
    name: Lint
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-go@v5
        with:
          go-version: "1.22"
      - name: golangci-lint
        uses: golangci/golangci-lint-action@v6
        with:
          version: latest
          args: --timeout=5m
```

> 💡 Подсказка: `golangci-lint-action` кэширует результаты линтера между прогонами. При нулевых изменениях анализируемых файлов — мгновенный результат.

### Задание 6. Параллельные job'ы

Настрой два параллельных job'а: например, `test` и `lint` на одном уровне, затем `build` только если оба зелёные. В GitHub Actions — `needs`; в Jenkins — `parallel` stage.

**GitHub Actions — параллельные job'ы с зависимостью через `needs`:**

```yaml
jobs:
  lint:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-go@v5
        with:
          go-version: "1.22"
      - uses: golangci/golangci-lint-action@v6

  test:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-go@v5
        with:
          go-version: "1.22"
      - run: go test -race ./...

  build:
    runs-on: ubuntu-latest
    needs: [lint, test]       # ждёт оба job'а
    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-go@v5
        with:
          go-version: "1.22"
      - run: go build -o dist/app ./cmd/server
      - uses: actions/upload-artifact@v4
        with:
          name: app-binary
          path: dist/app
```

**Jenkins — параллельные стадии:**

```groovy
stage('Parallel checks') {
    parallel {
        stage('Lint') {
            steps { sh 'golangci-lint run ./...' }
        }
        stage('Test') {
            steps { sh 'go test -race ./...' }
        }
    }
}
stage('Build') {
    steps { sh 'go build -o dist/app ./cmd/server' }
}
```

> 💡 Подсказка: В GitHub Actions `needs` принимает массив job-имён. Если хотя бы один из них упал — зависимый job не запускается (статус `skipped`).

---

## Полезные ссылки

- [GitHub Actions — Using jobs in a workflow (needs)](https://docs.github.com/en/actions/writing-workflows/choosing-what-your-workflow-does/using-jobs-in-a-workflow)
- [GitHub Actions — fail-fast strategy](https://docs.github.com/en/actions/writing-workflows/choosing-what-your-workflow-does/running-variations-of-jobs-in-a-workflow#handling-failures)
- [golangci-lint — GitHub Action](https://github.com/golangci/golangci-lint-action)
- [Jenkins — Parallel stages](https://www.jenkins.io/doc/book/pipeline/syntax/#parallel)
- [actions/upload-artifact](https://github.com/actions/upload-artifact)

---

## Чекпоинты готовности

- [ ] Объясняю порядок стадий и идею fail fast
- [ ] Различаю артефакт и кэш
- [ ] Умею выразить параллельность и зависимости между job'ами
