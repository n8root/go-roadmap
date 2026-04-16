# 07. DDD: тактические паттерны в Go

## Цель
Моделировать Entity, Value Object, Aggregate, Domain Events, Repository — без привязки к ORM, с явными инвариантами.

---

## Задания

### Задание 1. Value Object

1. Реализуй тип `Money` с валютой и суммой в копейках; запрети некорректные операции (разные валюты) — методы, не сеттеры.

Value Object — иммутабелен, идентифицируется по значению (не по ID), содержит логику валидации:

```go
// domain/money.go
package domain

import "errors"

var (
    ErrCurrencyMismatch = errors.New("currency mismatch")
    ErrNegativeAmount   = errors.New("amount must not be negative")
)

// Money — Value Object: нет сеттеров, все операции возвращают новый объект
type Money struct {
    amount   int64  // в минимальных единицах (копейках, центах)
    currency string // ISO 4217: "RUB", "USD"
}

func NewMoney(amount int64, currency string) (Money, error) {
    if amount < 0 {
        return Money{}, ErrNegativeAmount
    }
    if currency == "" {
        return Money{}, errors.New("currency must not be empty")
    }
    return Money{amount: amount, currency: currency}, nil
}

// MustMoney — для тестов и констант (паникует при ошибке)
func MustMoney(amount int64, currency string) Money {
    m, err := NewMoney(amount, currency)
    if err != nil {
        panic(err)
    }
    return m
}

func (m Money) Amount() int64    { return m.amount }
func (m Money) Currency() string { return m.currency }

// Add возвращает новый объект — иммутабельность
func (m Money) Add(other Money) (Money, error) {
    if m.currency != other.currency {
        return Money{}, ErrCurrencyMismatch
    }
    return Money{amount: m.amount + other.amount, currency: m.currency}, nil
}

func (m Money) Multiply(factor int64) Money {
    return Money{amount: m.amount * factor, currency: m.currency}
}

func (m Money) Equals(other Money) bool {
    return m.amount == other.amount && m.currency == other.currency
}

func (m Money) IsZero() bool { return m.amount == 0 }

func (m Money) String() string {
    return fmt.Sprintf("%d %s", m.amount, m.currency)
}
```

> 💡 Подсказка: используй `int64` в минимальных единицах (копейки/центы), а не `float64` — плавающая точка вызывает ошибки округления в финансовых вычислениях.

**Антипаттерн**: `type Money struct { Amount float64; Currency string }` с публичными полями и без валидации — любой код может сломать инвариант.

---

### Задание 2. Entity

1. `User` с идентификатором и изменяемым email; `Equals` по ID.

Entity идентифицируется по ID, может изменять состояние, но через контролируемые методы:

```go
// domain/user.go
type UserID uuid.UUID

type User struct {
    id    UserID
    email Email  // Value Object
    name  string
    role  UserRole
}

func NewUser(id UserID, email Email, name string) (*User, error) {
    if name == "" {
        return nil, errors.New("name must not be empty")
    }
    return &User{
        id:    id,
        email: email,
        name:  name,
        role:  RoleUser,
    }, nil
}

func (u *User) ID() UserID   { return u.id }
func (u *User) Email() Email  { return u.email }
func (u *User) Name() string  { return u.name }

// Изменение через метод — можно добавить валидацию и событие
func (u *User) ChangeEmail(email Email) {
    u.email = email
}

// Equals по ID — не по значению полей
func (u *User) Equals(other *User) bool {
    return u.id == other.id
}
```

---

### Задание 3. Aggregate root

1. `Order` — корень: `OrderLine` добавляется только методами `Order`, инвариант «не больше N позиций».

Aggregate — граница транзакционной согласованности. Все изменения через корень:

```go
// domain/order.go
const maxOrderLines = 50

type OrderID uuid.UUID

type OrderLine struct {
    productID  uuid.UUID
    quantity   int
    unitPrice  Money
}

func (l OrderLine) Total() Money {
    return l.unitPrice.Multiply(int64(l.quantity))
}

type Order struct {
    id      OrderID
    userID  uuid.UUID
    lines   []OrderLine
    status  OrderStatus
    events  []DomainEvent // накапливаем события до публикации
}

func NewOrder(id OrderID, userID uuid.UUID) *Order {
    return &Order{
        id:     id,
        userID: userID,
        status: StatusNew,
    }
}

// AddLine — единственный способ добавить позицию, инварианты проверяются здесь
func (o *Order) AddLine(productID uuid.UUID, qty int, price Money) error {
    if o.status != StatusNew {
        return fmt.Errorf("cannot modify order in status %q", o.status)
    }
    if qty <= 0 {
        return errors.New("quantity must be positive")
    }
    if len(o.lines) >= maxOrderLines {
        return fmt.Errorf("order cannot have more than %d lines", maxOrderLines)
    }

    o.lines = append(o.lines, OrderLine{
        productID: productID,
        quantity:  qty,
        unitPrice: price,
    })
    return nil
}

func (o *Order) Total() (Money, error) {
    if len(o.lines) == 0 {
        return Money{}, errors.New("order has no lines")
    }
    total := o.lines[0].Total()
    var err error
    for _, line := range o.lines[1:] {
        total, err = total.Add(line.Total())
        if err != nil {
            return Money{}, err
        }
    }
    return total, nil
}
```

