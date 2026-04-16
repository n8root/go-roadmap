# 03. Структурные паттерны

## Цель
Adapter, Decorator, Facade, Proxy — с идиоматичным Go и минимальными интерфейсами.

---

## Задания

### Задание 1. Adapter

1. Оберни сторонний API с `Post(ctx, body)` в ваш интерфейс `Notifier` с методом `Send(ctx, msg string)`.

Адаптер позволяет использовать несовместимый интерфейс стороннего пакета, не изменяя его код. В Go это просто структура-обёртка.

```go
// Наш интерфейс в домене приложения
type Notifier interface {
    Send(ctx context.Context, msg string) error
}

// Сторонний SDK, который мы не контролируем
type SlackClient struct{ token string }

func (c *SlackClient) Post(ctx context.Context, channel, body string) error {
    // ... вызов Slack API ...
    return nil
}

// Адаптер: оборачивает SlackClient и реализует Notifier
type SlackNotifierAdapter struct {
    client  *SlackClient
    channel string
}

func NewSlackNotifier(token, channel string) Notifier {
    return &SlackNotifierAdapter{
        client:  &SlackClient{token: token},
        channel: channel,
    }
}

func (a *SlackNotifierAdapter) Send(ctx context.Context, msg string) error {
    return a.client.Post(ctx, a.channel, msg)
}

// В коде приложения — зависимость только от интерфейса Notifier, не от Slack SDK
type AlertService struct {
    notifier Notifier
}
```

> 💡 Подсказка: адаптер особенно полезен при смене внешней библиотеки — меняешь только адаптер, код приложения не трогаешь.

**Антипаттерн**: прямой импорт стороннего SDK в бизнес-логику. При смене SDK придётся переписывать весь слой.

---

### Задание 2. Decorator / Middleware

1. Реализуй цепочку middleware для `http.Handler`: логирование → метрики → основной handler.

В Go тип `func(http.Handler) http.Handler` — это идиоматичный декоратор для HTTP:

```go
// Каждый middleware принимает следующий Handler и возвращает обёрнутый Handler
type Middleware func(http.Handler) http.Handler

// Logging middleware
func WithLogging(logger *slog.Logger) Middleware {
    return func(next http.Handler) http.Handler {
        return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
            start := time.Now()
            logger.InfoContext(r.Context(), "request started",
                "method", r.Method,
                "path", r.URL.Path,
            )
            next.ServeHTTP(w, r)
            logger.InfoContext(r.Context(), "request finished",
                "duration", time.Since(start),
            )
        })
    }
}

// Metrics middleware
func WithMetrics(recorder MetricsRecorder) Middleware {
    return func(next http.Handler) http.Handler {
        return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
            rw := newResponseWriter(w)
            next.ServeHTTP(rw, r)
            recorder.RecordRequest(r.Method, r.URL.Path, rw.status)
        })
    }
}

// Composing middleware chain (применяется справа налево)
func Chain(h http.Handler, middlewares ...Middleware) http.Handler {
    for i := len(middlewares) - 1; i >= 0; i-- {
        h = middlewares[i](h)
    }
    return h
}

// Использование:
mux := http.NewServeMux()
mux.HandleFunc("/orders", ordersHandler)

handler := Chain(mux,
    WithLogging(logger),
    WithMetrics(metrics),
    WithAuth(tokenValidator),
)
http.ListenAndServe(":8080", handler)
```

> 💡 Подсказка: порядок применения middleware важен. Логирование обычно первое (внешнее), аутентификация — перед бизнес-логикой. Рисуй стрелки запроса сквозь цепочку перед написанием кода.

---

### Задание 3. Facade

1. Создай фасад `Payments` над тремя пакетами: fraud check, ledger, notifications — один метод `Charge`.

Фасад скрывает сложность подсистем, предоставляя простой API. Это не «god object» — фасад не содержит логики, только оркестрирует.

