# 01. SOLID в Go

## Цель
Применить принципы SOLID через композицию, маленькие интерфейсы и инъекцию зависимостей в идиоматичном Go.

---

## Задания

### Задание 1. Single Responsibility

1. Спроектируй пакет `notification`: отдельно форматирование сообщения и отправка (интерфейс `Sender`).
2. Рефакторинг: вынеси логирование из бизнес-логики в декоратор `LoggingSender`.

**До рефакторинга** — всё смешано в одном типе:

```go
// Антипаттерн: один тип отвечает за форматирование, отправку и логирование
type NotificationService struct {
    smtpHost string
}

func (s *NotificationService) Notify(userID int, msg string) error {
    formatted := fmt.Sprintf("[%s] %s", time.Now().Format(time.RFC3339), msg)
    log.Printf("sending to user %d", userID)
    // ... smtp logic inline ...
    return nil
}
```

**После рефакторинга** — разделение ответственности:

```go
// notification/formatter.go
package notification

type Formatter interface {
    Format(msg string) string
}

type TimestampFormatter struct{}

func (f TimestampFormatter) Format(msg string) string {
    return fmt.Sprintf("[%s] %s", time.Now().Format(time.RFC3339), msg)
}

// notification/sender.go
type Sender interface {
    Send(ctx context.Context, to string, body string) error
}

type SMTPSender struct {
    host string
    port int
}

func (s *SMTPSender) Send(ctx context.Context, to, body string) error {
    // только SMTP-логика
    return nil
}

// notification/logging.go — декоратор, не меняет бизнес-логику
type LoggingSender struct {
    inner  Sender
    logger *slog.Logger
}

func (l *LoggingSender) Send(ctx context.Context, to, body string) error {
    l.logger.InfoContext(ctx, "sending notification", "to", to)
    err := l.inner.Send(ctx, to, body)
    if err != nil {
        l.logger.ErrorContext(ctx, "send failed", "err", err)
    }
    return err
}
```

> 💡 Подсказка: если при добавлении нового канала доставки (Push, Telegram) тебе нужно редактировать существующий файл — это признак нарушения SRP. Каждый канал должен жить в своём файле/типе.

---

### Задание 2. Open/Closed

1. Реализуй расчёт скидок: интерфейс `Discount` с методом `Apply(price int64) int64`.
2. Добавь новый тип скидки без изменения функции `Checkout` — только регистрация новой стратегии.

```go
type Discount interface {
    Apply(price int64) int64
}

type PercentDiscount struct{ Percent int64 }

func (d PercentDiscount) Apply(price int64) int64 {
    return price - price*d.Percent/100
}

type FixedDiscount struct{ Amount int64 }

func (d FixedDiscount) Apply(price int64) int64 {
    if price < d.Amount {
        return 0
    }
    return price - d.Amount
}

func Checkout(price int64, discounts []Discount) int64 {
    for _, d := range discounts {
        price = d.Apply(price)
    }
    return price
}
// Новый тип скидки добавляется без правки Checkout — только новая структура + Discount.
```

---

### Задание 3. Liskov

1. Подклассы/встраивание в Go: пример с `io.Reader` — любая реализация должна соблюдать контракт (блокирующее чтение до EOF).

В Go нет наследования, но встраивание и интерфейсы обязывают соблюдать поведенческий контракт. Нарушение LSP — когда встроенный тип переопределяет поведение неожиданным образом, например `Read` возвращающий данные после EOF.

> 💡 Подсказка: проверяй нарушение LSP вопросом «может ли клиент использовать эту реализацию так же, как базовый тип, не зная о конкретном типе?».

---

### Задание 4. Interface Segregation

1. Разбей «толстый» интерфейс `Repository` на `UserReader`, `UserWriter` — клиенты зависят только от нужного.

```go
// Антипаттерн: «толстый» интерфейс
type UserRepository interface {
    FindByID(ctx context.Context, id uuid.UUID) (*User, error)
    FindAll(ctx context.Context) ([]*User, error)
    Save(ctx context.Context, u *User) error
    Delete(ctx context.Context, id uuid.UUID) error
    UpdatePassword(ctx context.Context, id uuid.UUID, hash string) error
}

// ISP: дроби по задачам клиентов
type UserReader interface {
    FindByID(ctx context.Context, id uuid.UUID) (*User, error)
}

type UserWriter interface {
    Save(ctx context.Context, u *User) error
}

// Сервис аутентификации зависит только от чтения:
type AuthService struct {
    users UserReader
}

// Сервис регистрации зависит только от записи:
type RegisterService struct {
    users UserWriter
}
```

> 💡 Подсказка: если мок реализует 8 методов, но тест использует только 1 — интерфейс слишком жирный. Раздели.

**Антипаттерн**: объявлять огромный интерфейс в пакете-поставщике, заставляя всех потребителей тащить лишние методы.

---

### Задание 5. Dependency Inversion

