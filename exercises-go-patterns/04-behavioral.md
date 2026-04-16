# 04. Поведенческие паттерны

## Цель
Strategy, Observer (через каналы/context), Chain of Responsibility, Command — в контексте Go.

---

## Задания

### Задание 1. Strategy

1. Интерфейс `Hasher` с `Hash([]byte) string`; реализации sha256/blake3 (или заглушки) — выбор на этапе конфигурации.

Стратегия позволяет заменять алгоритм без изменения кода, который его использует. В Go это просто интерфейс + набор реализаций.

```go
// Интерфейс стратегии
type Hasher interface {
    Hash(data []byte) string
    Name() string
}

// Реализация SHA-256
type SHA256Hasher struct{}

func (h SHA256Hasher) Hash(data []byte) string {
    sum := sha256.Sum256(data)
    return hex.EncodeToString(sum[:])
}
func (h SHA256Hasher) Name() string { return "sha256" }

// Реализация BLAKE3 (или заглушка для тестов)
type BLAKE3Hasher struct{}

func (h BLAKE3Hasher) Hash(data []byte) string {
    // ... реальная реализация ...
    return fmt.Sprintf("blake3:%x", data) // упрощённая заглушка
}
func (h BLAKE3Hasher) Name() string { return "blake3" }

// Потребитель зависит от интерфейса, алгоритм — снаружи
type FileIntegrityChecker struct {
    hasher Hasher
}

func NewFileIntegrityChecker(hasher Hasher) *FileIntegrityChecker {
    return &FileIntegrityChecker{hasher: hasher}
}

func (c *FileIntegrityChecker) Verify(data []byte, expected string) bool {
    return c.hasher.Hash(data) == expected
}

// Выбор стратегии по конфигурации:
func newHasher(algorithm string) (Hasher, error) {
    switch algorithm {
    case "sha256":
        return SHA256Hasher{}, nil
    case "blake3":
        return BLAKE3Hasher{}, nil
    default:
        return nil, fmt.Errorf("unknown algorithm: %s", algorithm)
    }
}
```

> 💡 Подсказка: стратегию можно передать и как функцию `type HashFn func([]byte) string` — подходит для простых случаев без состояния. Интерфейс лучше когда стратегия имеет несколько методов или состояние.

---

### Задание 2. Observer / EventBus

1. Реализуй простой `EventBus` с подписчиками `Subscribe(eventType, handler)`; синхронная vs буферизованная доставка — обсуди гонки.

```go
type EventHandler func(ctx context.Context, event Event)

type Event struct {
    Type    string
    Payload any
}

// Потокобезопасный EventBus
type EventBus struct {
    mu       sync.RWMutex
    handlers map[string][]EventHandler
}

func NewEventBus() *EventBus {
    return &EventBus{handlers: make(map[string][]EventHandler)}
}

func (b *EventBus) Subscribe(eventType string, h EventHandler) {
    b.mu.Lock()
    defer b.mu.Unlock()
    b.handlers[eventType] = append(b.handlers[eventType], h)
}

// Синхронная доставка — проще, но блокирует паблишер
func (b *EventBus) Publish(ctx context.Context, event Event) {
    b.mu.RLock()
    handlers := b.handlers[event.Type]
    b.mu.RUnlock()

    for _, h := range handlers {
        h(ctx, event) // вызов под RLock — риск deadlock если handler вызывает Subscribe!
    }
}

// Асинхронная доставка через буферизованный канал
func (b *EventBus) PublishAsync(ctx context.Context, event Event, workerPool chan struct{}) {
    b.mu.RLock()
    handlers := b.handlers[event.Type]
    b.mu.RUnlock()

    for _, h := range handlers {
        h := h
        go func() {
            workerPool <- struct{}{} // ограничиваем concurrency
            defer func() { <-workerPool }()
            h(ctx, event)
        }()
    }
}
```

**Риски гонок**:
- Вызов `Subscribe` внутри `handler` при синхронной доставке → deadlock на мьютексе.
- Паника в одном обработчике не должна убивать другие → оборачивай в `recover`.
- При асинхронной доставке событие должно быть иммутабельным (или глубоко скопированным).

> 💡 Подсказка: для production предпочти готовые решения вроде `watermill` или Kafka вместо самодельного EventBus. Самописный хорош для обучения и in-process коммуникации.

---

### Задание 3. Chain of Responsibility

1. Цепочка валидации HTTP-запроса: auth → rate limit → schema — каждый звено возвращает `next` или ошибку.

В Go это часто реализуется как middleware-цепочка (см. задание 2 из файла 03-structural.md), либо через явную цепочку обработчиков:

