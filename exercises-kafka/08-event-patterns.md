# 08. Event-Driven паттерны

## Цель
Освоить архитектурные паттерны на основе Kafka: Event Sourcing, CQRS, Saga, Outbox. Готовность к проектированию распределённых систем.

---

## Задания

### Задание 1. Event-Driven Architecture — основы
1. Спроектируй систему из 4 сервисов:
   - OrderService: создание заказа → публикует `order.created`
   - PaymentService: подписывается на `order.created` → обработка → публикует `payment.completed`
   - InventoryService: подписывается на `order.created` → резервирование → публикует `inventory.reserved`
   - NotificationService: подписывается на все → отправка уведомлений
2. Определи топики, ключи сообщений, consumer groups
3. Реализуй каждый сервис как отдельный Go-бинарник (cmd/order, cmd/payment, cmd/inventory, cmd/notification)
4. Docker Compose: все сервисы + Kafka
5. Тест: создай заказ → убедись что все сервисы обработали событие

### Задание 2. Event Format и Schema
Определи стандартный формат события:
```go
type CloudEvent struct {
    ID          string    `json:"id"`
    Source      string    `json:"source"`
    Type        string    `json:"type"`
    Time        time.Time `json:"time"`
    DataSchema  string    `json:"dataschema,omitempty"`
    Data        any       `json:"data"`
}
```
1. Следуй CloudEvents spec (cloudevents.io)
2. Версионирование: `type: "order.created.v2"` или header `schema-version: 2`
3. Backward compatibility: новые поля optional, старые не удаляются
4. Forward compatibility: consumer игнорирует неизвестные поля
5. Реализуй serializer/deserializer с поддержкой версий

### Задание 3. Event Sourcing
1. Вместо CRUD → храни события:
```go
type UserEvent struct {
    EventID   string `json:"event_id"`
    UserID    string `json:"user_id"`
    EventType string `json:"event_type"` // UserCreated, NameChanged, EmailChanged
    Data      any    `json:"data"`
    Version   int    `json:"version"`
}
```
2. Producer: при каждом действии публикуй событие (не обновляй БД напрямую)
3. Consumer: восстанавливай текущее состояние из потока событий:
```go
func rebuildUser(events []UserEvent) User {
    var user User
    for _, e := range events {
        switch e.EventType {
        case "UserCreated": user = User{ID: e.UserID, Name: e.Data.(map[string]any)["name"].(string)}
        case "NameChanged": user.Name = e.Data.(map[string]any)["new_name"].(string)
        }
    }
    return user
}
```
4. Snapshot: каждые N событий сохраняй snapshot состояния (для ускорения rebuild)
5. Replay: прочитай топик с начала → перестрой все объекты. Use case: миграция, аудит, debug

### Задание 4. CQRS (Command Query Responsibility Segregation)
1. Write side: HTTP API принимает команды → валидация → сохранение в PostgreSQL → публикация события в Kafka
2. Read side: consumer читает события → обновляет денормализованную read-модель (Redis или Elasticsearch)
3. Реализуй:
   - POST /orders (write) → PostgreSQL + Kafka event
   - GET /orders (read) → Redis (fast, denormalized)
4. Eventual consistency: write и read модели синхронизируются через Kafka (небольшая задержка)
5. Тест: создай заказ → GET → может не быть сразу → через 100ms → есть

### Задание 5. Outbox Pattern
Проблема: dual write — записать в БД И отправить в Kafka атомарно невозможно
1. Решение: Outbox table в PostgreSQL:
```sql
CREATE TABLE outbox (
    id BIGSERIAL PRIMARY KEY,
    event_type TEXT NOT NULL,
    key TEXT,
    payload JSONB NOT NULL,
    created_at TIMESTAMPTZ DEFAULT NOW(),
    published_at TIMESTAMPTZ
);
```
2. Write: в одной транзакции: `INSERT INTO orders` + `INSERT INTO outbox`
3. Publisher: отдельный worker читает outbox → отправляет в Kafka → помечает `published_at`
4. Polling publisher: каждую секунду `SELECT * FROM outbox WHERE published_at IS NULL ORDER BY id LIMIT 100`
5. CDC (Change Data Capture): Debezium читает WAL PostgreSQL → публикует в Kafka (без polling)

