# 06. Надёжность

## Цель
Обеспечить надёжную доставку и обработку: retry, DLQ, idempotency, exactly-once semantics.

---

## Задания

### Задание 1. At-Least-Once Delivery
1. Реализуй consumer с manual commit:
   - FetchMessage → process → CommitMessages
   - Если crash после process, но до commit → сообщение будет обработано повторно
2. Тест: обработай сообщение, сделай `time.Sleep(5s)` перед commit → убей consumer → перезапусти → увидь повторную обработку
3. Последствия: consumer ДОЛЖЕН быть идемпотентным (повторная обработка = тот же результат)
4. Вывод: at-least-once = дефолтная гарантия Kafka. Проще, чем exactly-once
5. Когда допустимо: логирование, аналитика (дубликат записи не критичен), с дедупликацией

### Задание 2. Idempotent Consumer
Реализуй дедупликацию:
1. Каждое событие имеет уникальный ID (event_id UUID в header или payload)
2. Перед обработкой: проверь event_id в Redis `SISMEMBER processed_events event_id`
3. После обработки: `SADD processed_events event_id` + `EXPIRE` (TTL = 2 × retention)
4. Или через PostgreSQL: `INSERT INTO processed_events (event_id) VALUES ($1) ON CONFLICT DO NOTHING RETURNING event_id`
5. Benchmark: overhead дедупликации — сколько добавляет к processing time?

### Задание 3. Retry с backoff
```go
func processWithRetry(msg kafka.Message, maxRetries int) error {
    var lastErr error
    for attempt := 0; attempt <= maxRetries; attempt++ {
        if err := process(msg); err != nil {
            lastErr = err
            delay := time.Duration(math.Pow(2, float64(attempt))) * 100 * time.Millisecond
            time.Sleep(delay)
            continue
        }
        return nil
    }
    return fmt.Errorf("max retries exceeded: %w", lastErr)
}
```
1. Exponential backoff: 100ms, 200ms, 400ms, 800ms, 1600ms
2. Max delay cap: не больше 30 секунд
3. Jitter: `delay + random(0, delay/2)` — предотвращение thundering herd
4. Различай retriable (network error, timeout) vs non-retriable (invalid data, business logic)
5. Тест: handler ошибается первые 2 раза, на 3-й успех → проверь что retry работает

### Задание 4. Dead Letter Queue (DLQ)
1. Создай DLQ-топик: `orders.dlq`
2. При исчерпании retry → отправь в DLQ:
```go
if err := processWithRetry(msg, 3); err != nil {
    dlqMsg := kafka.Message{
        Topic: "orders.dlq",
        Key:   msg.Key,
        Value: msg.Value,
        Headers: append(msg.Headers, 
            kafka.Header{Key: "original-topic", Value: []byte(msg.Topic)},
            kafka.Header{Key: "error", Value: []byte(err.Error())},
            kafka.Header{Key: "retry-count", Value: []byte("3")},
        ),
    }
    dlqWriter.WriteMessages(ctx, dlqMsg)
}
```
3. DLQ consumer: отдельный сервис, который обрабатывает DLQ (ручной replay, алерт, fix + reprocess)
4. DLQ → replay: прочитай из DLQ → отправь обратно в оригинальный топик (после fix)
5. Мониторинг: alert если DLQ не пуст — значит что-то сломалось

### Задание 5. Exactly-Once Semantics (EOS)
1. Компоненты EOS:
   - Idempotent producer (sequence numbers, dedup на broker)
   - Transactional producer (atomic write to multiple partitions)
   - Consumer read_committed (читать только committed данные)
2. В kafka-go: transactional API ограничен, используй confluent-kafka-go для полного EOS
3. Альтернатива: at-least-once + idempotent consumer (проще и достаточно для большинства случаев)
4. Когда нужен EOS: финансовые операции, billing, inventory management
5. Trade-off: EOS = медленнее + сложнее. At-least-once + dedup = проще + быстрее

### Задание 6. Ordered Processing
1. Порядок внутри партиции гарантирован
2. Проблема: retry нарушает порядок! Пока msg1 retry → msg2 обработано → порядок нарушен
3. Решение 1: blocking retry — не читай следующее сообщение, пока текущее не обработано (медленно)
4. Решение 2: retry из той же партиции — вернуть offset назад
5. Решение 3: per-partition буфер — обработка с сохранением порядка:
```go
// Каждая партиция обрабатывается последовательно
partitionHandlers := make(map[int]chan kafka.Message)
```

### Задание 7. Poison Message (Bad Message)
1. Poison message: сообщение, которое всегда ошибается при обработке (невалидный JSON, бизнес-ошибка)
2. Проблема: без обработки — infinite retry → consumer stuck → LAG растёт
3. Решение: max retries → DLQ
4. Решение: schema validation перед обработкой — отклоняй невалидные без retry
5. Тест: отправь poison message → убедись что consumer не застревает, а отправляет в DLQ и продолжает

### Задание 8. Consumer Lag и back-pressure
1. Мониторинг LAG: `kafka-consumer-groups --describe --group my-group --bootstrap-server localhost:9092`
2. LAG растёт → consumer не справляется. Решения:
   - Добавить consumer в группу (если есть свободные партиции)
   - Оптимизировать обработку (batch processing, async I/O)
   - Увеличить партиции + consumers
3. Реализуй LAG monitor в Go:
```go
func monitorLag(client *kafka.Client, group, topic string) {
    // Получи committed offset и log end offset
    // Вычисли LAG = log_end_offset - committed_offset
}
```
4. Auto-scaling: при LAG > threshold → добавить consumer (Kubernetes HPA)
5. Alert thresholds: LAG > 1000 — warning, LAG > 10000 — critical

### Задание 9. Testing
1. Integration test с testcontainers:
```go
func TestConsumer(t *testing.T) {
    ctx := context.Background()
    kafkaC, _ := testcontainers.GenericContainer(ctx, testcontainers.GenericContainerRequest{
        ContainerRequest: testcontainers.ContainerRequest{
            Image: "confluentinc/cp-kafka:7.6.0",
            // ...
        },
        Started: true,
    })
    // produce → consume → assert
}
```
2. Unit test handler: тестируй бизнес-логику отдельно от Kafka
3. Mock producer/consumer: интерфейсы + mock для unit тестов
4. End-to-end: producer → topic → consumer → assert result in database
5. Chaos testing: kill consumer mid-processing → restart → verify no data loss

### Задание 10. Reliability Checklist
Пройди чеклист для production:
1. [ ] Manual commit (не auto-commit) для at-least-once
2. [ ] Idempotent consumer (dedup по event_id)
3. [ ] Retry с exponential backoff + jitter
4. [ ] DLQ для unprocessable messages
5. [ ] Poison message protection (max retries → DLQ)
6. [ ] Graceful shutdown (commit before exit)
7. [ ] LAG monitoring + alerting
8. [ ] Schema validation (reject invalid early)
9. [ ] Error classification: retriable vs non-retriable
10. [ ] Integration tests + chaos tests

---

## Чекпоинты готовности

- [ ] Понимаю at-least-once и exactly-once semantics
- [ ] Реализовал idempotent consumer с дедупликацией
- [ ] Реализовал retry с exponential backoff + jitter
- [ ] Реализовал DLQ с replay-возможностью
- [ ] Знаю как EOS работает и когда его использовать
- [ ] Понимаю ordered processing и его сложности
- [ ] Защищён от poison messages
- [ ] Мониторю consumer LAG и знаю как реагировать
- [ ] Покрыл тестами: unit, integration, chaos
- [ ] Прошёл reliability checklist для production
