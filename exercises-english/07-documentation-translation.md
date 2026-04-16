# 07. Documentation: Translation & Paraphrasing

## Цель
Переводить техническую документацию с русского на английский и наоборот с сохранением точности; парафразировать чужую документацию своими словами; писать godoc-комментарии и README-секции.

---

## Почему перевод — лучший тренажёр

Перевод форсирует тебя:
1. Найти правильный термин (не дословный)
2. Переконструировать предложение под нормы языка
3. Понять смысл глубже, чем при чтении

**Правило:** Сначала переведи сам → потом сверяйся с эталоном.

---

## Задания

### Задание 1. Русский → Английский: объяснение концепции

Переведи на английский, как будто пишешь в README.

**Текст:**
> «Клиент использует пул соединений для повторного использования уже установленных TCP-соединений. Размер пула по умолчанию — 10 соединений. При превышении лимита новые запросы ждут в очереди. Если соединение простаивает дольше 5 минут, оно автоматически закрывается.»

**Твой перевод:**

**Эталон:**
> «The client uses a connection pool to reuse established TCP connections. The default pool size is 10 connections. When the limit is reached, new requests are queued until a connection becomes available. Idle connections are automatically closed after 5 minutes.»

**На что обратить внимание:**
- «простаивает» → «idle» (не «resting» или «waiting»)
- «автоматически закрывается» → «automatically closed» (пассивный залог нормален в доках)
- порядок предложений можно изменить для лучшего flow

---

### Задание 2. Английский → Русский: godoc

Переведи godoc осмысленно:

```
// Retry executes fn up to maxAttempts times, waiting between each attempt
// using the provided backoff strategy. It returns the last error if all
// attempts fail, or nil on success. Retry is safe for concurrent use.
// The context is checked before each attempt; if it is done, Retry returns
// ctx.Err() immediately.
```

**Твой перевод:**

**Эталон:**
> «`Retry` выполняет функцию `fn` до `maxAttempts` раз, делая паузу между попытками согласно переданной стратегии задержки. Возвращает последнюю ошибку, если все попытки неудачны, или `nil` при успехе. Функция безопасна для конкурентного использования. Контекст проверяется перед каждой попыткой: если он завершён, `Retry` немедленно возвращает `ctx.Err()`.»

---

### Задание 3. Напиши godoc самостоятельно

Напиши godoc-комментарий по-английски для следующих функций:

**A. Функция:**
```go
func NewRateLimiter(rps int, burst int) *RateLimiter
```
Создаёт rate limiter: `rps` запросов в секунду, `burst` — максимальный всплеск. Goroutine-safe.

**B. Функция:**
```go
func (c *Client) Fetch(ctx context.Context, url string) ([]byte, error)
```
Делает HTTP GET-запрос. Возвращает тело ответа. Ошибка при статусе != 2xx. Контекст отменяет запрос.

**C. Тип:**
```go
type Config struct {
    Timeout     time.Duration
    MaxRetries  int
    BaseURL     string
}
```
Конфигурация клиента. Zero value не готова к использованию — нужно передать BaseURL.

**Эталон A:**
```go
// NewRateLimiter returns a RateLimiter that allows up to rps requests per second
// with a burst of up to burst requests. It is safe for concurrent use.
```

**Эталон B:**
```go
// Fetch makes an HTTP GET request to url and returns the response body.
// It returns an error if the status code is not in the 2xx range.
// The request is cancelled when ctx is done.
```

**Эталон C:**
```go
// Config holds the configuration for a Client.
// The zero value is not usable; BaseURL must be set.
```

---

### Задание 4. README-секция: перевод с русского

Переведи секцию README:

> «## Установка
>
> Для установки используй стандартный `go get`:
>
> ```bash
> go get github.com/example/mylib@latest
> ```
>
> Библиотека требует Go 1.21 или выше. Внешних зависимостей нет.
>
> ## Быстрый старт
>
> Создай клиент и сделай первый запрос:
>
> ```go
> client := mylib.NewClient("https://api.example.com")
> resp, err := client.Get(ctx, "/users")
> if err != nil {
>     log.Fatal(err)
> }
> ```
>
> Клиент автоматически повторяет запросы при временных ошибках сети (до 3 раз с экспоненциальной задержкой).»

**Твой перевод:**

**Эталон:**
```markdown
## Installation

Install using the standard `go get` command:

```bash
go get github.com/example/mylib@latest
```

Requires Go 1.21 or later. No external dependencies.

## Quick start

Create a client and make your first request:

```go
client := mylib.NewClient("https://api.example.com")
resp, err := client.Get(ctx, "/users")
if err != nil {
    log.Fatal(err)
}
```

The client automatically retries requests on transient network errors
(up to 3 times with exponential backoff).
```

---

### Задание 5. Перефразируй — не копируй

Прочитай оригинал, закрой его, напиши то же самое своими словами по-английски.

**Оригинал (из Go blog):**
> *"Go's garbage collector is a concurrent, tri-color, mark-and-sweep collector. The most recent improvements have focused on reducing GC pauses. In Go 1.14, Go switched to asynchronous preemption, allowing the GC to preempt goroutines at any point. This reduced the stop-the-world pauses dramatically."*

**Закрой текст и напиши своими словами:**

**Эталон (один из вариантов):**
> «Go uses a concurrent mark-and-sweep GC that runs alongside the application. Recent versions focused heavily on cutting pause times. One key improvement (Go 1.14) was async preemption — the GC can now stop any goroutine at any point, which dramatically shortened stop-the-world pauses.»