### Задание 6. Saga Pattern
Распределённая транзакция через цепочку событий:
1. Choreography Saga (без координатора):
   - OrderService: order.created → PaymentService
   - PaymentService: payment.completed → InventoryService
   - InventoryService: inventory.reserved → OrderService (order.confirmed)
   - При ошибке: компенсирующее событие (payment.refunded, inventory.released)
2. Реализуй happy path: Order → Payment → Inventory → Confirmed
3. Реализуй error path: Order → Payment → Inventory (out of stock) → Payment.Refund → Order.Cancelled
4. Orchestration Saga: отдельный сервис-координатор (OrderSaga) управляет шагами
5. Сравни choreography vs orchestration: гибкость vs контроль, сложность vs прозрачность

### Задание 7. Event-Driven Integration
1. API Gateway → Kafka: HTTP запрос → produce event → async response (webhook или polling)
2. Request-Reply через Kafka:
   - Request topic: запрос с correlation_id
   - Reply topic: ответ с тем же correlation_id
   - Go: отправь запрос → подпишись на reply с фильтром по correlation_id → timeout
3. Sync over async: HTTP handler → produce → consume reply → HTTP response (с timeout)
4. Anti-corruption layer: legacy service → adapter → Kafka event (нормализация данных)
5. Dead letter routing: события → router consumer → различные handler по event_type

### Задание 8. Multi-Service Communication
Реализуй систему из 3 сервисов:
1. **UserService**: CRUD пользователей → публикует user.created, user.updated, user.deleted
2. **OrderService**: создание заказов → подписывается на user.created (для локальной копии user) → публикует order.created
3. **AnalyticsService**: подписывается на все → агрегирует статистику → API /dashboard
4. Каждый сервис: отдельный Go module, свой main, свой Docker image
5. Docker Compose: Kafka + PostgreSQL (для Order) + Redis (для Analytics) + 3 сервиса
6. Тест: создай user → создай order → проверь analytics dashboard

### Задание 9. Event Versioning и Schema Evolution
1. v1: `{"user_id": 1, "name": "Alice"}`
2. v2: добавлено поле `{"user_id": 1, "name": "Alice", "email": "alice@test.com"}`
3. v3: переименовано `{"user_id": 1, "full_name": "Alice", "email": "alice@test.com"}`
4. Backward compatible: v2 consumer может читать v1 (новые поля = default)
5. Breaking change (v3): consumer должен поддерживать обе схемы или использовать отдельный топик
6. Multi-version consumer:
```go
switch schemaVersion(msg) {
case 1: handleV1(msg)
case 2: handleV2(msg)
default: sendToDLQ(msg)
}
```
7. Schema Registry: Confluent Schema Registry для Avro/Protobuf — автоматическая проверка совместимости

### Задание 10. Архитектура распределённой системы
Спроектируй e-commerce платформу:
1. Сервисы: User, Catalog, Cart, Order, Payment, Shipping, Notification, Analytics
2. Для каждого сервиса: какие события публикует, на какие подписывается
3. Топики Kafka: naming, partitions, retention для каждого
4. Гарантии: какие события требуют exactly-once, какие — at-least-once?
5. Saga для checkout: Cart → Order → Payment → Shipping — happy path и error paths
6. CQRS: write в PostgreSQL, read из Redis/Elasticsearch
7. Outbox: для каких сервисов нужен outbox pattern?
8. Мониторинг: LAG по каждому consumer group, error rate, processing time
9. Scaling: как масштабировать каждый сервис? Сколько partition нужно?
10. Нарисуй полную архитектуру и документируй каждое решение

---

## Чекпоинты готовности

- [ ] Понимаю Event-Driven Architecture и её преимущества
- [ ] Знаю CloudEvents spec и версионирование схем
- [ ] Реализовал Event Sourcing с rebuild и snapshot
- [ ] Реализовал CQRS с separate read/write models
- [ ] Знаю Outbox Pattern и зачем он нужен
- [ ] Реализовал Saga (choreography)
- [ ] Умею интегрировать сервисы через Kafka
- [ ] Реализовал multi-service систему
- [ ] Понимаю schema evolution и backward compatibility
- [ ] Могу спроектировать распределённую систему на Kafka
