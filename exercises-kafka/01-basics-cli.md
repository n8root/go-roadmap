# 01. Основы Kafka и CLI

## Цель
Понять архитектуру Kafka, освоить CLI-инструменты: создание топиков, отправка и чтение сообщений.

---

## Задания

### Задание 1. Запуск и проверка
1. Запусти Kafka: `docker compose up -d kafka`
2. Проверь что работает: `docker exec -it kafka kafka-broker-api-versions --bootstrap-server localhost:9092`
3. Список топиков: `docker exec -it kafka kafka-topics --list --bootstrap-server localhost:9092`
4. KRaft mode: нет ZooKeeper — Kafka сама управляет метаданными. Проверь: `docker ps` — только один контейнер
5. Логи брокера: `docker logs kafka` — найди строку "started" и CLUSTER_ID

### Задание 2. Создание топиков
1. Создай топик: `kafka-topics --create --topic my-first-topic --partitions 1 --replication-factor 1 --bootstrap-server localhost:9092`
2. Создай топик с 3 партициями: `kafka-topics --create --topic multi-partition --partitions 3 --replication-factor 1 --bootstrap-server localhost:9092`
3. Описание топика: `kafka-topics --describe --topic multi-partition --bootstrap-server localhost:9092`
   Пойми вывод: Topic, Partition, Leader, Replicas, ISR
4. Список всех топиков: `kafka-topics --list --bootstrap-server localhost:9092`
5. Удаление: `kafka-topics --delete --topic my-first-topic --bootstrap-server localhost:9092`

### Задание 3. Console Producer
1. Запусти producer: `kafka-console-producer --topic test-events --bootstrap-server localhost:9092`
2. Введи несколько сообщений (каждая строка = одно сообщение):
```
Hello Kafka
Second message
Third message
```
3. Producer с ключами: `kafka-console-producer --topic test-events --bootstrap-server localhost:9092 --property parse.key=true --property key.separator=:`
```
user1:{"event":"login"}
user2:{"event":"purchase"}
user1:{"event":"logout"}
```
4. Отправь 100 сообщений из файла: `seq 1 100 | kafka-console-producer --topic test-events --bootstrap-server localhost:9092`
5. Проверь offset: `kafka-run-class kafka.tools.GetOffsetShell --broker-list localhost:9092 --topic test-events`

### Задание 4. Console Consumer
1. Читай с начала: `kafka-console-consumer --topic test-events --from-beginning --bootstrap-server localhost:9092`
2. Читай только новые (без --from-beginning): запусти consumer → отправь сообщение в другом терминале → увидь его
3. Читай с ключами и timestamp:
```
kafka-console-consumer --topic test-events --from-beginning --bootstrap-server localhost:9092 \
  --property print.key=true --property print.timestamp=true --property key.separator=:
```
4. Из конкретной партиции: `kafka-console-consumer --topic multi-partition --partition 0 --from-beginning --bootstrap-server localhost:9092`
5. С лимитом: `--max-messages 5` — прочитать 5 сообщений и остановиться

### Задание 5. Consumer Groups через CLI
1. Consumer с группой: `kafka-console-consumer --topic test-events --group my-group --bootstrap-server localhost:9092`
2. Описание группы: `kafka-consumer-groups --describe --group my-group --bootstrap-server localhost:9092`
   Пойми: CURRENT-OFFSET, LOG-END-OFFSET, LAG
3. Запусти 2 consumer с одной группой для топика с 3 партициями — убедись что партиции распределились
4. Сброс offset: `kafka-consumer-groups --reset-offsets --group my-group --topic test-events --to-earliest --execute --bootstrap-server localhost:9092`
5. Список всех групп: `kafka-consumer-groups --list --bootstrap-server localhost:9092`

