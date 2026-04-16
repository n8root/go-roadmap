# 02. Commit Messages

## Цель
Писать чёткие, информативные коммит-сообщения на английском за 30 секунд, следуя Conventional Commits и стилю крупных open-source проектов.

---

## Формат для запоминания

```
<type>(<scope>): <short summary>          ← subject line: ≤72 символа
                                           ← пустая строка
<body>                                     ← объясняет «почему», не «что»
                                           ← пустая строка
<footer>                                   ← BREAKING CHANGE, Fixes #N
```

**Типы:** `feat` / `fix` / `refactor` / `perf` / `test` / `docs` / `chore` / `ci` / `build`

**Глаголы subject line** (императив, без точки на конце):
`add`, `remove`, `update`, `rename`, `extract`, `fix`, `revert`, `enable`, `disable`, `improve`, `replace`, `migrate`, `expose`, `hide`, `handle`, `validate`, `cache`, `retry`, `throttle`

---

## Задания

### Задание 1. Исправь плохой коммит

Переформулируй каждое сообщение по правилам:

| Плохо | Почему плохо | Твой вариант |
|-------|-------------|--------------|
| `fixed bug` | нет типа, нет контекста, прошедшее время | |
| `WIP` | бессмысленно для истории | |
| `changes` | слишком общо | |
| `update code` | «code» не говорит ничего | |
| `I added a new feature for users` | местоимение, прошедшее время, нет типа | |
| `fix: fix the fix` | тавтология, непонятно что | |
| `auth` | нет глагола, нет контекста | |
| `HOTFIX PRODUCTION ASAP` | крик, нет типа, нет описания | |

**Эталон:**
- `fixed bug` → `fix(auth): prevent token refresh loop on 401`
- `WIP` → `feat(upload): add multipart form parsing (draft)`
- `changes` → `refactor(db): simplify connection pool initialization`
- `update code` → `perf(cache): replace linear scan with hash lookup`
- `I added a new feature for users` → `feat(profile): add avatar upload endpoint`
- `fix: fix the fix` → `fix(payments): handle nil pointer when card is missing`
- `auth` → `feat(auth): add OAuth2 PKCE flow support`
- `HOTFIX PRODUCTION ASAP` → `fix(api): return 503 instead of 500 on DB timeout`

---

### Задание 2. Напиши коммит по диффу

Для каждого вымышленного diff-описания напиши полный коммит (subject + body при необходимости).

**Ситуация A:**
Ты добавил middleware, которое логирует каждый HTTP-запрос: метод, путь, статус-код, время ответа. Раньше этого не было совсем.

```
Твой коммит:
```

**Эталон A:**
```
feat(middleware): add request logging with method, path, status, and duration

Logs all incoming HTTP requests using structured logging (slog).
Previously, there was no way to trace slow or failing endpoints
without adding debug prints manually.
```

---

**Ситуация B:**
Обнаружил баг: при пустом `user_id` в JWT-токене сервис паниковал вместо того, чтобы вернуть 401. Добавил проверку.

```
Твой коммит:
```

**Эталон B:**
```
fix(auth): return 401 instead of panicking on empty user_id in JWT

An empty user_id claim caused a nil pointer dereference in the
user lookup handler. Added an early validation check before
passing the claim downstream.

Fixes #312
```

---

**Ситуация C:**
Переименовал пакет `util` в `internal/convert` и перенёс туда только функции конвертации; остальные функции остались в `internal/format`.

```
Твой коммит:
```

**Эталон C:**
```
refactor: split util package into convert and format

The util package had grown to contain unrelated helpers.
- internal/convert: type conversion and parsing functions
- internal/format: string formatting and templating helpers

No behavior changes.
```

---

**Ситуация D:**
Добавил кэширование ответов сторонней API через Redis с TTL 5 минут. Это снизило количество исходящих запросов с ~1000/мин до ~10/мин.

```
Твой коммит:
```

**Эталон D:**
```
perf(pricing): cache external rate API responses in Redis for 5 min

Outbound requests to the rate service dropped from ~1000/min to ~10/min
under typical load. Cache key includes currency pair; TTL is configurable
via RATE_CACHE_TTL env var (default: 5m).
```

---

### Задание 3. Коммиты с BREAKING CHANGE

Напиши коммиты для следующих breaking changes:

**Ситуация A:** Ты изменил сигнатуру функции `NewClient(url string)` → `NewClient(cfg Config)`. Все вызовы нужно обновить.

```
Твой коммит:
```

**Эталон A:**
```
feat(client)!: replace NewClient(url) with NewClient(cfg Config)

Passing a Config struct allows setting timeouts, retries, and headers
without adding more positional arguments. Callers must update their
initialization code.

BREAKING CHANGE: NewClient now accepts Config instead of a URL string.
Migrate: NewClient(url) → NewClient(Config{URL: url})
```

---

**Ситуация B:** Удалил deprecated endpoint `POST /v1/login`, который работал рядом с `POST /v2/auth` уже 6 месяцев.

```
Твой коммит:
```

