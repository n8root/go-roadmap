# Упражнения по Redis

Практические упражнения для Go-разработчика: от базовых команд до Sentinel/Cluster и паттернов highload.

## Запуск

```bash
# Базовый Redis
docker compose up -d redis

# С RedisInsight (GUI)
docker compose --profile tools up -d

# С Sentinel (для упражнений 09)
docker compose --profile sentinel up -d

# Подключение через redis-cli
docker exec -it redis-practice redis-cli
```

## Структура

| #  | Тема | Фокус |
|----|------|-------|
| 01 | String и базовые команды | SET, GET, INCR, TTL, EXPIRE |
| 02 | Hash, List | HSET, HGET, LPUSH, RPOP, очереди |
| 03 | Set, Sorted Set | SADD, ZADD, лидерборды, пересечения |
| 04 | TTL, eviction, memory | Политики вытеснения, управление памятью |
| 05 | Транзакции, Lua, Pipeline | MULTI/EXEC, EVAL, batch-операции |
| 06 | Pub/Sub и Streams | Каналы, consumer groups, event streaming |
| 07 | Redis из Go | go-redis, паттерны, сериализация |
| 08 | Паттерны использования | Кэш, сессии, rate limit, distributed lock |
| 09 | Persistence, Sentinel, Cluster | RDB, AOF, failover, шардирование |
| 10 | Highload-паттерны | Cache stampede, hot keys, production checklist |

Каждое упражнение содержит 10 заданий с возрастающей сложностью и чекпоинты для самопроверки.

## Подключение из Go

```go
client := redis.NewClient(&redis.Options{Addr: "localhost:6379"})
```