### Задание 6. Изучение топика
1. Количество сообщений: `kafka-run-class kafka.tools.GetOffsetShell --broker-list localhost:9092 --topic test-events --time -1` (latest offset)
2. `kafka-topics --describe --topic test-events --bootstrap-server localhost:9092` — Leader, Replicas, ISR
3. Конфигурация топика: `kafka-configs --describe --topic test-events --bootstrap-server localhost:9092`
4. Изменение конфигурации: `kafka-configs --alter --topic test-events --add-config retention.ms=3600000 --bootstrap-server localhost:9092`
5. `kafka-log-dirs --bootstrap-server localhost:9092 --describe --topic-list test-events` — физические директории логов

### Задание 7. Kafka UI
1. Запусти: `docker compose --profile tools up -d kafka-ui`
2. Открой http://localhost:8080 — обзор кластера
3. Создай топик через UI: имя, партиции, replication factor
4. Отправь сообщение через UI (Messages → Produce Message)
5. Просмотри сообщения в топике через UI — фильтры, поиск
6. Просмотри consumer groups через UI — lag, offset
7. Настрой топик через UI — retention, cleanup policy

### Задание 8. Формат сообщений
1. Сообщение Kafka = Record: key + value + headers + timestamp + offset + partition
2. Key: определяет партицию (hash routing). Может быть null (round-robin)
3. Value: payload. Может быть любыми байтами: JSON, Protobuf, Avro, plain text
4. Headers: metadata (key-value pairs). Пример: content-type, trace-id, retry-count
5. Timestamp: CreateTime (когда создано) или LogAppendTime (когда записано)
6. Отправь сообщение с headers: `kafka-console-producer --topic test-events --bootstrap-server localhost:9092 --property parse.headers=true --property headers.delimiter=\| --property headers.separator=,` (ограниченная поддержка в CLI)

### Задание 9. Несколько топиков
1. Создай топики для e-commerce:
   - `orders.created` (6 партиций)
   - `orders.paid` (3 партиции)
   - `orders.shipped` (3 партиции)
   - `notifications.email` (3 партиции)
   - `notifications.push` (3 партиции)
2. Для каждого определи: почему именно такое количество партиций?
3. Consumer из нескольких топиков: `kafka-console-consumer --whitelist "orders.*" --bootstrap-server localhost:9092`
4. Отправь события в каждый топик
5. Проверь, что consumer с whitelist получает всё

### Задание 10. Понимание архитектуры
Ответь на вопросы и проверь через CLI:
1. Что произойдёт если отправить сообщение в несуществующий топик? (auto.create.topics.enable)
2. Куда физически сохраняются данные? (`docker exec kafka ls /var/lib/kafka/data/`)
3. Что такое segment? Найди файлы .log и .index в директории партиции
4. Что происходит с offset при перезапуске Kafka? (данные на volume, offset сохраняется)
5. Сколько сообщений можно хранить? (зависит от retention.bytes и retention.ms)
6. Создай топик, вставь данные, перезапусти Kafka, прочитай — данные на месте
7. `docker exec kafka cat /var/lib/kafka/data/test-events-0/00000000000000000000.log | strings` — увидь содержимое сегмента
8. Retention: настрой 1 минуту, подожди, проверь что старые данные удалены
9. Зарисуй архитектуру: broker, topic, partition, segment, producer, consumer, consumer group
10. Объясни: почему Kafka быстрая (sequential I/O, zero-copy, page cache, batch)

---

## Чекпоинты готовности

- [ ] Умею запускать Kafka через Docker (KRaft mode)
- [ ] Знаю CLI: kafka-topics, kafka-console-producer, kafka-console-consumer
- [ ] Умею создавать топики с нужным количеством партиций
- [ ] Понимаю формат сообщения: key, value, headers, timestamp, offset
- [ ] Знаю consumer groups: describe, reset offsets, LAG
- [ ] Умею работать с kafka-ui
- [ ] Понимаю физическое хранение: segments, .log, .index
- [ ] Знаю retention и его настройку
- [ ] Понимаю архитектуру: broker, topic, partition, producer, consumer
- [ ] Знаю почему Kafka быстрая