1. В `OrderService` зависимость от `PaymentProcessor` интерфейса, а не от Stripe-клиента напрямую.

```go
// domain/payment.go — абстракция в домене
type PaymentProcessor interface {
    Charge(ctx context.Context, amount Money, token string) (ChargeID, error)
    Refund(ctx context.Context, chargeID ChargeID) error
}

// application/order_service.go
type OrderService struct {
    orders    OrderRepository
    payments  PaymentProcessor  // зависимость на абстракцию, не на stripe.Client
}

func NewOrderService(orders OrderRepository, payments PaymentProcessor) *OrderService {
    return &OrderService{orders: orders, payments: payments}
}

// infra/stripe/processor.go — реализация снаружи домена
type StripeProcessor struct {
    client *stripe.Client
}

func (p *StripeProcessor) Charge(ctx context.Context, amount Money, token string) (ChargeID, error) {
    // ...
}
```

> 💡 Подсказка: направление зависимости должно идти «снаружи внутрь» — инфраструктура зависит от домена, не наоборот. Импорт `stripe` появляется только в пакете `infra`.

---

### Задание 6. Практика

1. Напиши модульные тесты с моком `PaymentProcessor` (ручной stub).

```go
// Ручной stub без генерации кода:
type stubPayment struct {
    chargeErr error
    chargeID  ChargeID
}

func (s *stubPayment) Charge(_ context.Context, _ Money, _ string) (ChargeID, error) {
    return s.chargeID, s.chargeErr
}

func (s *stubPayment) Refund(_ context.Context, _ ChargeID) error { return nil }

func TestOrderService_PlaceOrder_PaymentFails(t *testing.T) {
    svc := NewOrderService(
        newInMemoryOrderRepo(),
        &stubPayment{chargeErr: errors.New("card declined")},
    )
    err := svc.PlaceOrder(context.Background(), PlaceOrderCmd{})
    require.ErrorIs(t, err, ErrPaymentFailed)
}
```

---

### Задание 7. Антипример

1. Найди в своём старом коде (или придумай) нарушение SRP — опиши, как разделить.

Типичный пример нарушения: HTTP-handler, который одновременно валидирует JSON, выполняет бизнес-логику, пишет в БД и форматирует ответ. Разделение: валидация — в transport-слое, логика — в application service, запись в БД — в repository.

---

### Задание 8. Композиция vs наследование

1. Объясни, почему в Go предпочитают встраивание структур, а не иерархии классов.

В Go нет наследования — есть встраивание (`embedding`) и композиция через интерфейсы. Встраивание позволяет переиспользовать поведение без жёсткой иерархии. Если базовый класс меняется — в Go ты не ломаешь всё дерево наследников, потому что дерева нет. Каждый тип явно выражает, какие интерфейсы он реализует.

---

### Задание 9. Идиома Accept interfaces, return structs

1. Примени к одному из пакетов: публичный конструктор возвращает `*Service`, принимает интерфейсы.

```go
// Правильно: принимаем интерфейсы, возвращаем конкретный тип
func NewOrderService(repo OrderRepository, payment PaymentProcessor) *OrderService {
    return &OrderService{repo: repo, payment: payment}
}

// Неправильно: возвращать интерфейс без необходимости
func NewOrderService(...) OrderServicer { ... } // лишняя абстракция
```

> 💡 Подсказка: возвращать интерфейс из конструктора имеет смысл только если пакет действительно скрывает несколько реализаций и потребитель не должен знать конкретный тип.

---

### Задание 10. Чеклист ревью

1. Составь список из 5 вопросов code review на SOLID для Go-кода.

Примерный чеклист:
1. Не смешивает ли этот тип бизнес-логику с инфраструктурой (HTTP, SQL)?
2. Зависит ли код от конкретных библиотек напрямую, а не через интерфейс?
3. Объявлен ли интерфейс на стороне потребителя, а не поставщика?
4. Можно ли добавить новую стратегию/алгоритм без изменения существующего кода?
5. Реализует ли мок больше методов, чем нужно тесту (признак жирного интерфейса)?

---

## Полезные ссылки

- [SOLID Go Design — Dave Cheney](https://dave.cheney.net/2016/08/20/solid-go-design)
- [Accept interfaces, return structs](https://medium.com/@cep21/what-accept-interfaces-return-structs-means-in-go-2fe879e25ee8)
- [Go прагматика интерфейсов — official blog](https://go.dev/blog/laws-of-reflection)
- [Interface segregation в Go — примеры](https://refactoring.guru/design-patterns/go)
- [Dependency Injection in Go — туториал](https://go.dev/blog/wire)

---

## Чекпоинты готовности

- [ ] Разделяю ответственность пакетов и типов
- [ ] Расширяю поведение через интерфейсы, а не ветвления
- [ ] Дроблю «толстые» интерфейсы
- [ ] Зависимости направлены на абстракции
- [ ] Понимаю идиому accept interfaces, return structs
