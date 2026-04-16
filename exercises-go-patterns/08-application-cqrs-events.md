# 08. Слой приложения, CQRS-light, события

## Цель
Отделить use case (application service) от HTTP-обработчиков; освоить лёгкое разделение команд и запросов; исходящие интеграции через события.

---

## Задания

### Задание 1. Application service

1. Реализуй `PlaceOrderHandler` с методом `Handle(ctx, cmd PlaceOrderCommand) error` — оркестрация репозиториев и домена, без SQL в handler.

Application service — тонкий слой оркестрации. Не содержит бизнес-логику — она в домене. Не знает про HTTP — это слой транспорта.

```go
// application/place_order.go

// Команда — иммутабельный DTO с данными для use case
type PlaceOrderCommand struct {
    UserID    uuid.UUID
    Items     []PlaceOrderItem
    PaymentToken string
}

type PlaceOrderItem struct {
    ProductID uuid.UUID
    Quantity  int
}

// Результат — опционально, если нужен ID созданного объекта
type PlaceOrderResult struct {
    OrderID uuid.UUID
}

// Handler интерфейс — позволяет мокировать в тестах транспортного слоя
type PlaceOrderHandler interface {
    Handle(ctx context.Context, cmd PlaceOrderCommand) (PlaceOrderResult, error)
}

// Реализация handler
type placeOrderHandler struct {
    orders    domain.OrderRepository
    products  domain.ProductRepository
    payments  domain.PaymentProcessor
    events    domain.EventPublisher
    unitOfWork UnitOfWork
}

func NewPlaceOrderHandler(
    orders domain.OrderRepository,
    products domain.ProductRepository,
    payments domain.PaymentProcessor,
    events domain.EventPublisher,
    uow UnitOfWork,
) PlaceOrderHandler {
    return &placeOrderHandler{
        orders: orders, products: products,
        payments: payments, events: events,
        unitOfWork: uow,
    }
}

func (h *placeOrderHandler) Handle(ctx context.Context, cmd PlaceOrderCommand) (PlaceOrderResult, error) {
    // 1. Создаём агрегат через фабрику
    order, err := domain.NewOrder(cmd.UserID)
    if err != nil {
        return PlaceOrderResult{}, fmt.Errorf("create order: %w", err)
    }

    // 2. Обогащаем данными из репозитория
    for _, item := range cmd.Items {
        product, err := h.products.FindByID(ctx, item.ProductID)
        if err != nil {
            return PlaceOrderResult{}, fmt.Errorf("find product %s: %w", item.ProductID, err)
        }
        if err := order.AddLine(product.ID(), item.Quantity, product.Price()); err != nil {
            return PlaceOrderResult{}, err
        }
    }

    // 3. Вызываем доменный метод с бизнес-логикой
    if err := order.Place(); err != nil {
        return PlaceOrderResult{}, err
    }

    // 4. Транзакционно сохраняем и публикуем события
    err = h.unitOfWork.WithinTx(ctx, func(ctx context.Context) error {
        if err := h.orders.Save(ctx, order); err != nil {
            return fmt.Errorf("save order: %w", err)
        }
        for _, event := range order.PopEvents() {
            if err := h.events.Publish(ctx, event); err != nil {
                return fmt.Errorf("publish event: %w", err)
            }
        }
        return nil
    })
    if err != nil {
        return PlaceOrderResult{}, err
    }

    return PlaceOrderResult{OrderID: uuid.UUID(order.ID())}, nil
}
```

> 💡 Подсказка: application service не должен содержать `if/else` бизнес-логики — только оркестрацию. Если видишь `if order.Total() > 10000 { ... }` в handler'е — это в домен.

---

### Задание 2. Команды и запросы

1. Раздели структуры `CreateXCommand` и `GetXQuery` — разные DTO для write/read.

