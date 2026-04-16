# Упражнения по Apache Kafka

Практические упражнения для Go-разработчика: от основ messaging до event-driven архитектуры и stream processing.

## Запуск

```bash
# Kafka (KRaft, без ZooKeeper)
docker compose up -d kafka

# С kafka-ui (GUI)
docker compose --profile tools up -d

# Создание топиков
docker compose --profile init up kafka-init

# Кластер (3 брокера)
docker compose --profile cluster up -d

# CLI-инструменты (внутри контейнера kafka)
docker exec -it kafka bash

# Список топиков
kafka-topics --list --bootstrap-server localhost:9092

# Console producer
kafka-console-producer --topic test-events --bootstrap-server localhost:9092

# Console consumer
kafka-console-consumer --topic test-events --from-beginning --bootstrap-server localhost:9092
```

## Структура

| #  | Тема | Фокус |
|----|------|-------|
| 01 | Основы и CLI | Топики, producer/consumer через CLI |
| 02 | Партиции и ключи | Распределение, порядок, routing |
| 03 | Consumer Groups | Балансировка, ребалансировка, offset |
| 04 | Go Producer | kafka-go, сериализация, batch, acks |
| 05 | Go Consumer | Reader, commit, graceful shutdown |
| 06 | Надёжность | Retry, DLQ, idempotency, exactly-once |
| 07 | Конфигурация и retention | Retention, compaction, настройки |
| 08 | Event-driven паттерны | Event sourcing, CQRS, Saga |
| 09 | Stream Processing | Агрегация, windowing, stateful processing |
| 10 | Highload и production | Мониторинг, масштабирование, production checklist |

Каждое упражнение содержит 10 заданий с возрастающей сложностью и чекпоинты для самопроверки.

## Go-библиотека

```go
go get github.com/segmentio/kafka-go
```