```go
type RequestHandler interface {
    Handle(ctx context.Context, req *Request) error
    SetNext(h RequestHandler)
}

type baseHandler struct {
    next RequestHandler
}

func (b *baseHandler) SetNext(h RequestHandler) { b.next = h }

func (b *baseHandler) handleNext(ctx context.Context, req *Request) error {
    if b.next != nil {
        return b.next.Handle(ctx, req)
    }
    return nil
}

type AuthHandler struct {
    baseHandler
    tokenValidator TokenValidator
}

func (h *AuthHandler) Handle(ctx context.Context, req *Request) error {
    if err := h.tokenValidator.Validate(req.Token); err != nil {
        return fmt.Errorf("auth: %w", err)
    }
    return h.handleNext(ctx, req)
}

type RateLimitHandler struct {
    baseHandler
    limiter RateLimiter
}

func (h *RateLimitHandler) Handle(ctx context.Context, req *Request) error {
    if !h.limiter.Allow(req.UserID) {
        return ErrRateLimitExceeded
    }
    return h.handleNext(ctx, req)
}

// Сборка цепочки:
func buildChain(validator TokenValidator, limiter RateLimiter) RequestHandler {
    auth := &AuthHandler{tokenValidator: validator}
    rateLimit := &RateLimitHandler{limiter: limiter}
    auth.SetNext(rateLimit)
    return auth
}
```

---

### Задание 4. Command

1. Паттерн команды для фоновых задач: тип `Job` с `Execute(ctx) error` и очередь в памяти.

Команда инкапсулирует запрос как объект, позволяя ставить в очередь, логировать и отменять операции.

```go
// Интерфейс команды
type Job interface {
    Execute(ctx context.Context) error
    Name() string
}

// Конкретная команда
type SendEmailJob struct {
    To      string
    Subject string
    Body    string
    mailer  Mailer
}

func (j *SendEmailJob) Execute(ctx context.Context) error {
    return j.mailer.Send(ctx, j.To, j.Subject, j.Body)
}
func (j *SendEmailJob) Name() string { return "send_email" }

// Очередь задач
type JobQueue struct {
    jobs    chan Job
    wg      sync.WaitGroup
    workers int
}

func NewJobQueue(workers, bufSize int) *JobQueue {
    q := &JobQueue{
        jobs:    make(chan Job, bufSize),
        workers: workers,
    }
    return q
}

func (q *JobQueue) Start(ctx context.Context, logger *slog.Logger) {
    for i := 0; i < q.workers; i++ {
        q.wg.Add(1)
        go func() {
            defer q.wg.Done()
            for {
                select {
                case job, ok := <-q.jobs:
                    if !ok {
                        return
                    }
                    if err := job.Execute(ctx); err != nil {
                        logger.ErrorContext(ctx, "job failed",
                            "job", job.Name(), "err", err)
                    }
                case <-ctx.Done():
                    return
                }
            }
        }()
    }
}

func (q *JobQueue) Enqueue(job Job) error {
    select {
    case q.jobs <- job:
        return nil
    default:
        return ErrQueueFull
    }
}

func (q *JobQueue) Shutdown() {
    close(q.jobs)
    q.wg.Wait()
}
```

> 💡 Подсказка: команда с очередью позволяет легко добавить retry-логику, приоритеты и observability — просто добавь поля к интерфейсу или декорируй `Job`.

---

### Задание 5. State

1. Конечный автомат заказа: `New → Paid → Shipped → Delivered`; переходы только через методы типа `Order`.

Стейт-машина обеспечивает инварианты переходов: нельзя доставить неоплаченный заказ.

```go
type OrderStatus string

const (
    StatusNew       OrderStatus = "new"
    StatusPaid      OrderStatus = "paid"
    StatusShipped   OrderStatus = "shipped"
    StatusDelivered OrderStatus = "delivered"
    StatusCancelled OrderStatus = "cancelled"
)

// Допустимые переходы
var allowedTransitions = map[OrderStatus][]OrderStatus{
    StatusNew:     {StatusPaid, StatusCancelled},
    StatusPaid:    {StatusShipped, StatusCancelled},
    StatusShipped: {StatusDelivered},
}

type Order struct {
    ID     uuid.UUID
    Status OrderStatus
    events []DomainEvent
}

func (o *Order) transition(target OrderStatus) error {
    allowed, ok := allowedTransitions[o.Status]
    if !ok {
        return fmt.Errorf("no transitions from status %q", o.Status)
    }
    for _, s := range allowed {
        if s == target {
            o.Status = target
            return nil
        }
    }
    return fmt.Errorf("transition %q → %q not allowed", o.Status, target)
}

func (o *Order) Pay() error {
    if err := o.transition(StatusPaid); err != nil {
        return err
    }
    o.events = append(o.events, OrderPaidEvent{OrderID: o.ID})
    return nil
}

func (o *Order) Ship() error {
    return o.transition(StatusShipped)
}

func (o *Order) Deliver() error {
    return o.transition(StatusDelivered)
}

func (o *Order) Cancel() error {
    return o.transition(StatusCancelled)
}
```

> 💡 Подсказка: храни матрицу переходов как `map` — это декларативно, легко тестировать и расширять без правки методов `Order`.