```go
// application/commands/place_order.go — команда (изменяет состояние)
type PlaceOrderCommand struct {
    UserID       uuid.UUID
    Items        []OrderItemDTO
    PaymentToken string
}

// application/commands/cancel_order.go
type CancelOrderCommand struct {
    OrderID uuid.UUID
    Reason  string
}

// application/queries/get_order.go — запрос (только чтение, без побочных эффектов)
type GetOrderQuery struct {
    OrderID uuid.UUID
    UserID  uuid.UUID // для проверки доступа
}

// Результат запроса — может быть денормализован для UI
type OrderView struct {
    ID          uuid.UUID
    Status      string
    TotalAmount int64
    Currency    string
    Lines       []OrderLineView
    CreatedAt   time.Time
}

type OrderLineView struct {
    ProductName string
    Quantity    int
    UnitPrice   int64
    Total       int64
}

// Handler запроса — может использовать оптимизированный SQL, не доменную модель
type GetOrderHandler interface {
    Handle(ctx context.Context, q GetOrderQuery) (*OrderView, error)
}
```

---

### Задание 3. CQRS-light

1. Для чтения используй оптимизированный SQL/проекцию, для записи — доменную модель; объясни, когда один `Order` struct на всё достаточен.

```go
// Чтение — прямой SQL с JOIN, возвращает OrderView (не доменный Order)
type getOrderHandler struct {
    db *sqlx.DB
}

func (h *getOrderHandler) Handle(ctx context.Context, q GetOrderQuery) (*OrderView, error) {
    // Денормализованный запрос для UI — без загрузки всего агрегата
    var view OrderView
    err := h.db.GetContext(ctx, &view, `
        SELECT
            o.id, o.status, o.created_at,
            SUM(ol.quantity * ol.unit_price) AS total_amount,
            o.currency
        FROM orders o
        JOIN order_lines ol ON ol.order_id = o.id
        WHERE o.id = $1 AND o.user_id = $2
        GROUP BY o.id
    `, q.OrderID, q.UserID)
    if err != nil {
        return nil, err
    }
    // lines загружаем отдельным запросом или подзапросом
    return &view, nil
}
```

**Когда один `Order` struct на всё достаточен**:
- Команда маленькая (< 3 человек), скорость разработки важнее архитектуры.
- Нагрузка на чтение/запись примерно одинакова, нет сложных аналитических запросов.
- Модель чтения и записи совпадают по структуре.

---

### Задание 4. Транзакции / Unit of Work

1. Оформи `UnitOfWork` интерфейс с `WithinTx(ctx, fn func(ctx) error)` на уровне application.

Unit of Work оборачивает несколько операций в одну транзакцию, скрывая детали транзакций от application service:

```go
// application/unit_of_work.go
type UnitOfWork interface {
    // WithinTx выполняет fn в рамках одной транзакции.
    // При ошибке транзакция откатывается.
    WithinTx(ctx context.Context, fn func(ctx context.Context) error) error
}

// infra/postgres/unit_of_work.go
type pgUnitOfWork struct {
    db *sql.DB
}

func NewUnitOfWork(db *sql.DB) UnitOfWork {
    return &pgUnitOfWork{db: db}
}

// txKey — ключ для передачи транзакции через context
type txKey struct{}

func (u *pgUnitOfWork) WithinTx(ctx context.Context, fn func(context.Context) error) error {
    tx, err := u.db.BeginTx(ctx, nil)
    if err != nil {
        return fmt.Errorf("begin tx: %w", err)
    }

    // Передаём транзакцию через context — репозитории извлекают её
    txCtx := context.WithValue(ctx, txKey{}, tx)

    if err := fn(txCtx); err != nil {
        _ = tx.Rollback()
        return err
    }

    if err := tx.Commit(); err != nil {
        return fmt.Errorf("commit tx: %w", err)
    }
    return nil
}

// Репозиторий извлекает транзакцию из контекста, если она есть
func txFromCtx(ctx context.Context, db *sql.DB) interface {
    QueryRowContext(ctx context.Context, query string, args ...any) *sql.Row
    ExecContext(ctx context.Context, query string, args ...any) (sql.Result, error)
} {
    if tx, ok := ctx.Value(txKey{}).(*sql.Tx); ok {
        return tx
    }
    return db
}
```