```go
// payments/facade.go
type PaymentsFacade struct {
    fraud         FraudChecker
    ledger        LedgerService
    notifications Notifier
}

func NewPaymentsFacade(f FraudChecker, l LedgerService, n Notifier) *PaymentsFacade {
    return &PaymentsFacade{fraud: f, ledger: l, notifications: n}
}

// Charge — единая точка входа для клиентов
func (p *PaymentsFacade) Charge(ctx context.Context, req ChargeRequest) (*ChargeResult, error) {
    if err := p.fraud.Check(ctx, req.UserID, req.Amount); err != nil {
        return nil, fmt.Errorf("fraud check: %w", err)
    }

    entry, err := p.ledger.Debit(ctx, req.AccountID, req.Amount)
    if err != nil {
        return nil, fmt.Errorf("ledger: %w", err)
    }

    _ = p.notifications.Send(ctx, fmt.Sprintf("Charged %d", req.Amount))

    return &ChargeResult{EntryID: entry.ID}, nil
}
```

---

### Задание 4. Proxy (lazy / caching)

1. `CachedRepository` декорирует `Repository` и кэширует `Get` в `sync.Map` или внешнем кэше с TTL.

Proxy реализует тот же интерфейс, что и оригинал, добавляя поведение без изменения клиентского кода:

```go
// domain/order_repo.go
type OrderRepository interface {
    FindByID(ctx context.Context, id uuid.UUID) (*Order, error)
    Save(ctx context.Context, order *Order) error
}

// infra/cache/cached_order_repo.go
type cachedOrderEntry struct {
    order     *Order
    expiresAt time.Time
}

type CachedOrderRepository struct {
    inner OrderRepository
    cache sync.Map
    ttl   time.Duration
}

func NewCachedOrderRepository(inner OrderRepository, ttl time.Duration) OrderRepository {
    return &CachedOrderRepository{inner: inner, ttl: ttl}
}

func (r *CachedOrderRepository) FindByID(ctx context.Context, id uuid.UUID) (*Order, error) {
    if v, ok := r.cache.Load(id); ok {
        entry := v.(cachedOrderEntry)
        if time.Now().Before(entry.expiresAt) {
            return entry.order, nil // cache hit
        }
        r.cache.Delete(id) // evict expired
    }

    order, err := r.inner.FindByID(ctx, id) // cache miss — делегируем
    if err != nil {
        return nil, err
    }
    r.cache.Store(id, cachedOrderEntry{order: order, expiresAt: time.Now().Add(r.ttl)})
    return order, nil
}

func (r *CachedOrderRepository) Save(ctx context.Context, order *Order) error {
    r.cache.Delete(order.ID) // инвалидация при записи
    return r.inner.Save(ctx, order)
}
```

> 💡 Подсказка: `sync.Map` подходит для кэша с редкими записями и частыми чтениями. При высоком contention рассмотри `map` + `sync.RWMutex` или внешний Redis.

**Антипаттерн**: кэш без инвалидации при записи — данные устаревают, появляются трудновоспроизводимые баги.

---

### Задание 5. Composite (опционально)

1. Дерево правил `Rule` с `Eval() bool` — листья и группы AND/OR.

```go
type Rule interface {
    Eval(ctx context.Context) bool
}

type AndRule struct{ rules []Rule }

func (r AndRule) Eval(ctx context.Context) bool {
    for _, rule := range r.rules {
        if !rule.Eval(ctx) {
            return false
        }
    }
    return true
}

type OrRule struct{ rules []Rule }

func (r OrRule) Eval(ctx context.Context) bool {
    for _, rule := range r.rules {
        if rule.Eval(ctx) {
            return true
        }
    }
    return false
}

// Листовое правило
type AgeRule struct{ minAge int }

func (r AgeRule) Eval(ctx context.Context) bool {
    user := UserFromContext(ctx)
    return user.Age >= r.minAge
}
```

---

### Задание 6. Bridge

1. Отдели абстракцию `Renderer` от платформы: `PDFRenderer`, `HTMLRenderer` для одних и тех же `Document` данных.

Bridge позволяет менять реализацию рендеринга независимо от структуры документа:

```go
type DocumentRenderer interface {
    RenderTitle(text string) string
    RenderParagraph(text string) string
}

type HTMLRenderer struct{}

func (r HTMLRenderer) RenderTitle(text string) string {
    return fmt.Sprintf("<h1>%s</h1>", html.EscapeString(text))
}
func (r HTMLRenderer) RenderParagraph(text string) string {
    return fmt.Sprintf("<p>%s</p>", html.EscapeString(text))
}

type Document struct {
    renderer DocumentRenderer
}

func (d *Document) Render(title, body string) string {
    return d.renderer.RenderTitle(title) + "\n" + d.renderer.RenderParagraph(body)
}
```

---

### Задание 7. Практика

1. Рефакторинг: убери ветвления `switch` по типам через таблицу интерфейсов или registry.

```go
// Антипаттерн: switch по строке в каждом методе
func formatEvent(kind string, data any) string {
    switch kind {
    case "order_placed":
        // ...
    case "payment_failed":
        // ...
    }
    return ""
}

// Лучше: registry
type EventFormatter interface {
    Format(data any) string
}

var formatters = map[string]EventFormatter{
    "order_placed":   OrderPlacedFormatter{},
    "payment_failed": PaymentFailedFormatter{},
}

func formatEvent(kind string, data any) (string, error) {
    f, ok := formatters[kind]
    if !ok {
        return "", fmt.Errorf("unknown event kind: %s", kind)
    }
    return f.Format(data), nil
}
```

---

### Задание 8. Минимальные интерфейсы

1. Где декоратору достаточно `io.Reader`, а где нужен собственный интерфейс?

Используй стандартные интерфейсы (`io.Reader`, `io.Writer`, `io.Closer`) когда операция — потоковая обработка байт. Вводи собственный интерфейс когда нужна семантика домена: `OrderRepository` несёт больше смысла, чем `interface { Read([]byte) (int, error) }`.

> 💡 Подсказка: если обнаруживаешь себя конвертирующим доменный объект в `[]byte` только ради `io.Reader` — пора вводить собственный интерфейс.

---

### Задание 9. Тесты

1. Напиши тесты декоратора с подменой внутреннего интерфейса.

```go
type stubOrderRepo struct {
    orders map[uuid.UUID]*Order
    calls  int
}

func (s *stubOrderRepo) FindByID(_ context.Context, id uuid.UUID) (*Order, error) {
    s.calls++
    o, ok := s.orders[id]
    if !ok {
        return nil, ErrNotFound
    }
    return o, nil
}

func TestCachedRepo_SecondCallUsesCache(t *testing.T) {
    stub := &stubOrderRepo{orders: map[uuid.UUID]*Order{testID: testOrder}}
    repo := NewCachedOrderRepository(stub, time.Minute)

    _, _ = repo.FindByID(ctx, testID)
    _, _ = repo.FindByID(ctx, testID)

    assert.Equal(t, 1, stub.calls, "second call should hit cache")
}
```

---

### Задание 10. Сводка

1. Когда Decorator предпочтительнее встраивания структуры?

Декоратор (через интерфейс) лучше встраивания когда:
- нужно добавить поведение к чужому типу без доступа к его коду;
- один и тот же декоратор должен работать с несколькими реализациями интерфейса;
- цепочка декораторов собирается в runtime (например, по конфигурации).

Встраивание структуры удобно когда ты контролируешь оба типа и хочешь переиспользовать методы без добавления нового поведения.

---

## Полезные ссылки

- [Go Middleware Patterns — justforfunc](https://www.youtube.com/watch?v=xyDkyFjzFVc)
- [Structural Patterns in Go — Refactoring Guru](https://refactoring.guru/design-patterns/go)
- [Effective Go — Embedding](https://go.dev/doc/effective_go#embedding)
- [Alice — middleware chaining library](https://github.com/justinas/alice)
- [Proxy Pattern with sync.Map](https://pkg.go.dev/sync#Map)

---

## Чекпоинты готовности

- [ ] Реализую Adapter для чужих API
- [ ] Строю цепочки middleware / декораторов
- [ ] Использую Facade для упрощения подсистем
- [ ] Понимаю Proxy для кэша и ленивой загрузки
- [ ] Различаю паттерны и простую композицию