---

### Задание 6. Перевод технического changelog

Переведи записи changelog с русского на английский:

1. «Исправлено: паника при передаче пустого среза в функцию `Merge`.»
2. «Добавлено: поддержка контекстов с дедлайном в методах `Read` и `Write`.»
3. «Улучшено: уменьшено количество аллокаций в горячем пути парсера на 40%.»
4. «Удалено: устаревший метод `ParseLegacy`, используйте `Parse` вместо него.»
5. «Изменено поведение: `Close` теперь ждёт завершения всех in-flight запросов.»

**Эталон:**
1. «Fixed: panic when passing an empty slice to `Merge`.»
2. «Added: deadline-aware context support in `Read` and `Write` methods.»
3. «Improved: reduced allocations in the parser hot path by 40%.»
4. «Removed: deprecated `ParseLegacy` method; use `Parse` instead.»
5. «Changed: `Close` now waits for all in-flight requests to complete before returning.»

---

### Задание 7. Перевод описания архитектуры

Переведи архитектурный абзац:

> «Сервис разделён на три слоя: транспортный (HTTP/gRPC обработчики), доменный (бизнес-логика) и инфраструктурный (работа с БД, внешними API). Зависимости идут строго от транспортного к доменному и от доменного к инфраструктурному. Обратные зависимости недопустимы. Для изоляции тестов доменный слой работает только с интерфейсами — конкретные реализации передаются через dependency injection.»

**Твой перевод:**

**Эталон:**
> «The service is organized into three layers: transport (HTTP/gRPC handlers), domain (business logic), and infrastructure (database and external API adapters). Dependencies flow strictly downward: transport → domain → infrastructure. Reverse dependencies are not allowed. To enable isolated testing, the domain layer depends only on interfaces; concrete implementations are injected at startup.»

---

### Задание 8. Напиши CHANGELOG.md секцию с нуля

По следующим коммитам напиши раздел CHANGELOG для релиза `v1.5.0`:

**Коммиты:**
- `feat(auth): add OAuth2 PKCE flow`
- `fix(cache): prevent stale reads after TTL expiry`
- `perf(db): replace N+1 queries with batch fetch`
- `refactor!: rename Config to ClientConfig`
- `chore: upgrade Go to 1.22`
- `docs: add runbook for on-call rotation`

**Твой CHANGELOG:**

**Эталон:**
```markdown
## [v1.5.0] - 2026-04-16

### Breaking Changes
- `Config` has been renamed to `ClientConfig`.
  Migrate: replace all `pkg.Config{` with `pkg.ClientConfig{`.

### Added
- OAuth2 PKCE flow support for authorization code grant (#89)

### Fixed
- Stale reads from cache after TTL expiry (#92)

### Performance
- Batch DB fetch replaces N+1 queries in the user list endpoint; ~70% latency reduction

### Changed
- Minimum required Go version is now 1.22

### Documentation
- Added on-call runbook to `docs/runbook.md`
```

---

### Задание 9. Стиль: British vs American English

Узнай разницу и исправь на American English (стандарт в большинстве open-source):

| British | American |
|---------|---------|
| `initialise` | |
| `colour` | |
| `behaviour` | |
| `licence` (существительное) | |
| `serialise` | |
| `whilst` | |

**Эталон:**
- `initialise` → `initialize`
- `colour` → `color`
- `behaviour` → `behavior`
- `licence` → `license`
- `serialise` → `serialize`
- `whilst` → `while`

---

### Задание 10. Полный цикл — переведи реальную документацию

Выбери любую страницу из [pkg.go.dev](https://pkg.go.dev) или [go.dev/doc](https://go.dev/doc). Переведи один раздел (~200 слов) на русский. Затем переведи свой перевод обратно на английский — не смотря в оригинал. Сравни с оригиналом.

Запиши:
1. Слова/фразы, которые ты перевёл не точно
2. Конструкции, которые на русском звучат иначе, чем на английском

---

## Словарь документационных конструкций

| Русский | Английский |
|---------|-----------|
| возвращает ошибку | returns an error |
| паникует если | panics if / panics when |
| безопасен для конкурентного использования | safe for concurrent use |
| нулевое значение | zero value |
| нулевое значение готово к использованию | zero value is ready to use |
| устарело | deprecated |
| не рекомендуется | not recommended / discouraged |
| экспериментальный API | experimental API, subject to change |
| передаётся по значению | passed by value |
| передаётся по указателю | passed by pointer / by reference |
| горячий путь | hot path |
| аллокация | allocation |
| утечка горутин | goroutine leak |
| гонка данных | data race |
| блокирующий вызов | blocking call |
| неблокирующий | non-blocking |

---

## Полезные ссылки

- [Google Developer Documentation Style Guide](https://developers.google.com/style)
- [Microsoft Writing Style Guide](https://learn.microsoft.com/en-us/style-guide/welcome/)
- [Write the Docs — Documentation Writing](https://www.writethedocs.org/guide/)
- [Go Code Review Comments](https://go.dev/wiki/CodeReviewComments)

---

## Чекпоинты готовности

- [ ] Перевожу godoc без словаря
- [ ] README-секция на английском звучит нативно
- [ ] Знаю 20+ документационных конструкций
- [ ] Парафразирую чужой текст без копирования
- [ ] Пишу changelog в правильном формате