> 💡 Подсказка: не используй `UnitOfWork` для каждой операции — только когда нужна атомарность нескольких записей. Чрезмерное использование UoW усложняет код.

---

### Задание 5. Идемпотентность

1. Обработка повторной доставки события: ключ идемпотентности в БД.

```go
// Таблица для хранения обработанных событий
// CREATE TABLE processed_events (
//     idempotency_key TEXT PRIMARY KEY,
//     processed_at    TIMESTAMPTZ NOT NULL DEFAULT NOW()
// );

type idempotentHandler struct {
    inner  EventHandler
    db     *sql.DB
}

func (h *idempotentHandler) Handle(ctx context.Context, event IncomingEvent) error {
    key := event.IdempotencyKey() // например, "kafka:topic:partition:offset"

    // Проверяем — уже обрабатывали?
    var count int
    err := h.db.QueryRowContext(ctx,
        `SELECT COUNT(*) FROM processed_events WHERE idempotency_key = $1`, key,
    ).Scan(&count)
    if err != nil {
        return fmt.Errorf("check idempotency: %w", err)
    }
    if count > 0 {
        return nil // уже обработано, пропускаем
    }

    // Обрабатываем в транзакции вместе с записью ключа
    tx, _ := h.db.BeginTx(ctx, nil)
    defer tx.Rollback()

    if err := h.inner.Handle(ctx, event); err != nil {
        return err
    }

    _, err = tx.ExecContext(ctx,
        `INSERT INTO processed_events (idempotency_key) VALUES ($1)`, key,
    )
    if err != nil {
        return fmt.Errorf("mark processed: %w", err)
    }
    return tx.Commit()
}
```

---

### Задание 6. Outbox (концепция)

1. Опиши паттерн transactional outbox для надёжной публикации в Kafka — зачем таблица outbox?

**Проблема**: при сохранении заказа в БД и одновременной публикации в Kafka — если Kafka недоступна, заказ сохранён, но событие потеряно. Транзакция между БД и Kafka невозможна.

**Решение — Transactional Outbox**:

```sql
-- Схема таблицы outbox (пример для PostgreSQL)
CREATE TABLE outbox_events (
    id            UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    event_type    TEXT NOT NULL,
    payload       JSONB NOT NULL,
    created_at    TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    published_at  TIMESTAMPTZ,               -- NULL = ещё не опубликовано
    retry_count   INT NOT NULL DEFAULT 0,
    error_msg     TEXT
);

CREATE INDEX idx_outbox_unpublished ON outbox_events (created_at)
    WHERE published_at IS NULL;
```

```go
// application/place_order.go — в той же транзакции что и Save(order)
func (h *placeOrderHandler) Handle(ctx context.Context, cmd PlaceOrderCommand) (PlaceOrderResult, error) {
    return PlaceOrderResult{}, h.unitOfWork.WithinTx(ctx, func(ctx context.Context) error {
        // 1. Сохраняем агрегат
        if err := h.orders.Save(ctx, order); err != nil {
            return err
        }
        // 2. В той же транзакции пишем событие в outbox (не в Kafka!)
        for _, event := range order.PopEvents() {
            if err := h.outbox.Store(ctx, event); err != nil {
                return fmt.Errorf("store outbox event: %w", err)
            }
        }
        return nil
        // Если транзакция зафиксирована — и заказ, и событие в outbox атомарно
    })
    // Отдельный процесс (relay) периодически читает outbox и публикует в Kafka
}
```

