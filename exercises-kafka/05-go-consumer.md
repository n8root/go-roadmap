# 05. Go Consumer

## Цель
Освоить kafka-go consumer: чтение сообщений, commit offset, обработка ошибок, graceful shutdown.

---

## Задания

### Задание 1. Простой consumer
```go
r := kafka.NewReader(kafka.ReaderConfig{
    Brokers: []string{"localhost:9092"},
    GroupID: "my-service",
    Topic:   "test-events",
})
defer r.Close()

for {
    msg, err := r.ReadMessage(ctx) // auto-commit
    if err != nil { break }
    fmt.Printf("partition=%d offset=%d key=%s value=%s\n",
        msg.Partition, msg.Offset, string(msg.Key), string(msg.Value))
}
```
1. Запусти, отправь сообщения — убедись в получении
2. Останови → отправь ещё → запусти → получишь только новые (offset сохранён)
3. `StartOffset: kafka.FirstOffset` — при первом запуске читать с начала
4. `StartOffset: kafka.LastOffset` — при первом запуске читать только новые
5. Лог: для каждого сообщения выводи partition, offset, key, размер value

### Задание 2. Manual commit
```go
for {
    msg, err := r.FetchMessage(ctx) // НЕ коммитит
    if err != nil { break }
    
    if err := processMessage(msg); err != nil {
        log.Printf("error processing: %v", err)
        continue // не коммитим, сообщение будет повторно доставлено
    }
    
    if err := r.CommitMessages(ctx, msg); err != nil {
        log.Printf("error committing: %v", err)
    }
}
```
1. Реализуй обработку с ошибкой: при ошибке — не commit → при перезапуске — повторная доставка
2. Batch commit: FetchMessage 100 раз → обработай все → commit последнего
3. Замерь: commit каждое vs commit каждое 100-е — разница в throughput
4. Проблема: crash после обработки, но до commit → повторная обработка (at-least-once)
5. Решение: idempotent consumer (проверка по event_id перед обработкой)

### Задание 3. Consumer config
```go
r := kafka.NewReader(kafka.ReaderConfig{
    Brokers:        []string{"localhost:9092"},
    GroupID:        "my-service",
    Topic:          "test-events",
    MinBytes:       1,        // min размер batch fetch
    MaxBytes:       10e6,     // max размер batch fetch (10MB)
    MaxWait:        500 * time.Millisecond, // max время ожидания batch
    CommitInterval: 0,        // 0 = ручной commit
    StartOffset:    kafka.FirstOffset,
    SessionTimeout: 30 * time.Second,
    HeartbeatInterval: 3 * time.Second,
})
```
1. `MinBytes` / `MaxBytes` — сколько данных fetch за один запрос
2. `MaxWait` — максимальное ожидание данных (если MinBytes не набрано)
3. `SessionTimeout` — если consumer не отвечает за это время, ребалансировка
4. `HeartbeatInterval` — частота heartbeat (обычно 1/3 от SessionTimeout)
5. Протестируй каждую настройку: как влияет на throughput и latency

### Задание 4. Десериализация
1. JSON:
```go
var event OrderEvent
if err := json.Unmarshal(msg.Value, &event); err != nil {
    log.Printf("invalid JSON: %v", err)
    // отправить в DLQ или skip
}
```
2. Protobuf: `proto.Unmarshal(msg.Value, &event)`
3. Обработка невалидных данных: не crash, а log + skip или DLQ
4. Headers:
```go
for _, h := range msg.Headers {
    if h.Key == "event-type" {
        eventType = string(h.Value)
    }
}
```
5. Router по event-type: разные handler-функции для разных типов событий

### Задание 5. Graceful Shutdown
```go
ctx, cancel := signal.NotifyContext(context.Background(), syscall.SIGINT, syscall.SIGTERM)
defer cancel()

for {
    msg, err := r.FetchMessage(ctx)
    if err != nil {
        if errors.Is(err, context.Canceled) {
            log.Println("shutting down...")
            break
        }
        log.Printf("error: %v", err)
        continue
    }
    process(msg)
    r.CommitMessages(ctx, msg)
}
r.Close()
log.Println("consumer stopped")
```
1. Отправь SIGTERM → consumer дообрабатывает текущее сообщение → commit → stop
2. Тест: consumer обрабатывает сообщение 2 секунды. SIGTERM → ждёт завершения → stop
3. Timeout на shutdown: если обработка затянулась → force stop через context с timeout
4. WaitGroup для горутин: если handler запускает горутины — дожидайся их завершения
5. Health check: endpoint /health возвращает "unhealthy" после получения SIGTERM

