# 03. GitHub Issues & Bug Reports

## Цель
Писать чёткие issues — баг-репорты, feature requests, вопросы — так, чтобы maintainer мог немедленно начать работу без уточняющих вопросов.

---

## Структура хорошего issue

### Bug Report
```
**Summary**
One-line description of the bug.

**Environment**
- OS / version:
- Go version:
- Library version:

**Steps to reproduce**
1. Step one
2. Step two
3. Step three

**Expected behavior**
What should happen.

**Actual behavior**
What actually happens (include error message / stack trace).

**Minimal reproducible example**
<code block>

**Additional context**
Logs, screenshots, related issues.
```

### Feature Request
```
**Problem / motivation**
What problem are you trying to solve? (not the solution)

**Proposed solution**
What you'd like to see.

**Alternatives considered**
Other approaches you thought about.

**Additional context**
Links, prior art, related issues.
```

---

## Задания

### Задание 1. Исправь плохой баг-репорт

Перепиши issue так, чтобы maintainer мог воспроизвести баг.

**Исходный issue:**
> *"it doesn't work. when I use the library it crashes. please fix asap"*

```
Твой переписанный issue:
```

**Эталон:**
```
## Bug: panic on nil pointer when calling NewClient with empty URL

**Environment**
- OS: Ubuntu 22.04
- Go: 1.22.1
- httpclient: v1.3.0

**Steps to reproduce**
1. Create a client with an empty URL: `NewClient("")`
2. Call `client.Get("/health")`

**Expected behavior**
An error is returned: `invalid URL: cannot be empty`.

**Actual behavior**
The program panics with:
    panic: runtime error: invalid memory address or nil pointer dereference
    goroutine 1 [running]:
    github.com/example/httpclient.(*Client).Get(...)

**Minimal reproducible example**
```go
package main

import "github.com/example/httpclient"

func main() {
    c := httpclient.NewClient("")
    c.Get("/health") // panics here
}
```
```

---

### Задание 2. Напиши баг-репорт по описанию

**Ситуация:** Ты используешь библиотеку `go-redis/v9`. Обнаружил, что при потере соединения с Redis клиент не делает автоматический reconnect и возвращает ошибку `EOF` на все последующие операции до перезапуска приложения. Go 1.22, redis/v9 v9.5.1, Redis 7.0, Docker на macOS.

Напиши полный баг-репорт:

```
Твой issue:
```

**Эталон:**
```
## Bug: client does not reconnect after Redis connection drop

**Environment**
- OS: macOS 14 (Docker)
- Go: 1.22.0
- go-redis/v9: v9.5.1
- Redis: 7.0 (Docker)

**Steps to reproduce**
1. Connect to Redis using `redis.NewClient`
2. Run a `PING` loop every second
3. Stop the Redis container: `docker stop redis`
4. Start it again after 10 seconds: `docker start redis`
5. Observe that `PING` never recovers

**Expected behavior**
The client reconnects automatically and PINGs succeed again after Redis restarts.

**Actual behavior**
All commands after the connection drop return `EOF`.
Restarting the Go application fixes the issue.

**Minimal reproducible example**
```go
rdb := redis.NewClient(&redis.Options{Addr: "localhost:6379"})
for {
    err := rdb.Ping(ctx).Err()
    fmt.Println(err) // prints "EOF" forever after Redis restart
    time.Sleep(time.Second)
}
```

**Additional context**
Setting `MaxRetries: 3` did not help. Related: #1234
```

---

### Задание 3. Feature Request — сформулируй проблему, не решение

Золотое правило: описывай **боль**, не конкретную реализацию. Переформулируй:

| Слабая формулировка (решение) | Сильная формулировка (проблема) |
|-------------------------------|--------------------------------|
| «Add a `--json` flag to the CLI» | |
| «Add Redis support» | |
| «Make timeout configurable» | |
| «Add a retry method» | |