**Relay-процесс** читает неопубликованные события и публикует в Kafka, помечая `published_at`. При сбое Kafka — событие остаётся в outbox и будет опубликовано при следующей попытке.

> 💡 Подсказка: outbox гарантирует «at-least-once» доставку. Потребитель должен быть идемпотентным (см. задание 5).

---

### Задание 7. Слой транспорта

1. HTTP-адаптер вызывает application service; маппинг DTO ↔ домен в одном месте.

```go
// transport/http/place_order_handler.go
type placeOrderHTTPHandler struct {
    handler application.PlaceOrderHandler
}

// Transport DTO — отличается от application Command (например, userID берётся из JWT)
type placeOrderRequest struct {
    Items []struct {
        ProductID string `json:"product_id" validate:"required,uuid"`
        Quantity  int    `json:"quantity"   validate:"required,min=1"`
    } `json:"items" validate:"required,min=1"`
    PaymentToken string `json:"payment_token" validate:"required"`
}

type placeOrderResponse struct {
    OrderID string `json:"order_id"`
}

func (h *placeOrderHTTPHandler) ServeHTTP(w http.ResponseWriter, r *http.Request) {
    // 1. Парсим и валидируем transport DTO
    var req placeOrderRequest
    if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
        writeError(w, http.StatusBadRequest, "invalid request body")
        return
    }
    if err := validate.Struct(req); err != nil {
        writeError(w, http.StatusUnprocessableEntity, err.Error())
        return
    }

    // 2. Маппинг transport DTO → application Command (единственное место!)
    userID := userIDFromContext(r.Context()) // из JWT middleware
    cmd := application.PlaceOrderCommand{
        UserID:       userID,
        PaymentToken: req.PaymentToken,
        Items:        make([]application.PlaceOrderItem, len(req.Items)),
    }
    for i, item := range req.Items {
        cmd.Items[i] = application.PlaceOrderItem{
            ProductID: uuid.MustParse(item.ProductID),
            Quantity:  item.Quantity,
        }
    }

    // 3. Вызываем use case
    result, err := h.handler.Handle(r.Context(), cmd)
    if err != nil {
        handleAppError(w, err) // маппинг ошибок домена → HTTP статусы
        return
    }

    // 4. Маппинг результата → transport DTO
    writeJSON(w, http.StatusCreated, placeOrderResponse{
        OrderID: result.OrderID.String(),
    })
}

// Маппинг доменных ошибок в HTTP статусы — в одном месте
func handleAppError(w http.ResponseWriter, err error) {
    switch {
    case errors.Is(err, domain.ErrOrderNotFound):
        writeError(w, http.StatusNotFound, "order not found")
    case errors.Is(err, domain.ErrInsufficientStock):
        writeError(w, http.StatusConflict, "insufficient stock")
    case errors.Is(err, domain.ErrPaymentFailed):
        writeError(w, http.StatusPaymentRequired, "payment failed")
    default:
        writeError(w, http.StatusInternalServerError, "internal error")
    }
}
```

---

### Задание 8. Валидация

1. Граничная валидация (формат JSON) в transport; бизнес-валидация в домене — пример разделения.

```
Transport (HTTP handler):
  - JSON парсится корректно?
  - Обязательные поля присутствуют?
  - Форматы валидны (UUID, email, непустая строка)?
  - Числа в допустимых диапазонах (quantity > 0)?

Domain (агрегат/фабрика):
  - Можно ли добавить эту позицию в заказ (лимит позиций)?
  - Соответствует ли сумма бизнес-правилам (минимальная сумма заказа)?
  - Допустим ли переход статуса?
  - Валюты совпадают?

НЕ смешивать: transport не знает про лимит позиций, домен не знает про UUID-формат.
```

---

### Задание 9. Практика

1. Напиши интеграционный тест: HTTP → app service → in-memory repo.

