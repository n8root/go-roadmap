# 06. Pub/Sub и Streams

## Цель
Освоить два механизма обмена сообщениями в Redis: fire-and-forget Pub/Sub и надёжные Streams с consumer groups.

---

## Задания

### Задание 1. Pub/Sub — основы
1. Терминал 1 (subscriber): `SUBSCRIBE news`
2. Терминал 2 (publisher): `PUBLISH news "Breaking: Redis is awesome"`
3. Увидь сообщение в терминале 1
4. Подпишись на несколько каналов: `SUBSCRIBE news alerts updates`
5. Pattern subscribe: `PSUBSCRIBE user:*` — получай сообщения для user:1, user:2, user:любой

### Задание 2. Pub/Sub — особенности
1. Публикация без подписчиков: `PUBLISH empty_channel "hello"` → 0 (доставлено 0 подписчикам). Сообщение потеряно!
2. Подпишись на канал → отключись → пропусти сообщения → подключись снова. Пропущенные сообщения потеряны
3. `PUBSUB CHANNELS` — список активных каналов
4. `PUBSUB NUMSUB news` — количество подписчиков канала
5. `PUBSUB NUMPAT` — количество pattern-подписок

### Задание 3. Pub/Sub из Go
1. Publisher:
```go
client.Publish(ctx, "events", `{"type":"user_created","user_id":42}`)
```
2. Subscriber:
```go
sub := client.Subscribe(ctx, "events")
ch := sub.Channel()
for msg := range ch {
    fmt.Printf("Channel: %s, Payload: %s\n", msg.Channel, msg.Payload)
}
```
3. Pattern subscribe: `client.PSubscribe(ctx, "events:*")`
4. Graceful shutdown: context cancellation для остановки подписки
5. Несколько подписчиков: запусти 3 горутины-subscriber + 1 publisher — все получают все сообщения

### Задание 4. Redis Streams — основы
1. Добавить запись в stream: `XADD events * type "user_created" user_id "42" email "test@test.com"`
   `*` — автогенерация ID (timestamp-sequence)
2. `XLEN events` — количество записей
3. `XRANGE events - +` — все записи (от начала до конца)
4. `XRANGE events - + COUNT 5` — первые 5
5. `XREVRANGE events + - COUNT 5` — последние 5
6. `XREAD COUNT 2 STREAMS events 0` — читать с начала
7. `XREAD COUNT 2 BLOCK 5000 STREAMS events $` — блокирующее чтение новых записей (ждать 5 сек)

### Задание 5. Streams — Consumer Groups
1. Создай consumer group: `XGROUP CREATE events mygroup 0` (0 = читать с начала)
2. Consumer 1 читает: `XREADGROUP GROUP mygroup consumer1 COUNT 1 STREAMS events >`
   `>` — только новые, ещё не доставленные записи
3. Consumer 2 читает: `XREADGROUP GROUP mygroup consumer2 COUNT 1 STREAMS events >`
   Каждый получает уникальные записи (распределение нагрузки)
4. Подтверждение: `XACK events mygroup entry_id` — пометить как обработанное
5. Pending entries: `XPENDING events mygroup` — не подтверждённые записи

### Задание 6. Streams — надёжная обработка
1. `XPENDING events mygroup - + 10` — детали pending entries (consumer, idle time)
2. Claim застрявших сообщений: если consumer упал, другой может забрать:
```
XCLAIM events mygroup consumer2 60000 entry_id
```
(забрать entry, если оно pending > 60 секунд)
3. `XAUTOCLAIM events mygroup consumer2 60000 0` — автоматический claim старых pending
4. `XINFO STREAM events` — информация о stream
5. `XINFO GROUPS events` — информация о consumer groups (consumers, pending, last-delivered-id)

### Задание 7. Streams vs Pub/Sub
1. Pub/Sub: fire-and-forget, нет хранения, нет consumer groups
2. Streams: хранение на диске, consumer groups, ACK, replay
3. Pub/Sub лучше: real-time notifications, chat, cache invalidation
4. Streams лучше: task queue, event sourcing, reliable messaging
5. Реализуй один и тот же сценарий на Pub/Sub и Streams: отправка уведомлений при создании заказа. Сравни поведение при падении consumer

### Задание 8. Streams из Go
1. Producer:
```go
client.XAdd(ctx, &redis.XAddArgs{
    Stream: "orders",
    Values: map[string]interface{}{
        "order_id": 123, "user_id": 42, "total": 99.99,
    },
})
```
2. Consumer с group:
```go
client.XReadGroup(ctx, &redis.XReadGroupArgs{
    Group:    "order-processors",
    Consumer: "worker-1",
    Streams:  []string{"orders", ">"},
    Count:    10,
    Block:    5 * time.Second,
})
```
3. ACK: `client.XAck(ctx, "orders", "order-processors", msg.ID)`
4. Обработка pending messages при старте consumer (recovery)
5. Graceful shutdown: прекратить чтение, обработать текущие, ACK, закрыть

### Задание 9. Streams — trimming и retention
1. `XTRIM events MAXLEN 1000` — оставить только последние 1000 записей
2. `XTRIM events MAXLEN ~ 1000` — приблизительный trim (эффективнее)
3. `XADD events MAXLEN ~ 1000 * field value` — trim при добавлении
4. `XTRIM events MINID 1718000000000-0` — удалить записи старше timestamp
5. Стратегия retention: MAXLEN для ограничения размера, MINID для ограничения по времени

### Задание 10. Паттерн: Event-driven с Streams
Реализуй в Go:
1. Event bus: несколько producer публикуют события в stream, несколько consumer groups обрабатывают
2. Сервис заказов → stream "order-events" → consumer group "notification-service" + consumer group "analytics-service"
3. Retry логика: при ошибке обработки — не ACK, через 30 сек XAUTOCLAIM + retry
4. Dead letter: после 3 retry → XADD в "order-events-dlq"
5. Мониторинг: выводи каждые 10 секунд: pending count, consumer lag, processing rate

---

## Чекпоинты готовности

- [ ] Знаю Pub/Sub: SUBSCRIBE, PUBLISH, PSUBSCRIBE
- [ ] Понимаю ограничения Pub/Sub (fire-and-forget, нет хранения)
- [ ] Умею использовать Pub/Sub из Go с graceful shutdown
- [ ] Знаю Streams: XADD, XREAD, XRANGE, XLEN
- [ ] Умею работать с consumer groups: XREADGROUP, XACK, XPENDING
- [ ] Знаю XCLAIM/XAUTOCLAIM для обработки застрявших сообщений
- [ ] Понимаю разницу Pub/Sub vs Streams и когда что использовать
- [ ] Умею реализовать надёжную обработку событий через Streams в Go
- [ ] Знаю trimming стратегии: MAXLEN, MINID
- [ ] Реализовал event-driven архитектуру на Redis Streams
