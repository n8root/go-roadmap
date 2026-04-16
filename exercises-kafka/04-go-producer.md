# 04. Go Producer

## Цель
Освоить kafka-go producer: отправка сообщений, сериализация, batch, acks, error handling.

---

## Задания

### Задание 1. Первый producer
```go
w := &kafka.Writer{
    Addr:  kafka.TCP("localhost:9092"),
    Topic: "test-events",
}
defer w.Close()

err := w.WriteMessages(ctx, kafka.Message{
    Key:   []byte("user-1"),
    Value: []byte(`{"event":"login","ts":"2024-06-15T10:00:00Z"}`),
})
```
1. Отправь одно сообщение, прочитай через console-consumer
2. Отправь 10 сообщений с разными ключами
3. Отправь batch — несколько Message в одном WriteMessages
4. Без ключа: `Key: nil` → round-robin по партициям
5. Проверь через kafka-ui: сообщения с ключами, offset, partition

### Задание 2. Сериализация
1. JSON:
```go
type OrderEvent struct {
    OrderID   int64     `json:"order_id"`
    UserID    int64     `json:"user_id"`
    Total     float64   `json:"total"`
    Status    string    `json:"status"`
    Timestamp time.Time `json:"timestamp"`
}
data, _ := json.Marshal(event)
msg := kafka.Message{Key: []byte(strconv.FormatInt(event.OrderID, 10)), Value: data}
```
2. Protobuf: определи proto-файл, сгенерируй Go-код, сериализуй через proto.Marshal
3. Сравни размер: JSON vs Protobuf для одного и того же события (Protobuf ~30-50% меньше)
4. Headers:
```go
msg := kafka.Message{
    Key:   []byte("order-123"),
    Value: data,
    Headers: []kafka.Header{
        {Key: "content-type", Value: []byte("application/json")},
        {Key: "event-type", Value: []byte("order.created")},
        {Key: "trace-id", Value: []byte(traceID)},
    },
}
```
5. Версионирование: header "schema-version: 2" для обратной совместимости

### Задание 3. Batch и производительность
1. Настрой Writer для batch:
```go
w := &kafka.Writer{
    Addr:         kafka.TCP("localhost:9092"),
    Topic:        "perf-test",
    BatchSize:    100,
    BatchTimeout: 10 * time.Millisecond,
    BatchBytes:   1048576, // 1MB
}
```
2. Отправь 100 000 сообщений → замерь throughput (msg/sec)
3. Сравни: BatchSize=1 vs 100 vs 1000 — как влияет на throughput и latency?
4. BatchTimeout: 0 (отправлять немедленно) vs 10ms (ждать batch) — trade-off
5. Compression: `Compression: kafka.Snappy` — включи сжатие, сравни throughput и network usage

### Задание 4. Acks и надёжность
1. `RequiredAcks: kafka.RequireNone` (acks=0): максимальная скорость, возможна потеря
2. `RequiredAcks: kafka.RequireOne` (acks=1): лидер подтвердил. Баланс скорость/надёжность
3. `RequiredAcks: kafka.RequireAll` (acks=all): все ISR подтвердили. Максимальная надёжность
4. Benchmark: отправь 100 000 msg с каждым уровнем acks — замерь latency и throughput
5. Production рекомендация: acks=all для важных данных (заказы, платежи), acks=1 для логов/метрик

### Задание 5. Error handling
1. Retry: kafka-go Writer автоматически retry при транзиентных ошибках
2. `MaxAttempts: 10` — максимальное количество попыток
3. Non-retriable errors: невалидный topic, слишком большое сообщение
4. Error callback:
```go
w := &kafka.Writer{
    ErrorLogger: kafka.LoggerFunc(func(msg string, args ...interface{}) {
        log.Printf("KAFKA ERROR: "+msg, args...)
    }),
}
```
5. Обработка WriteMessages error:
```go
err := w.WriteMessages(ctx, msgs...)
if err != nil {
    var writeErrors kafka.WriteErrors
    if errors.As(err, &writeErrors) {
        for i, e := range writeErrors {
            if e != nil { log.Printf("msg %d failed: %v", i, e) }
        }
    }
}
```

