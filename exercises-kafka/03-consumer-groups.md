# 03. Consumer Groups

## Цель
Глубоко понять Consumer Groups: балансировка партиций, ребалансировка, управление offset, at-least-once семантика.

---

## Задания

### Задание 1. Consumer Group — основы
1. Запусти consumer с группой: `kafka-console-consumer --topic test-events --group group-1 --bootstrap-server localhost:9092`
2. Отправь 10 сообщений → consumer получает все
3. Проверь offset: `kafka-consumer-groups --describe --group group-1 --bootstrap-server localhost:9092`
4. Останови consumer, отправь ещё 10 → запусти consumer → он получит только новые (offset сохранён)
5. Покажи LAG: разница между LOG-END-OFFSET и CURRENT-OFFSET

### Задание 2. Распределение партиций
Топик `orders` с 6 партициями:
1. 1 consumer → получает все 6 партиций
2. 2 consumer (одна группа) → каждый получает по 3 партиции
3. 3 consumer → по 2 партиции
4. 6 consumer → по 1 партиции
5. 7 consumer → 6 получают по 1, 1 простаивает
6. Для каждого случая: `kafka-consumer-groups --describe --group ...` — увидь назначение

### Задание 3. Ребалансировка
1. Запусти 3 consumer с одной группой для 6 партиций (по 2 каждому)
2. Останови 1 consumer → ребалансировка → 2 оставшихся получают по 3
3. Верни consumer → ребалансировка → снова по 2
4. Во время ребалансировки обработка останавливается (пауза). Замерь время
5. `group.initial.rebalance.delay.ms` — задержка перед первой ребалансировкой (для batch join consumers)

### Задание 4. Стратегии назначения
1. **Range**: партиции делятся равными диапазонами. P0-P1-P2 → C1, P3-P4-P5 → C2
2. **RoundRobin**: партиции по кругу. P0→C1, P1→C2, P2→C1, P3→C2...
3. **Sticky**: минимизирует перемещения при ребалансировке
4. **CooperativeSticky**: инкрементальная ребалансировка — не останавливает обработку полностью
5. Для каждой стратегии: в чём преимущество? Когда использовать?

### Задание 5. Offset Management
1. `auto.offset.reset`:
   - `earliest` — если нет сохранённого offset, начать с начала
   - `latest` — если нет сохранённого offset, начать с конца (только новые)
   - `none` — ошибка, если нет сохранённого offset
2. Auto-commit: `enable.auto.commit=true`, `auto.commit.interval.ms=5000` — offset коммитится каждые 5 сек
3. Проблема auto-commit: consumer обработал сообщение, но ещё не закоммитил → crash → повторная обработка (at-least-once)
4. Manual commit: вызывай commit явно после обработки → ровно at-least-once
5. Commit per message vs commit per batch: первый — надёжнее, второй — быстрее

### Задание 6. Reset Offset
1. К началу: `kafka-consumer-groups --reset-offsets --group group-1 --topic test-events --to-earliest --execute --bootstrap-server localhost:9092`
2. К концу: `--to-latest`
3. К конкретному offset: `--to-offset 100`
4. К конкретному timestamp: `--to-datetime 2024-06-15T00:00:00.000`
5. Сдвиг: `--shift-by -10` (назад на 10 сообщений)
6. Use case: баг в consumer → исправил → replay данных через reset offset

### Задание 7. Pub/Sub через Consumer Groups
1. Одна группа = Queue (point-to-point): каждое сообщение одному consumer
2. Несколько групп = Pub/Sub: каждая группа получает все сообщения
3. Создай 2 группы: `notification-group` и `analytics-group`
4. Отправь 10 сообщений → оба consumer (разные группы) получают все 10
5. Добавь 2 consumer в `notification-group` → сообщения делятся между ними (Queue), но `analytics-group` всё ещё получает все

### Задание 8. Monitoring Consumer Groups
1. `kafka-consumer-groups --describe --group group-1 --bootstrap-server localhost:9092` — основная команда
2. Поля: GROUP, TOPIC, PARTITION, CURRENT-OFFSET, LOG-END-OFFSET, LAG, CONSUMER-ID, HOST, CLIENT-ID
3. LAG > 0 → consumer отстаёт. LAG растёт → consumer не справляется с нагрузкой
4. Решение при росте LAG: добавить consumer (если есть свободные партиции) или увеличить скорость обработки
5. Автоматизируй: скрипт, который проверяет LAG каждые 30 сек и выводит alert если LAG > порог

### Задание 9. Multiple Topics in One Group
1. Consumer подписывается на несколько топиков: `--topic orders,notifications`
2. Партиции ВСЕХ топиков распределяются между consumer группы
3. Topic pattern: `--whitelist "orders.*"` — подписка на все топики, matching pattern
4. Риск: разные топики с разным количеством партиций → неравномерная нагрузка
5. Best practice: отдельная consumer group для каждого набора связанных топиков

### Задание 10. Consumer Group в Go
Реализуй:
1. Consumer с auto-commit (простой):
```go
r := kafka.NewReader(kafka.ReaderConfig{
    Brokers: []string{"localhost:9092"},
    GroupID: "my-group",
    Topic:   "test-events",
})
for {
    msg, err := r.ReadMessage(ctx) // auto-commit
    process(msg)
}
```
2. Consumer с manual commit:
```go
msg, _ := r.FetchMessage(ctx) // НЕ коммитит
process(msg)
r.CommitMessages(ctx, msg) // commit после обработки
```
3. Batch commit: обработай 100 сообщений → commit последнего (все предыдущие тоже закоммичены)
4. Обработка ребалансировки: логируй назначение/отзыв партиций
5. Тест: 3 горутины с одним GroupID → отправь 100 сообщений → проверь что каждое обработано ровно один раз

---

## Чекпоинты готовности

- [ ] Понимаю Consumer Group: одна группа = queue, несколько групп = pub/sub
- [ ] Знаю как партиции распределяются между consumer в группе
- [ ] Понимаю ребалансировку: когда происходит, последствия, стратегии
- [ ] Знаю auto.offset.reset: earliest, latest, none
- [ ] Понимаю auto-commit vs manual commit
- [ ] Умею reset offset через CLI
- [ ] Могу мониторить consumer groups: LAG, offset
- [ ] Знаю когда подписываться на несколько топиков
- [ ] Умею реализовать consumer с manual commit в Go
- [ ] Понимаю at-least-once семантику и как обеспечить idempotency