**Антипаттерн**: `if order.Status == "new" || order.Status == "paid" { ... }` разбросано по всему коду — состояние нарушается при добавлении нового статуса.

---

### Задание 6. Template Method (через функции)

1. Алгоритм `Process(ctx, data, hooks)` с колбэками `Validate`, `Save` — вместо наследования.

```go
type ProcessHooks struct {
    Validate func(ctx context.Context, data []byte) error
    Save     func(ctx context.Context, data []byte) error
    OnError  func(ctx context.Context, err error)
}

func Process(ctx context.Context, data []byte, hooks ProcessHooks) error {
    if hooks.Validate != nil {
        if err := hooks.Validate(ctx, data); err != nil {
            if hooks.OnError != nil {
                hooks.OnError(ctx, err)
            }
            return fmt.Errorf("validate: %w", err)
        }
    }

    if hooks.Save != nil {
        if err := hooks.Save(ctx, data); err != nil {
            if hooks.OnError != nil {
                hooks.OnError(ctx, err)
            }
            return fmt.Errorf("save: %w", err)
        }
    }
    return nil
}
```

В Go вместо абстрактных методов — функциональные хуки или интерфейс с несколькими методами. Это даёт ту же расширяемость без иерархии наследования.

---

### Задание 7. Iterator

1. Обход дерева каталогов с `filepath.Walk` vs собственный итератор с каналом — когда канал уместен?

```go
// Итератор через канал — горутина пишет, потребитель читает
func walkFiles(root string) <-chan string {
    ch := make(chan string)
    go func() {
        defer close(ch)
        filepath.Walk(root, func(path string, info fs.FileInfo, err error) error {
            if err != nil || info.IsDir() {
                return nil
            }
            ch <- path
            return nil
        })
    }()
    return ch
}

// Использование — чистый for-range
for path := range walkFiles("/var/log") {
    process(path)
}
```

Канал уместен когда обход дерева — дорогая операция и потребитель должен начать обработку немедленно. Для простых случаев `filepath.Walk` с колбэком — достаточно.

---

### Задание 8. Mediator (минимум)

1. Компоненты чата не знают друг о друге, общаются через `Room` — избегай глобального состояния.

```go
type Room struct {
    mu      sync.Mutex
    members map[string]chan Message
}

func (r *Room) Join(name string) <-chan Message {
    ch := make(chan Message, 16)
    r.mu.Lock()
    r.members[name] = ch
    r.mu.Unlock()
    return ch
}

func (r *Room) Send(from, text string) {
    msg := Message{From: from, Text: text}
    r.mu.Lock()
    members := make(map[string]chan Message, len(r.members))
    for k, v := range r.members {
        members[k] = v
    }
    r.mu.Unlock()

    for name, ch := range members {
        if name == from {
            continue
        }
        select {
        case ch <- msg:
        default: // не блокируем если буфер получателя полон
        }
    }
}
```

---

### Задание 9. Практика

1. Смоделируй отмену через `context.Context` во всех перечисленных паттернах.

Во всех паттернах выше `context.Context` передаётся первым аргументом. Правила:
- Проверяй `ctx.Err()` перед долгой операцией.
- Пробрасывай контекст в вложенные вызовы.
- В цикле обработки: `select { case <-ctx.Done(): return ctx.Err() ... }`.
- В `EventBus.PublishAsync` — передавай контекст в горутину, не замыкай его.

---

### Задание 10. Сводка

1. Таблица: паттерн → типичная реализация в Go (struct + interface + func).

| Паттерн | Go-идиома |
|---|---|
| Strategy | `interface{ Do() }` + конструктор принимает интерфейс |
| Observer | `EventBus` со `map[string][]func` + `sync.RWMutex` |
| Chain of Responsibility | Цепочка middleware `func(Handler) Handler` |
| Command | `interface{ Execute(ctx) error }` + канал/очередь |
| State | `map[Status][]Status` + методы-переходы на агрегате |
| Template Method | Структура с функциональными хуками `ProcessHooks` |
| Iterator | Канал + горутина с `defer close(ch)` |
| Mediator | Структура-комната с `map` подписчиков |

---

## Полезные ссылки

- [Behavioral Patterns in Go — Refactoring Guru](https://refactoring.guru/design-patterns/go)
- [State Machine in Go — блог статья](https://venilnoronha.io/a-simple-state-machine-framework-in-go)
- [Go Concurrency Patterns — Rob Pike talk](https://go.dev/talks/2012/concurrency.slide)
- [Watermill — event-driven architecture library](https://github.com/ThreeDotsLabs/watermill)
- [Context — официальная документация](https://pkg.go.dev/context)

---

## Чекпоинты готовности

- [ ] Применяю Strategy и Chain для расширяемости
- [ ] Понимаю риски Observer в многопоточности
- [ ] Реализую Command для задач и очередей
- [ ] Моделирую State machine для доменных сущностей
- [ ] Использую context для отмены