**Эталон:**
- «Add a `--json` flag» → «Machine-readable output is needed for scripting; the current human-readable format is hard to parse with `jq`»
- «Add Redis support» → «In-process caching doesn't survive restarts; we need a shared cache for multi-instance deployments»
- «Make timeout configurable» → «The hardcoded 5s timeout causes failures in high-latency environments; there is no way to override it»
- «Add a retry method» → «Transient network errors require manual retry loops; this is boilerplate that could be built into the client»

---

### Задание 4. Напиши feature request

**Ситуация:** Ты используешь CLI-утилиту `dbmigrate`. Сейчас при прогоне миграций нет возможности сделать «dry run» — посмотреть, какие SQL-запросы будут выполнены, без реального изменения БД. Это мешает code review и аудиту.

Напиши feature request:

**Эталон:**
```
## Feature: add --dry-run flag to preview migrations without applying them

**Problem / motivation**
There is currently no way to inspect the SQL that `dbmigrate up` will execute
before it runs. During code review, reviewers must read migration source files
manually and mentally reconstruct the final SQL. This is error-prone,
especially with conditional migrations or template-generated SQL.

**Proposed solution**
Add a `--dry-run` flag that prints the SQL statements to stdout in the order
they would be executed, without applying any changes to the database.

Example output:
    $ dbmigrate up --dry-run
    [DRY RUN] Would execute migration 003_add_index.sql:
    CREATE INDEX CONCURRENTLY idx_users_email ON users(email);
    [DRY RUN] Would execute migration 004_drop_column.sql:
    ALTER TABLE orders DROP COLUMN legacy_field;
    2 migrations would be applied.

**Alternatives considered**
- Reading migration files manually — doesn't work for generated SQL
- Running against a test database — requires maintaining a separate DB

**Additional context**
Similar feature exists in `golang-migrate` (`--verbose` flag) and Flyway (`dryRunOutput`).
```

---

### Задание 5. Оформление — titles и labels

Напиши заголовки (titles) для следующих issues. Title должен быть конкретным и начинаться с ключевого слова (`Bug:`, `Feature:`, `Question:`, или без prefix — зависит от проекта).

**Ситуации:**
1. Функция `Parse()` возвращает неправильный результат при входе с символами Unicode.
2. Хочешь попросить добавить поддержку OpenTelemetry tracing.
3. Непонятно, как правильно закрыть соединение с пулом после завершения работы.
4. Горутины утекают при отмене контекста внутри `Watch()`.
5. Нужна возможность экспортировать метрики в формате Prometheus.

**Эталон:**
1. `Bug: Parse() returns incorrect result for Unicode input`
2. `Feature: add OpenTelemetry tracing support`
3. `Question: how to properly close the connection pool on shutdown?`
4. `Bug: goroutine leak in Watch() when context is cancelled`
5. `Feature: expose Prometheus-compatible metrics endpoint`

---

### Задание 6. Стек-трейс — как его подавать в issue

Плохо: вставить 200 строк сырого лога.
Хорошо: вырезать релевантную часть + указать контекст.

**Задание:** из следующего сырого вывода оставь только нужное для issue и добавь контекст:

```
2024/03/15 14:23:01 Starting server...
2024/03/15 14:23:01 Connected to database
2024/03/15 14:23:01 Listening on :8080
2024/03/15 14:23:45 GET /health 200 1.2ms
2024/03/15 14:24:01 GET /api/users 200 45ms
2024/03/15 14:24:03 POST /api/orders 500 3001ms
goroutine 47 [running]:
runtime/debug.Stack()
	/usr/local/go/src/runtime/debug/stack.go:24 +0x65
main.panicHandler(...)
	/app/middleware/recover.go:18 +0x8f
main.(*OrderService).Create(0xc000120000, {0x15a3b40, 0xc000118300}, 0xc0001a4000)
	/app/service/orders.go:67 +0x1cd
main.handleCreateOrder(...)
	/app/handler/orders.go:42 +0x2b1
net/http.(*ServeMux).ServeHTTP(...)
...
2024/03/15 14:24:03 panic recovered: runtime error: index out of range [3] with length 3
```