### Задание 6. Partitioner
1. Default (Hash): `Balancer: &kafka.Hash{}` — одинаковый ключ → одна партиция
2. RoundRobin: `Balancer: &kafka.RoundRobin{}` — равномерное распределение
3. LeastBytes: `Balancer: &kafka.LeastBytes{}` — в партицию с наименьшим объёмом данных
4. CRC32: `Balancer: &kafka.CRC32Balancer{}` — совместимость с Java producer
5. Custom: реализуй Balancer интерфейс для routing по header или value

### Задание 7. Producer с конкретной партицией
1. Указание партиции напрямую:
```go
msg := kafka.Message{
    Topic:     "test-events",
    Partition: 2, // конкретная партиция
    Value:     []byte("to partition 2"),
}
conn, _ := kafka.DialLeader(ctx, "tcp", "localhost:9092", "test-events", 2)
conn.WriteMessages(msg)
```
2. Когда это нужно: миграция данных, дебаг, специальный routing
3. Low-level Conn API: `kafka.Dial()`, `conn.WriteMessages()`, `conn.ReadPartitions()`
4. Получи метаданные: `conn.ReadPartitions("test-events")` — список партиций, лидеры, реплики
5. Создай топик программно: `conn.CreateTopics(kafka.TopicConfig{...})`

### Задание 8. Idempotent Producer
1. Проблема: network error после отправки → retry → дубликат сообщения
2. kafka-go: idempotent producer через Transport:
```go
transport := &kafka.Transport{
    IdempotentWrites: true,
}
w := &kafka.Writer{
    Addr:      kafka.TCP("localhost:9092"),
    Topic:     "test-events",
    Transport: transport,
}
```
3. Как работает: producer получает ProducerID + epoch, каждое сообщение имеет sequence number, брокер отклоняет дубликаты
4. Ограничение: idempotency гарантирована в пределах одной сессии producer (перезапуск = новая сессия)
5. Для cross-session: используй upsert-логику в consumer (идемпотентный consumer)

### Задание 9. Structured Producer
Создай production-ready producer-сервис:
1. Config:
```go
type ProducerConfig struct {
    Brokers      []string
    Topic        string
    BatchSize    int
    BatchTimeout time.Duration
    Acks         int
    Compression  kafka.Compression
    MaxRetries   int
}
```
2. Structured events:
```go
type Event struct {
    ID        string    `json:"id"`
    Type      string    `json:"type"`
    Source    string    `json:"source"`
    Data      any       `json:"data"`
    Timestamp time.Time `json:"timestamp"`
}
```
3. Middleware: добавь trace-id, source, timestamp к каждому сообщению автоматически
4. Health check: проверяй доступность брокера при старте
5. Graceful shutdown: `w.Close()` дожидается отправки всех buffered сообщений

### Задание 10. Benchmark Producer
1. Напиши benchmark: отправка 1 000 000 сообщений
2. Замерь: throughput (msg/sec), latency (p50, p95, p99), network (bytes/sec)
3. Варьируй: message size (100B, 1KB, 10KB), batch size, compression
4. Сравни: sync (WriteMessages с acks=all) vs async (acks=0)
5. Определи максимальный throughput на одном producer
6. Несколько producer: 1 vs 5 vs 10 горутин-producer — как масштабируется?
7. Bottleneck analysis: CPU, network, disk? `docker stats kafka`
8. Профилирование Go: pprof — где producer проводит время?
9. Оптимальная конфигурация для максимального throughput
10. Оптимальная конфигурация для минимальной latency

---

## Чекпоинты готовности

- [ ] Умею создавать kafka-go Writer и отправлять сообщения
- [ ] Знаю сериализацию: JSON, Protobuf, headers
- [ ] Понимаю batch: BatchSize, BatchTimeout, Compression
- [ ] Знаю acks: 0, 1, all — и когда что использовать
- [ ] Умею обрабатывать ошибки producer: retry, WriteErrors
- [ ] Знаю partitioner: Hash, RoundRobin, LeastBytes, Custom
- [ ] Понимаю idempotent producer
- [ ] Реализовал structured producer с middleware
- [ ] Провёл benchmark и знаю характеристики производительности
- [ ] Готов к production: config, health check, graceful shutdown