```go
func TestPlaceOrderEndpoint_Success(t *testing.T) {
    // Собираем слои вручную — без реальной БД
    orderRepo := inmemory.NewOrderRepository()
    productRepo := inmemory.NewProductRepository()
    productRepo.Add(testProduct) // подготовка данных

    handler := application.NewPlaceOrderHandler(
        orderRepo,
        productRepo,
        &stubPaymentProcessor{},
        &stubEventPublisher{},
        &noopUnitOfWork{},
    )

    httpHandler := transport.NewPlaceOrderHTTPHandler(handler)
    srv := httptest.NewServer(withAuth(httpHandler, testUserID))
    defer srv.Close()

    body := `{"items":[{"product_id":"` + testProduct.ID().String() + `","quantity":2}],"payment_token":"tok_test"}`
    resp, err := srv.Client().Post(srv.URL+"/orders", "application/json", strings.NewReader(body))
    require.NoError(t, err)
    defer resp.Body.Close()

    assert.Equal(t, http.StatusCreated, resp.StatusCode)

    var result struct{ OrderID string `json:"order_id"` }
    require.NoError(t, json.NewDecoder(resp.Body).Decode(&result))
    assert.NotEmpty(t, result.OrderID)

    // Проверяем что заказ реально сохранился
    savedOrder, err := orderRepo.FindByID(context.Background(), uuid.MustParse(result.OrderID))
    require.NoError(t, err)
    assert.Equal(t, domain.StatusPaid, savedOrder.Status())
}
```

---

### Задание 10. Сводка

1. Схема слоёв: transport → application → domain ← infrastructure.

```
┌─────────────────────────────────────────────────────────────┐
│  Transport (HTTP / gRPC / CLI)                               │
│  • Парсит запрос, маппит DTO → Command/Query                │
│  • Вызывает Handler из application                          │
│  • Маппит ошибки домена в HTTP-коды                         │
└────────────────────────┬────────────────────────────────────┘
                         │ вызывает
┌────────────────────────▼────────────────────────────────────┐
│  Application (Use Cases)                                     │
│  • PlaceOrderHandler, CancelOrderHandler                    │
│  • Оркестрирует репозитории и доменные сервисы              │
│  • Управляет транзакциями через UnitOfWork                  │
│  • Публикует доменные события                               │
└──────────┬─────────────────────────────────────┬────────────┘
           │ вызывает                             │ использует интерфейсы
┌──────────▼──────────┐               ┌───────────▼────────────┐
│  Domain              │               │  Infrastructure         │
│  • Order, User       │◄──реализует──│  • postgres.OrderRepo   │
│  • Money, OrderLine  │  интерфейсы  │  • kafka.EventPublisher │
│  • OrderRepository   │  из домена   │  • stripe.Processor     │
│  • PaymentProcessor  │               │                         │
└─────────────────────┘               └────────────────────────┘

Правило: стрелки зависимостей ВСЕГДА направлены к Domain.
Infrastructure импортирует Domain, Domain НЕ импортирует Infrastructure.
```

---

## Полезные ссылки

- [Three Dots Labs — CQRS в Go](https://threedots.tech/post/introducing-clean-architecture/)
- [Wild Workouts — полный пример DDD+CQRS на Go](https://github.com/ThreeDotsLabs/wild-workouts-go-ddd-example)
- [Transactional Outbox Pattern — Microservices.io](https://microservices.io/patterns/data/transactional-outbox.html)
- [Unit of Work — Martin Fowler](https://martinfowler.com/eaaCatalog/unitOfWork.html)
- [CQRS Journey — Microsoft](https://learn.microsoft.com/en-us/previous-versions/msp-n-p/jj554200(v=pandp.10))

---

## Чекпоинты готовности

- [ ] Разделяю handlers и use cases
- [ ] Понимаю лёгкий CQRS и проекции
- [ ] Знаю Unit of Work и границы транзакций
- [ ] Понимаю идемпотентность и outbox концептуально
- [ ] Чётко маплю transport DTO на домен