**Эталон B:**
```
remove(api)!: drop deprecated POST /v1/login endpoint

The endpoint has been deprecated since v2.0.0 (6 months ago).
All clients should use POST /v2/auth instead.

BREAKING CHANGE: POST /v1/login no longer exists.
```

---

### Задание 4. Серия коммитов для фичи

Ты реализуешь фичу «экспорт данных в CSV». Опиши серию из 4–5 коммитов в правильном порядке — от первого к последнему. Каждый коммит должен быть атомарным.

**Твои коммиты:**
1.
2.
3.
4.
5.

**Эталон (один из вариантов):**
1. `feat(export): add CSV encoder for user records`
2. `feat(export): add streaming download handler for /export/users`
3. `test(export): add table-driven tests for CSV encoder`
4. `feat(export): add Content-Disposition header with dynamic filename`
5. `docs(api): document GET /export/users endpoint`

---

### Задание 5. Revert и hotfix — особые случаи

**Ситуация:** Коммит `a1b2c3d` ("feat(cache): add in-memory LRU cache") сломал production — память растёт без ограничений. Нужно откатить и оставить объяснение.

Напиши коммит для `git revert`:

**Эталон:**
```
revert: revert "feat(cache): add in-memory LRU cache"

This reverts commit a1b2c3d.

The LRU cache had no upper bound on entry count, causing unbounded
memory growth under high write load. Reverting while a proper
max-size limit is implemented.

See: #445
```

---

### Задание 6. Заготовки — доведи до автоматизма

Заполни шаблоны, не думая больше 10 секунд каждый. Придумай scope и детали сам.

1. `fix(_____): _____` — баг в валидации email
2. `feat(_____): _____` — новый endpoint для пагинации
3. `perf(_____): _____` — оптимизация медленного SQL-запроса
4. `refactor(_____): _____` — упрощение сложной функции
5. `chore(_____): _____` — обновление зависимостей
6. `test(_____): _____` — добавление тестов для edge case
7. `ci(_____): _____` — добавление линтера в pipeline
8. `docs(_____): _____` — документирование конфигурации

**Эталон:**
1. `fix(user): reject email addresses without a domain part`
2. `feat(posts): add cursor-based pagination to GET /posts`
3. `perf(orders): replace N+1 query with single JOIN in order list`
4. `refactor(parser): extract token validation into separate function`
5. `chore(deps): upgrade go.sum and update indirect dependencies`
6. `test(auth): add cases for expired and malformed tokens`
7. `ci(lint): add golangci-lint step to pull request workflow`
8. `docs(config): document all supported environment variables`

---

### Задание 7. Стиль крупных проектов — имитация

Изучи паттерны из реальных проектов и воспроизведи стиль:

**Kubernetes-стиль** (без scope, длинный body):
```
Increase default timeout for kubelet healthz endpoint

The previous 10s timeout was too aggressive for nodes under heavy load,
causing false evictions. This change sets the default to 30s and
adds a flag --kubelet-healthz-timeout for operator configuration.
```

Напиши коммит в kubernetes-стиле для: «увеличил лимит горутин в пуле с 100 до 500, потому что под нагрузкой очередь переполнялась».

**Эталон:**
```
Increase goroutine pool limit from 100 to 500

Under sustained load, the task queue was saturating with the previous
limit of 100 workers, causing request timeouts. Profiling showed
that goroutines were mostly waiting on I/O, not CPU-bound, making
a larger pool safe to run on existing hardware.
```

---

### Задание 8. Commit message — чего избегать

Укажи что не так в каждом примере и исправь:

1. `fix: fixed the thing that was broken in the auth service because of the null pointer exception that occurred when the user id was not set in the token and caused a 500 error`
2. `feat: WIP - don't merge`
3. `update dependencies and fix bugs and add new feature`
4. `[TICKET-123] stuff`
5. `Fix.`

---

### Задание 9. Тренировка скорости

Поставь таймер на 5 минут. За это время напиши 8 разных коммит-сообщений для вымышленного проекта (например, «go-payments-service»). Каждое — разный тип, разный scope.

После — оцени каждое по критериям:
- [ ] Начинается с типа
- [ ] Subject ≤ 72 символа
- [ ] Глагол в императиве
- [ ] Понятно без контекста

---

## Полезные ссылки

- [Conventional Commits specification](https://www.conventionalcommits.org/)
- [How to Write a Git Commit Message (Chris Beams)](https://cbea.ms/git-commit/)
- [Angular commit message guidelines](https://github.com/angular/angular/blob/main/CONTRIBUTING.md#commit)
- [Kubernetes commit guidelines](https://www.kubernetes.dev/docs/guide/contributing/commit-messages/)

---

## Чекпоинты готовности

- [ ] Знаю 10+ типов коммитов наизусть
- [ ] Пишу subject line за 15 секунд
- [ ] Знаю когда нужен body, а когда нет
- [ ] Правильно оформляю BREAKING CHANGE
- [ ] Могу написать серию атомарных коммитов для любой фичи