**Эталон (что включить в issue):**
```
**Stack trace (truncated)**

The panic occurs in `OrderService.Create` at `service/orders.go:67`:

    goroutine 47 [running]:
    main.(*OrderService).Create(...)
        /app/service/orders.go:67 +0x1cd
    main.handleCreateOrder(...)
        /app/handler/orders.go:42 +0x2b1

**Error:** `index out of range [3] with length 3`

The panic is triggered by `POST /api/orders` and takes ~3 seconds before failing,
suggesting it happens during a slow downstream call.
```

---

### Задание 7. Закрытие issue — хорошие комментарии

Ты нашёл причину бага, который кто-то открыл. Напиши комментарий с объяснением, как закрыть issue.

**Ситуация:** баг был в том, что пользователь не передавал `Content-Type: application/json`, поэтому сервер возвращал 400.

**Эталон:**
```
Closing as not a bug — this is expected behavior.

The server requires `Content-Type: application/json` on all POST requests.
When it's missing, the request body is not parsed and the server returns `400 Bad Request`.

To fix on your side, add the header to your request:
```sh
curl -X POST https://api.example.com/orders \
  -H "Content-Type: application/json" \
  -d '{"item": "book"}'
```

I'll update the docs to make this requirement more prominent. See PR #456.
```

---

### Задание 8. Перекрёстные ссылки

В GitHub issue нужно уметь грамотно ссылаться на другие issue, PR и коммиты. Заполни шаблоны:

**Ситуации:**
1. Этот баг — дубликат issue #234.
2. Баг будет исправлен в PR #89.
3. Это частично решает feature request #101.
4. Проблему впервые заметили в коммите `a1b2c3`.
5. Баг появился после merge PR #67.

**Эталон:**
1. `Duplicate of #234.`
2. `Will be fixed in #89.`
3. `Partially addresses #101.`
4. `First observed in a1b2c3.`
5. `Regression introduced in #67.`

---

### Задание 9. Тренировка — 3 issue за 15 минут

Придумай вымышленный проект (например, `go-taskqueue` — библиотека для очередей задач). Напиши за 15 минут:

1. Один баг-репорт (реалистичный баг)
2. Один feature request (полезная фича)
3. Один вопрос (question issue)

Используй полные шаблоны из начала раздела.

---

## Полезные фразы

| Фраза | Когда использовать |
|-------|-------------------|
| `Steps to reproduce:` | всегда в bug report |
| `Minimal reproducible example:` | обязательно для багов |
| `Expected behavior:` | контраст с реальным |
| `I've verified this against version X.` | подтверждение версии |
| `This might be related to #N.` | мягкая ссылка на похожий issue |
| `Happy to submit a PR if this approach looks good.` | предложение помочь |
| `Closing as won't fix because...` | отказ с объяснением |
| `Closing in favor of #N.` | дублирование |
| `Would a flag / option work for your use case?` | уточнение у автора |

---

## Полезные ссылки

- [GitHub Docs: Creating an issue](https://docs.github.com/en/issues/tracking-your-work-with-issues/creating-an-issue)
- [How to Report Bugs Effectively (Simon Tatham)](https://www.chiark.greenend.org.uk/~sgtatham/bugs.html)
- [Conventional Comments](https://conventionalcomments.org/)

---

## Чекпоинты готовности

- [ ] Пишу bug report с первой попытки без лишних вопросов
- [ ] Умею формулировать feature request через боль, а не решение
- [ ] Составляю минимальный воспроизводимый пример
- [ ] Знаю как ссылаться на issue / PR / коммиты
- [ ] Грамотно закрываю issue с объяснением
