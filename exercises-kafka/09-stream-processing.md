# 09. Stream Processing

## Цель
Освоить обработку потоков данных: агрегация, windowing, stateful processing, enrichment.

---

## Задания

### Задание 1. Stateless Processing
1. Filter: читай из `user-events`, публикуй в `premium-events` только события от premium-пользователей
2. Map/Transform: читай из `orders`, трансформируй формат, публикуй в `orders-normalized`
3. Route: по event_type направляй в разные топики: `orders.created` → `new-orders`, `orders.cancelled` → `cancelled-orders`
4. Enrich: читай order → добавь user_name (из Redis/БД) → публикуй enriched event
5. Реализуй каждый в Go — pipeline: consumer → transform → producer

### Задание 2. Агрегация — простая
1. Подсчёт событий за период:
```go
type Counter struct {
    mu     sync.Mutex
    counts map[string]int64
}

// каждую минуту сбрасывай и публикуй агрегат
func (c *Counter) flush(ctx context.Context, writer *kafka.Writer) {
    c.mu.Lock()
    snapshot := c.counts
    c.counts = make(map[string]int64)
    c.mu.Unlock()
    
    for eventType, count := range snapshot {
        writer.WriteMessages(ctx, kafka.Message{
            Key:   []byte(eventType),
            Value: []byte(fmt.Sprintf(`{"type":"%s","count":%d,"window":"1m"}`, eventType, count)),
        })
    }
}
```
2. SUM: сумма total из orders за минуту
3. AVG: средний чек за 5 минут
4. MIN/MAX: минимальная и максимальная сумма заказа
5. Публикуй агрегаты в отдельный топик: `metrics.orders-per-minute`

### Задание 3. Windowing
1. **Tumbling window**: фиксированные непересекающиеся окна (каждую минуту):
```go
type TumblingWindow struct {
    duration time.Duration
    start    time.Time
    data     []Event
}
```
2. **Sliding window**: скользящее окно (последние 5 минут, обновляется каждые 30 сек)
3. **Session window**: окно закрывается после периода неактивности (gap > 30 сек)
4. Реализуй каждый тип окна в Go
5. Для каждого: когда использовать? (tumbling — метрики, sliding — moving average, session — user activity)

### Задание 4. Stateful Processing
1. Подсчёт уникальных пользователей за день (Set in memory)
2. Moving average за последние N сообщений (Ring buffer)
3. Detect anomaly: если метрика отклоняется > 3 sigma от moving average → alert
4. State persistence: что делать при рестарте consumer? Варианты:
   - Rebuild from Kafka (replay от начала/checkpoint)
   - Persist state в Redis/PostgreSQL
   - Kafka compacted topic как state store
5. Checkpoint: каждые N секунд сохраняй state + committed offset → при рестарте восстанови

### Задание 5. Join Streams
1. Поток заказов + поток платежей → объединить по order_id:
```go
type JoinBuffer struct {
    orders   map[string]OrderEvent   // key: order_id
    payments map[string]PaymentEvent // key: order_id
}

func (j *JoinBuffer) tryJoin(orderID string) *JoinedEvent {
    order, ok1 := j.orders[orderID]
    payment, ok2 := j.payments[orderID]
    if ok1 && ok2 {
        return &JoinedEvent{Order: order, Payment: payment}
    }
    return nil
}
```
2. Windowed join: соединять только если оба события пришли в пределах 5 минут
3. Left join: если через 5 минут нет платежа → publish order_unpaid
4. Проблема: order и payment могут быть на разных партициях. Решение: ключ = order_id → одна партиция
5. Multi-topic join: order + payment + shipping → полный lifecycle заказа

### Задание 6. Deduplication Stream
1. Входной поток с возможными дубликатами (at-least-once producer)
2. Dedup consumer:
```go
type Deduplicator struct {
    seen map[string]time.Time // event_id → timestamp
    ttl  time.Duration
}

func (d *Deduplicator) isDuplicate(eventID string) bool {
    if _, exists := d.seen[eventID]; exists { return true }
    d.seen[eventID] = time.Now()
    return false
}
```
3. Периодическая очистка: удаляй старые event_id (> TTL)
4. Масштабирование: для миллионов event_id → Redis SET вместо in-memory map
5. Опубликуй deduplicated поток в отдельный топик

### Задание 7. Real-time Dashboard
Реализуй real-time dashboard backend:
1. Consumer читает `orders` topic
2. Агрегации (in-memory):
   - Orders per minute (tumbling window)
   - Revenue per hour
   - Top 5 products by quantity
   - Orders by status (counter)
3. HTTP API: `/api/dashboard` → текущие агрегаты в JSON
4. WebSocket: push обновлений каждые 5 секунд
5. Persistence: сохраняй агрегаты в Redis для переживания рестартов

### Задание 8. CDC (Change Data Capture)
1. Концепция: вместо dual write (DB + Kafka) → пиши только в DB → CDC читает WAL → публикует в Kafka
2. Простой CDC через PostgreSQL LISTEN/NOTIFY:
   - Триггер на INSERT/UPDATE/DELETE → NOTIFY с payload
   - Go-listener → Kafka producer
3. Лучший подход: logical replication слот → Go-программа читает WAL
4. Debezium: production-grade CDC. Docker: `debezium/connect:2.4`
5. Результат: каждое изменение в БД автоматически появляется в Kafka

### Задание 9. Metrics Pipeline
Реализуй pipeline обработки метрик:
1. Producer: приложение отправляет метрики в топик `raw-metrics`:
```json
{"name": "http_requests_total", "value": 1, "labels": {"method": "GET", "path": "/api/users"}, "ts": 1718000000}
```
2. Aggregator consumer: группирует по имени + labels, подсчитывает sum/count/avg за 1 минуту
3. Публикует в `aggregated-metrics`
4. Alert consumer: подписывается на `aggregated-metrics`, проверяет правила:
   - `http_requests_total > 1000/min` → alert
   - `error_rate > 5%` → alert
5. Storage consumer: записывает в TimescaleDB или ClickHouse для долгосрочного хранения

### Задание 10. Stream Processing Architecture
Спроектируй production stream processing:
1. Входные потоки: clickstream (100K msg/sec), orders (1K msg/sec), logs (50K msg/sec)
2. Processing: enrichment, filtering, aggregation, alerting
3. Выходные потоки: aggregated metrics, alerts, enriched events
4. State management: где хранить state? (in-memory, Redis, RocksDB)
5. Exactly-once: как гарантировать в pipeline? (transactional consumer+producer)
6. Scaling: по каждому stage — сколько партиций и consumers?
7. Backpressure: что если aggregator медленнее input? (buffer, batch, sampling)
8. Monitoring: LAG каждого stage, processing latency, state size
9. Recovery: при crash — как восстановить state и продолжить?
10. Документируй архитектуру с диаграммой и обоснованием

---

## Чекпоинты готовности

- [ ] Реализовал stateless processing: filter, map, route, enrich
- [ ] Умею агрегировать данные: count, sum, avg по периодам
- [ ] Знаю виды окон: tumbling, sliding, session
- [ ] Реализовал stateful processing с checkpoint/recovery
- [ ] Умею join-ить потоки из разных топиков
- [ ] Реализовал deduplication stream
- [ ] Создал real-time dashboard backend
- [ ] Понимаю CDC и его преимущества
- [ ] Реализовал metrics pipeline: collection → aggregation → alerting
- [ ] Могу спроектировать stream processing архитектуру для production