> 💡 Подсказка: aggregate — это граница транзакции, а не граница модуля. Всё, что можно изменить атомарно — в одном aggregate. Что изменяется независимо — разные aggregates.

---

### Задание 4. Доменные события

1. После `order.Place()` сгенерируй событие `OrderPlaced` (срез событий внутри aggregate до публикации).

Паттерн «срез событий»: aggregate накапливает события, application service публикует их после сохранения:

```go
// domain/events.go
type DomainEvent interface {
    EventType() string
    OccurredAt() time.Time
}

type OrderPlaced struct {
    OrderID   OrderID
    UserID    uuid.UUID
    Total     Money
    PlacedAt  time.Time
}

func (e OrderPlaced) EventType() string      { return "order.placed" }
func (e OrderPlaced) OccurredAt() time.Time  { return e.PlacedAt }

// domain/order.go — продолжение
func (o *Order) Place() error {
    if len(o.lines) == 0 {
        return errors.New("cannot place empty order")
    }
    if err := o.transition(StatusPaid); err != nil {
        return err
    }

    total, err := o.Total()
    if err != nil {
        return err
    }

    // Событие накапливается внутри aggregate
    o.events = append(o.events, OrderPlaced{
        OrderID:  o.id,
        UserID:   o.userID,
        Total:    total,
        PlacedAt: time.Now(),
    })
    return nil
}

// PopEvents — забирает события и очищает срез (вызывается application service)
func (o *Order) PopEvents() []DomainEvent {
    events := make([]DomainEvent, len(o.events))
    copy(events, o.events)
    o.events = o.events[:0]
    return events
}
```

---

### Задание 5. Repository

1. Интерфейс `OrderRepository` в доменном пакете; реализация в `infra/postgres` — зависимость направлена внутрь.

```go
// domain/order_repository.go — интерфейс в домене
package domain

type OrderRepository interface {
    FindByID(ctx context.Context, id OrderID) (*Order, error)
    Save(ctx context.Context, order *Order) error
    // Не добавляй SQL-специфику (Limit, Offset, raw query) — это инфраструктурный детейл
}

// infra/postgres/order_repo.go — реализация снаружи домена
package postgres

type orderRow struct {
    ID     string `db:"id"`
    UserID string `db:"user_id"`
    Status string `db:"status"`
}

type OrderRepo struct {
    db *sqlx.DB
}

func NewOrderRepo(db *sqlx.DB) domain.OrderRepository {
    return &OrderRepo{db: db}
}

func (r *OrderRepo) FindByID(ctx context.Context, id domain.OrderID) (*domain.Order, error) {
    var row orderRow
    err := r.db.GetContext(ctx, &row, `SELECT id, user_id, status FROM orders WHERE id = $1`, id)
    if errors.Is(err, sql.ErrNoRows) {
        return nil, domain.ErrOrderNotFound
    }
    if err != nil {
        return nil, fmt.Errorf("query order: %w", err)
    }
    return mapRowToOrder(row)
}

func (r *OrderRepo) Save(ctx context.Context, order *domain.Order) error {
    // upsert логика
    _, err := r.db.ExecContext(ctx,
        `INSERT INTO orders (id, user_id, status) VALUES ($1, $2, $3)
         ON CONFLICT (id) DO UPDATE SET status = EXCLUDED.status`,
        order.ID(), order.UserID(), order.Status(),
    )
    return err
}
```

> 💡 Подсказка: Repository — не DAO. Repository работает с агрегатами целиком, DAO может работать с отдельными таблицами. Repository скрывает детали хранения от домена.

---

### Задание 6. Фабрики

1. `NewOrder` конструктор с валидацией; запрет нулевых полей.

```go
// Фабричный метод — гарантирует создание валидного объекта
func NewOrder(userID uuid.UUID) (*Order, error) {
    if userID == uuid.Nil {
        return nil, errors.New("userID must not be nil")
    }
    return &Order{
        id:     OrderID(uuid.New()),
        userID: userID,
        status: StatusNew,
        lines:  make([]OrderLine, 0),
    }, nil
}

// Для восстановления из БД — отдельная фабрика без бизнес-валидации
func ReconstructOrder(id OrderID, userID uuid.UUID, status OrderStatus, lines []OrderLine) *Order {
    return &Order{
        id:     id,
        userID: userID,
        status: status,
        lines:  lines,
    }
}
```

---

### Задание 7. Доменные сервисы

1. Логика, не принадлежащая одной сущности: `PricingService` с зависимостью от внешнего прайс-листа.

Доменный сервис — stateless логика, которая оперирует несколькими агрегатами или требует внешних данных:

```go
// domain/pricing_service.go
type PriceListProvider interface {
    GetCurrentPrice(ctx context.Context, productID uuid.UUID) (Money, error)
}

type PricingService struct {
    priceList PriceListProvider
}

func NewPricingService(provider PriceListProvider) *PricingService {
    return &PricingService{priceList: provider}
}

// CalculateDiscount — логика не принадлежит ни Order, ни Product
func (s *PricingService) CalculateDiscount(
    ctx context.Context,
    order *Order,
    coupon Coupon,
) (Money, error) {
    total, err := order.Total()
    if err != nil {
        return Money{}, err
    }
    if !coupon.IsApplicable(total) {
        return MustMoney(0, total.Currency()), nil
    }
    return coupon.Apply(total)
}
```

---

### Задание 8. Исключения vs ошибки

1. Раздели ожидаемые бизнес-ошибки (`ErrInsufficientStock`) и программные баги.

```go
// domain/errors.go — ожидаемые бизнес-ошибки (sentinel errors)
var (
    ErrOrderNotFound      = errors.New("order not found")
    ErrInsufficientStock  = errors.New("insufficient stock")
    ErrPaymentFailed      = errors.New("payment failed")
    ErrInvalidTransition  = errors.New("invalid status transition")
)

// Структурированная ошибка с контекстом — для логирования
type ValidationError struct {
    Field   string
    Message string
}

func (e ValidationError) Error() string {
    return fmt.Sprintf("validation error: field %q: %s", e.Field, e.Message)
}

// Использование в application layer:
func (h *PlaceOrderHandler) Handle(ctx context.Context, cmd PlaceOrderCommand) error {
    order, err := h.orders.FindByID(ctx, cmd.OrderID)
    if err != nil {
        if errors.Is(err, domain.ErrOrderNotFound) {
            return err // клиент получит 404
        }
        return fmt.Errorf("find order: %w", err) // программная ошибка → 500
    }
    // ...
}
```

---

### Задание 9. Тесты

1. Юнит-тесты агрегата без БД: события, инварианты.

```go
func TestOrder_AddLine_ExceedsMax(t *testing.T) {
    order, _ := NewOrder(uuid.New())
    price := MustMoney(100, "RUB")

    for i := 0; i < maxOrderLines; i++ {
        err := order.AddLine(uuid.New(), 1, price)
        require.NoError(t, err)
    }

    err := order.AddLine(uuid.New(), 1, price)
    require.ErrorContains(t, err, "cannot have more than")
}

func TestOrder_Place_GeneratesEvent(t *testing.T) {
    order, _ := NewOrder(uuid.New())
    _ = order.AddLine(uuid.New(), 2, MustMoney(500, "RUB"))

    require.NoError(t, order.Place())

    events := order.PopEvents()
    require.Len(t, events, 1)
    placed, ok := events[0].(OrderPlaced)
    require.True(t, ok)
    assert.Equal(t, "order.placed", placed.EventType())
    assert.Equal(t, MustMoney(1000, "RUB"), placed.Total)
}

func TestOrder_Place_EmptyOrder_Fails(t *testing.T) {
    order, _ := NewOrder(uuid.New())
    err := order.Place()
    require.Error(t, err)
    assert.Empty(t, order.PopEvents()) // событие не должно быть создано
}
```

---

### Задание 10. Антипаттерны

1. «Анемичная модель» в Go — как распознать и что добавить (поведение, инварианты)?

**Анемичная модель** — структуры с публичными полями и без методов. Вся логика вынесена в сервисы:

```go
// АНТИПАТТЕРН: анемичная модель
type Order struct {
    ID     uuid.UUID
    Status string  // любой код может установить любой статус!
    Lines  []OrderLine
}

// Сервис делает то, что должна делать модель:
func (s *OrderService) CancelOrder(order *Order) error {
    if order.Status != "new" && order.Status != "paid" {  // дублирование везде!
        return errors.New("cannot cancel")
    }
    order.Status = "cancelled"
    return nil
}
```

**Богатая модель** — логика и инварианты внутри агрегата:

```go
// ПРАВИЛЬНО: логика в модели
type Order struct {
    id     uuid.UUID
    status OrderStatus  // приватное поле!
    lines  []OrderLine
}

func (o *Order) Cancel() error {
    return o.transition(StatusCancelled) // инвариант здесь
}
```

Признаки анемичной модели: `order.Status = "cancelled"` без вызова метода, `if order.Status == "new" || order.Status == "paid"` разбросано по сервисам, нет ни одного метода изменения состояния.

---

## Полезные ссылки

- [DDD Tactical Patterns — Martin Fowler](https://martinfowler.com/tags/domain%20driven%20design.html)
- [Wild Workouts — DDD пример на Go](https://github.com/ThreeDotsLabs/wild-workouts-go-ddd-example)
- [Value Objects in Go — статья](https://threedots.tech/post/ddd-lite-in-go-introduction/)
- [Aggregate Design — Vaughn Vernon PDF](https://www.dddcommunity.org/library/vernon_2011/)
- [Anemic Domain Model — антипаттерн Fowler](https://martinfowler.com/bliki/AnemicDomainModel.html)

---

## Чекпоинты готовности

- [ ] Различаю Entity и Value Object
- [ ] Проектирую aggregate с инвариантами
- [ ] Публикую доменные события из модели
- [ ] Размещаю интерфейс Repository в домене
- [ ] Пишу тесты домена без инфраструктуры
