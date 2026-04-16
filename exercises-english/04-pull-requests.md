# 04. Pull Requests

## Цель
Писать PR-описания, которые reviewer может оценить без звонка; правильно просить review; отвечать на запрос изменений; понимать PR-этикет в open-source и командной работе.

---

## Структура хорошего PR-описания

```
## Summary
Short description of what this PR does and why.

## Changes
- List of meaningful changes (not a copy of diff)
- Group by area if the PR is large

## Testing
How you tested this. What edge cases you covered.

## Screenshots / recordings (if UI)
Before / After

## Notes for reviewer
Anything you're uncertain about. Where to look first.

## Related
Closes #N / Fixes #N / Related to #N
```

---

## Задания

### Задание 1. Разбор плохого PR

Прочитай и объясни, что не так:

> **Title:** `fix stuff`
> **Description:** *"Fixed the bug. Also changed some other things. LGTM"*

Что нужно улучшить? Перепиши title и description для следующего контекста:
- Исправлен баг: при concurrent записях в map возникал data race
- Добавлена защита через `sync.RWMutex`
- Покрыто тестом с `-race`
- Связан с issue #88

**Твой PR:**

**Эталон:**
```
Title: fix(cache): prevent data race on concurrent map writes

## Summary
Fixes a data race in the in-memory cache that occurred when multiple
goroutines wrote to the map simultaneously. Added a `sync.RWMutex`
to guard all reads and writes.

## Changes
- Wrapped cache map access with `RWMutex` in `cache/store.go`
- Read operations use `RLock` to allow concurrent reads
- Added `TestCacheRace` that passes `go test -race`

## Testing
- `go test -race ./cache/...` — no races detected
- Load tested with 100 concurrent writers and readers for 30 seconds

## Related
Fixes #88
```

---

### Задание 2. Напиши PR по ситуации

**Ситуация:** Ты реализовал health-check endpoint `GET /healthz`. Он проверяет подключение к БД и возвращает `{"status":"ok"}` или `{"status":"degraded","reason":"db: connection refused"}`. Нет UI. Проверил руками и написал интеграционный тест.

Напиши полное PR-описание:

```
Title:
---
Description:
```

**Эталон:**
```
Title: feat(api): add /healthz endpoint with database connectivity check

## Summary
Adds a `GET /healthz` endpoint for liveness and readiness probes.
The endpoint pings the database and returns the service status as JSON.
This unblocks the Kubernetes deployment (see #102).

## Changes
- `handler/health.go`: new handler that pings the DB via `db.PingContext`
- `router.go`: register `GET /healthz` route (no auth middleware)
- `handler/health_test.go`: integration tests for healthy and degraded states

## Response format
**Healthy:**
```json
{"status": "ok"}
```
**Degraded (DB unreachable):**
```json
{"status": "degraded", "reason": "db: connection refused"}
```

## Testing
- Integration test with a mock DB that returns an error on ping
- Manual test against local Docker Compose setup

## Notes for reviewer
I intentionally left auth off this endpoint — is that correct for our setup,
or should we add a shared secret check?

## Related
Closes #102
```

---

### Задание 3. PR с breaking change

**Ситуация:** Ты переименовал тип `Config` в `ClientConfig` по всему проекту, потому что он конфликтовал с `grpc.Config`. Поменял 12 файлов. Добавил раздел в CHANGELOG.

Напиши PR-описание с предупреждением о breaking change:

**Эталон:**
```
Title: refactor!: rename Config to ClientConfig to avoid grpc.Config collision

## Summary
Renames `Config` to `ClientConfig` throughout the package to resolve
a naming conflict with `google.golang.org/grpc.Config` that caused
compilation errors for users importing both packages.

## ⚠️ Breaking change
This is a source-level breaking change. Users must rename:
```go
// Before
cfg := mylib.Config{Timeout: 5 * time.Second}

