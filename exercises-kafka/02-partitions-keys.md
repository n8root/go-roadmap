# 02. Партиции и ключи

## Цель
Глубоко понять партиционирование: распределение данных, routing по ключам, гарантии порядка.

---

## Задания

### Задание 1. Round-robin без ключа
1. Создай топик с 3 партициями: `orders-test` (3 partitions)
2. Отправь 30 сообщений БЕЗ ключа через console-producer
3. Прочитай каждую партицию отдельно:
```bash
kafka-console-consumer --topic orders-test --partition 0 --from-beginning --bootstrap-server localhost:9092
kafka-console-consumer --topic orders-test --partition 1 --from-beginning --bootstrap-server localhost:9092
kafka-console-consumer --topic orders-test --partition 2 --from-beginning --bootstrap-server localhost:9092
```
4. Убедись: сообщения распределены примерно поровну (round-robin или sticky partitioner)
5. Порядок: между партициями порядок НЕ гарантирован. Внутри каждой партиции — гарантирован

### Задание 2. Routing по ключу
1. Отправь сообщения с ключами (3 разных ключа, по 10 сообщений на каждый):
```
user-1:event1
user-1:event2
...
user-2:event1
...
user-3:event1
```
2. Прочитай каждую партицию — убедись что все сообщения с одним ключом в одной партиции
3. Формула: `partition = hash(key) % num_partitions` (murmur2 hash)
4. Вычисли вручную: `kafka-run-class org.apache.kafka.clients.producer.internals.DefaultPartitioner` — или посмотри в какую партицию попал каждый ключ
5. Добавь больше ключей — некоторые попадут в одну партицию (коллизии хешей)

### Задание 3. Порядок сообщений
1. Отправь для user-1: event1, event2, event3, event4, event5
2. Прочитай — порядок сохранён (все в одной партиции)
3. Отправь для разных ключей (user-1 и user-2) чередуя — в consumer порядок МЕЖДУ пользователями не гарантирован
4. Сценарий: заказ пользователя: Created → Paid → Shipped → Delivered. Ключ = order_id — порядок гарантирован
5. Anti-pattern: ключ = random UUID → каждое сообщение в случайную партицию → нет гарантий порядка для одной сущности

### Задание 4. Выбор ключа сообщения
Для каждого сценария определи оптимальный ключ:
1. Действия пользователя (login, purchase, logout) → ключ: `user_id` (все события пользователя упорядочены)
2. Обработка заказа (created, paid, shipped) → ключ: `order_id` (lifecycle заказа упорядочен)
3. Логирование → ключ: `null` или `service_name` (порядок не критичен, нужно равномерное распределение)
4. IoT-данные с устройств → ключ: `device_id` (данные устройства упорядочены)
5. Финансовые транзакции → ключ: `account_id` (все операции по счёту последовательны)

### Задание 5. Количество партиций
1. Правило: partitions >= max_consumers_in_group. Объясни почему
2. Слишком мало партиций: 1 партиция → 1 consumer → нет параллелизма
3. Слишком много: 1000 партиций для 3 consumer → большинство пусты, overhead на метаданные
4. Расчёт: 10 000 msg/sec, обработка 1 msg = 10ms → 1 consumer обработает 100 msg/sec → нужно 100 consumers → 100+ партиций
5. Нельзя уменьшить количество партиций после создания! Можно только увеличить (но сломается key routing)

### Задание 6. Добавление партиций
1. Текущее состояние: 3 партиции, ключи user-1/2/3 в конкретных партициях
2. Увеличь: `kafka-topics --alter --topic orders-test --partitions 6 --bootstrap-server localhost:9092`
3. Отправь те же ключи — некоторые попадут в ДРУГИЕ партиции (hash % 6 != hash % 3)
4. Проблема: user-1 события теперь в двух разных партициях → порядок нарушен
5. Вывод: никогда не меняй количество партиций в production для топиков с key-routing. Планируй заранее

### Задание 7. Custom Partitioner
1. Default partitioner: murmur2(key) % partitions
2. Сценарий: 90% сообщений от 10% пользователей → неравномерная нагрузка на партиции (hot partition)
3. Решение: custom partitioner — по user_id % partitions (более равномерно) или по географии
4. В kafka-go:
```go
w := kafka.Writer{
    Balancer: &kafka.Hash{}, // default
    // или kafka.RoundRobin{}, kafka.LeastBytes{}, kafka.CRC32Balancer{}
}
```
5. Реализуй custom balancer: по первому байту ключа → конкретная партиция

### Задание 8. Compacted Topics
1. Создай compacted topic: `kafka-topics --create --topic user-profiles --partitions 3 --config cleanup.policy=compact --bootstrap-server localhost:9092`
2. Отправь несколько значений с одинаковым ключом:
```
user-1:{"name":"Alice","age":30}
user-1:{"name":"Alice","age":31}
user-1:{"name":"Alice","age":32}
```
3. После compaction останется только последнее значение для каждого ключа
4. Use cases: текущее состояние пользователя, конфигурация, changelog
5. Tombstone: отправь сообщение с key=user-1 и value=null → ключ будет удалён при compaction

### Задание 9. Partitions и replication
1. Запусти кластер: `docker compose --profile cluster up -d`
2. Создай топик: `--partitions 3 --replication-factor 2`
3. `kafka-topics --describe` — для каждой партиции: Leader, Replicas, ISR
4. Leader: обрабатывает read/write. Replicas: хранят копию. ISR: синхронные реплики
5. Останови один брокер → лидер перевыбирается → данные не потеряны (если были ISR)

### Задание 10. Проектирование топиков
Спроектируй топики для e-commerce системы:
1. Определи события: UserRegistered, OrderCreated, PaymentProcessed, ItemShipped, ReviewPosted
2. Для каждого события: топик, ключ, количество партиций, retention, cleanup.policy
3. Обоснуй: одно событие = один топик vs все события в один топик с type-header
4. Naming convention: `domain.entity.action` (orders.order.created) или `domain.action` (orders.created)
5. Версионирование: что делать при изменении формата сообщения? (v1, v2 в header или новый топик)
6. Capacity planning: 100 000 заказов/день → сколько партиций? При среднем размере 1KB → сколько storage?
7. Retention: заказы — 30 дней, аналитика — 7 дней, audit — 1 год
8. DLQ для каждого consumer group или глобальный?
9. Нарисуй схему: топики, producer-сервисы, consumer-сервисы, направления потоков
10. Документируй архитектуру с обоснованием каждого решения

---

## Чекпоинты готовности

- [ ] Понимаю round-robin распределение без ключа
- [ ] Знаю как работает key-based routing: hash(key) % partitions
- [ ] Понимаю гарантии порядка: только в пределах одной партиции
- [ ] Умею выбрать правильный ключ для сценария
- [ ] Знаю как рассчитать количество партиций
- [ ] Понимаю последствия изменения количества партиций
- [ ] Знаю compacted topics и их use cases
- [ ] Понимаю replication: Leader, Replicas, ISR
- [ ] Могу спроектировать топики для production-системы
- [ ] Знаю naming conventions и best practices