### Задание 6. Параллельная обработка
1. Один consumer, обработка в горутинах:
```go
sem := make(chan struct{}, 10) // max 10 параллельных обработок
for {
    msg, _ := r.FetchMessage(ctx)
    sem <- struct{}{}
    go func(m kafka.Message) {
        defer func() { <-sem }()
        process(m)
        r.CommitMessages(ctx, m) // осторожно с порядком commit!
    }(msg)
}
```
2. Проблема: commit из горутин может нарушить порядок → commit offset 10, потом offset 5 → offset 5 потерян
3. Решение: commit в основной горутине после обработки batch
4. Или: один consumer на партицию (ручное назначение):
```go
r := kafka.NewReader(kafka.ReaderConfig{
    Brokers:   []string{"localhost:9092"},
    Topic:     "test-events",
    Partition: 0, // конкретная партиция
})
```
5. Worker pool: N горутин читают из канала, один consumer пишет в канал

### Задание 7. Обработка ошибок
1. Transient error: сетевой сбой → retry (kafka-go retry автоматически)
2. Permanent error: невалидные данные → skip + log или DLQ
3. Slow processing: обработка дольше SessionTimeout → ребалансировка → дублирование
4. Handler panic: recover в defer → log + skip + continue
5. Backpressure: если handler медленный — consumer автоматически замедляет fetch

### Задание 8. Consumer с несколькими топиками
1. Один Reader на несколько топиков (через GroupTopics):
```go
r := kafka.NewReader(kafka.ReaderConfig{
    Brokers:     []string{"localhost:9092"},
    GroupID:     "multi-consumer",
    GroupTopics: []string{"orders", "notifications", "user-events"},
})
```
2. Routing по топику:
```go
switch msg.Topic {
case "orders": handleOrder(msg)
case "notifications": handleNotification(msg)
case "user-events": handleUserEvent(msg)
}
```
3. Отдельный Reader для каждого топика (больше контроля)
4. Trade-offs: один Reader проще, но все топики делят одну группу
5. Best practice: группируй связанные топики, разделяй независимые

### Задание 9. Consumer Interceptors и Middleware
Реализуй chain of middleware:
1. Logging: логируй каждое сообщение (topic, partition, offset, key, size, processing_time)
2. Metrics: prometheus counters — messages_processed_total, processing_duration_histogram, errors_total
3. Tracing: extract trace-id из headers → OpenTelemetry span
4. Deduplication: проверяй event_id в Redis/memory — если уже обработано, skip
5. Circuit breaker: если handler ошибается > N раз подряд → pause consumer → alert
```go
type MessageHandler func(ctx context.Context, msg kafka.Message) error
type Middleware func(MessageHandler) MessageHandler

func WithLogging(next MessageHandler) MessageHandler {
    return func(ctx context.Context, msg kafka.Message) error {
        start := time.Now()
        err := next(ctx, msg)
        log.Printf("topic=%s partition=%d offset=%d duration=%v err=%v",
            msg.Topic, msg.Partition, msg.Offset, time.Since(start), err)
        return err
    }
}
```

### Задание 10. Production-ready Consumer Service
Собери полноценный consumer-сервис:
1. Config из env-переменных (brokers, group, topics, concurrency)
2. Structured logging (slog)
3. Prometheus metrics endpoint
4. Health check endpoint (/health, /ready)
5. Graceful shutdown с таймаутом
6. Manual commit с batch
7. Error handling: retry + DLQ
8. Deduplication через Redis
9. Middleware chain: logging → metrics → tracing → dedup → handler
10. Docker image + Makefile

---

## Чекпоинты готовности

- [ ] Умею создать consumer с auto-commit и manual commit
- [ ] Знаю все настройки ReaderConfig и их влияние
- [ ] Умею десериализовать JSON и Protobuf из Kafka
- [ ] Реализовал graceful shutdown с signal handling
- [ ] Знаю паттерны параллельной обработки и их trade-offs
- [ ] Умею обрабатывать ошибки: transient, permanent, slow processing
- [ ] Могу подписаться на несколько топиков с routing
- [ ] Реализовал middleware chain для consumer
- [ ] Собрал production-ready consumer service
- [ ] Понимаю at-least-once семантику и idempotent processing