// After
cfg := mylib.ClientConfig{Timeout: 5 * time.Second}
```

## Changes
- Renamed `Config` → `ClientConfig` in 12 files
- Updated all internal usages
- Updated `CHANGELOG.md`
- No behavior changes

## Testing
- `go build ./...` — clean
- `go vet ./...` — no issues
- All existing tests pass

## Migration
Search for `mylib.Config{` and replace with `mylib.ClientConfig{`.
A codemod script is available at `scripts/migrate_config.sh`.
```

---

### Задание 4. WIP / Draft PR — когда и как

WIP PR используют для раннего feedback. Напиши правильный opening comment для Draft PR:

**Ситуация:** Ты начал реализацию rate limiting через Token Bucket. Базовая структура готова, но нет персистентности и тестов. Хочешь показать direction команде.

**Эталон:**
```
Title: [Draft] feat(ratelimit): implement token bucket rate limiter

## Status: Draft — not ready for merge

## What's done
- `ratelimit/bucket.go`: Token Bucket implementation with `Allow()` and `Wait()` methods
- Basic unit tests for the core algorithm

## What's missing
- [ ] Redis-backed storage for distributed rate limiting
- [ ] Middleware integration for HTTP handler
- [ ] Benchmarks
- [ ] Documentation

## Questions for reviewers
1. Should `Allow()` block or return false immediately? I went with non-blocking, but the use case might prefer blocking.
2. Is `time.Now` injection needed for testing, or is a clock interface overkill here?

Please share thoughts on the API design before I build more on top of it.
```

---

### Задание 5. Запрос на review — правильные фразы

Как правильно попросить review в разных ситуациях:

**Заполни фразы:**

1. Ты хочешь, чтобы конкретный человек проверил архитектурное решение, а не весь код:
   > "Hey @alice, _______"

2. PR большой — скажи reviewer, с чего начать:
   > "This is a large PR. _______"

3. Ты не уверён в одном месте и хочешь мнение:
   > "I'm not sure about _______ — happy to change the approach if _______ ."

4. PR срочный (hotfix):
   > "This is a hotfix for _______. _______"

**Эталон:**
1. «Hey @alice, would you mind taking a look at the architecture in `service/pipeline.go`? I'm mainly interested in feedback on the interface design, not line-by-line review.»
2. «This is a large PR. I'd suggest starting with `core/scheduler.go` — that's where the main logic lives. Everything else is plumbing.»
3. «I'm not sure about the error wrapping in `handler.go:42` — happy to change the approach if using `%w` causes issues downstream.»
4. «This is a hotfix for the production panic (#445). Keeping it minimal — only the nil-check fix, no refactoring. Would appreciate a quick review.»

---

### Задание 6. Отвечаем на requested changes

Reviewer попросил изменений. Напиши ответ на каждый комментарий:

**Комментарий 1:** *"This function is too long. Consider extracting the validation logic."*

**Комментарий 2:** *"Why not use `errors.As` here instead of type assertion?"*

**Комментарий 3:** *"This will panic if `cfg` is nil."* (reviewer прав, ты это пропустил)

**Комментарий 4:** *"Nit: rename `x` to something more descriptive."*

**Комментарий 5:** *"I don't think we need this abstraction. It adds complexity without clear benefit."*

**Эталон:**
1. «Good point. I've extracted `validateRequest()` in the latest commit (abc1234). Let me know if it reads better now.»
2. «You're right — `errors.As` is the correct approach here. Updated in abc1234. Thanks for the catch.»
3. «Fixed in abc1234 — added a nil guard at the top of the function. My mistake for not catching this.»
4. «Done — renamed to `retryCount` which is more descriptive.»
5. «Fair concern. My reasoning was _______ — but if the team agrees it's not worth the complexity, I'm happy to simplify. What would you prefer instead?»

---

### Задание 7. Merge strategies — когда использовать

Объясни по-английски разницу для своей команды:

| Стратегия | Когда использовать | Одно предложение-объяснение |
|-----------|--------------------|-----------------------------|
| Merge commit | | |
| Squash and merge | | |
| Rebase and merge | | |

**Эталон:**
- **Merge commit:** «Use when you want to preserve the full branch history, especially for long-running feature branches where intermediate commits are meaningful.»
- **Squash and merge:** «Use for small PRs or when the branch history is noisy (WIP commits, typo fixes) — all changes appear as one clean commit on main.»
- **Rebase and merge:** «Use when you want a linear history without merge commits, and the branch commits are already clean and atomic.»

---

### Задание 8. Self-review checklists

Перед тем как попросить review, пробегись по чеклисту. Напиши по-английски 8 пунктов для Go-проекта:

**Твой чеклист:**
- [ ] ...

**Эталон:**
- [ ] `go build ./...` passes with no errors
- [ ] `go test ./...` passes
- [ ] `go vet ./...` reports no issues
- [ ] No new linter warnings (`golangci-lint run`)
- [ ] Every exported symbol has a godoc comment
- [ ] Error messages don't start with a capital letter (Go convention)
- [ ] No hardcoded values — configuration is passed via arguments or env vars
- [ ] PR description explains *why*, not just *what*

---

### Задание 9. Тренировка — PR за 10 минут

Придумай вымышленный сценарий (например, ты добавляешь rate limiting в API-gateway). Напиши полное PR-описание за 10 минут. Затем перечитай и оцени:

- [ ] Title информативен
- [ ] Summary объясняет зачем, а не что
- [ ] Changes конкретны
- [ ] Есть заметки для reviewer
- [ ] Указан связанный issue

---

## Полезные фразы

| Фраза | Контекст |
|-------|---------|
| `This PR is ready for review.` | открываешь review |
| `Happy to discuss the approach before implementing further.` | draft PR |
| `Fixed in the latest commit.` | ответ на review |
| `Good catch — my mistake.` | принятие ошибки |
| `I see your point, but my reasoning is X.` | аргументированное несогласие |
| `Left a clarifying comment inline.` | добавил комментарий в код |
| `Closing in favor of a simpler approach in #N.` | закрытие PR |
| `LGTM` | Looks Good To Me — одобрение |
| `nit:` | незначительное замечание (необязательно исправлять) |
| `blocking:` | обязательно исправить перед merge |

---

## Полезные ссылки

- [GitHub Docs: About pull requests](https://docs.github.com/en/pull-requests/collaborating-with-pull-requests/proposing-changes-to-your-work-with-pull-requests/about-pull-requests)
- [Google Engineering Practices: Writing good CL descriptions](https://google.github.io/eng-practices/review/developer/cl-descriptions.html)
- [Conventional Comments](https://conventionalcomments.org/)

---

## Чекпоинты готовности

- [ ] Пишу PR-описание без черновика за 5 минут
- [ ] Title у меня всегда информативен
- [ ] Умею написать breaking change PR с предупреждением
- [ ] Отвечаю на review вежливо и конкретно
- [ ] Знаю когда использовать Draft PR
