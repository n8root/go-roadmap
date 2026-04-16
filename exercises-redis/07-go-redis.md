# 07. Redis из Go

## Цель
Освоить go-redis на production-уровне: подключение, пул, сериализация, тестирование, error handling.

---

## Задания

### Задание 1. Подключение и базовые операции
1. Установи go-redis: `go get github.com/redis/go-redis/v9`
2. Подключение:
```go
client := redis.NewClient(&redis.Options{
    Addr:     "localhost:6379",
    Password: "",
    DB:       0,
})
if err := client.Ping(ctx).Err(); err != nil {
    log.Fatal(err)
}
defer client.Close()
```
3. SET/GET: `client.Set(ctx, "key", "value", 5*time.Minute)`, `val, err := client.Get(ctx, "key").Result()`
4. Обработка redis.Nil: `if errors.Is(err, redis.Nil) { /* ключ не найден */ }`
5. Del, Exists, Expire, TTL — выполни каждую операцию

### Задание 2. Работа с типами данных из Go
1. Hash:
```go
client.HSet(ctx, "user:1", map[string]interface{}{
    "name": "Alice", "email": "alice@test.com", "age": 30,
})
result, _ := client.HGetAll(ctx, "user:1").Result()
```
2. List: `RPush`, `LPop`, `LRange`, `BLPop` (блокирующий)
3. Set: `SAdd`, `SMembers`, `SIsMember`, `SInter`
4. Sorted Set: `ZAdd`, `ZRangeWithScores`, `ZRevRangeWithScores`, `ZRank`, `ZIncrBy`
5. Для каждого типа — создай 100 записей и прочитай их

### Задание 3. Сериализация структур
1. JSON-сериализация:
```go
type User struct {
    ID    int64  `json:"id"`
    Name  string `json:"name"`
    Email string `json:"email"`
}
data, _ := json.Marshal(user)
client.Set(ctx, "user:1", data, 0)
var u User
val, _ := client.Get(ctx, "user:1").Bytes()
json.Unmarshal(val, &u)
```
2. Hash маппинг (без сериализации): HSet с map → HGetAll → ручной маппинг в struct
3. MessagePack: `go get github.com/vmihailenco/msgpack/v5` — компактнее JSON. Сравни размер
4. Protobuf: определи proto-файл, сериализуй через proto.Marshal. Сравни размер и скорость с JSON
5. Benchmark: `testing.B` — сравни JSON vs msgpack vs protobuf: скорость маршалинга и размер

### Задание 4. Pipeline и Tx из Go
1. Pipeline:
```go
pipe := client.Pipeline()
for i := 0; i < 1000; i++ {
    pipe.Set(ctx, fmt.Sprintf("key:%d", i), "value", 0)
}
cmds, err := pipe.Exec(ctx)
```
2. TxPipeline (MULTI/EXEC):
```go
pipe := client.TxPipeline()
pipe.Set(ctx, "key1", "val1", 0)
pipe.IncrBy(ctx, "counter", 1)
cmds, err := pipe.Exec(ctx)
```
3. Watch (оптимистическая транзакция):
```go
err := client.Watch(ctx, func(tx *redis.Tx) error {
    val, _ := tx.Get(ctx, "balance").Int64()
    _, err := tx.TxPipelined(ctx, func(pipe redis.Pipeliner) error {
        pipe.Set(ctx, "balance", val-100, 0)
        return nil
    })
    return err
}, "balance")
```
4. Retry на Watch: при конфликте Watch возвращает redis.TxFailedErr — повтори
5. Benchmark: Pipeline 1000 SET vs последовательные SET — измерь разницу

### Задание 5. Lua-скрипты из Go
1. Базовый скрипт:
```go
script := redis.NewScript(`
    local current = redis.call('GET', KEYS[1])
    if not current then
        redis.call('SET', KEYS[1], ARGV[1])
        return ARGV[1]
    end
    return current
`)
result, err := script.Run(ctx, client, []string{"mykey"}, "default_value").Result()
```
2. Distributed lock через Lua (из упражнения 05)
3. Rate limiter через Lua
4. Скрипт кэширует SHA автоматически (EVALSHA → fallback EVAL)
5. Тест: script.Run в miniredis — проверь что Lua работает в тестах

### Задание 6. Connection Pool
1. Настройка пула:
```go
client := redis.NewClient(&redis.Options{
    Addr:         "localhost:6379",
    PoolSize:     20,
    MinIdleConns: 5,
    PoolTimeout:  30 * time.Second,
    DialTimeout:  5 * time.Second,
    ReadTimeout:  3 * time.Second,
    WriteTimeout: 3 * time.Second,
})
```
2. Мониторинг пула: `stats := client.PoolStats()` — Hits, Misses, Timeouts, TotalConns, IdleConns
3. Тест: 100 горутин делают запросы с PoolSize=5 — наблюдай Timeouts и Misses
4. Оптимальный PoolSize: обычно = число горутин, которые одновременно работают с Redis
5. Graceful shutdown: `client.Close()` ждёт завершения активных запросов

### Задание 7. Error handling
1. Типы ошибок:
   - `redis.Nil` — ключ не найден (не ошибка приложения)
   - Network error — Redis недоступен
   - Timeout — превышен таймаут
   - `redis.TxFailedErr` — конфликт WATCH
2. Обёртка с retry:
```go
func withRetry(ctx context.Context, fn func() error, maxRetries int) error {
    for i := 0; i < maxRetries; i++ {
        err := fn()
        if err == nil { return nil }
        if errors.Is(err, redis.Nil) { return err }
        time.Sleep(time.Duration(i*100) * time.Millisecond)
    }
    return fmt.Errorf("max retries exceeded")
}
```
3. Circuit breaker: после N ошибок подряд — не обращаться к Redis, fallback на БД
4. Обработка таймаутов: context.WithTimeout для каждой операции
5. Логирование: обёртка, которая логирует медленные команды (> 100ms)

### Задание 8. Тестирование с miniredis
1. Установи: `go get github.com/alicebob/miniredis/v2`
2. Базовый тест:
```go
func TestCache(t *testing.T) {
    s := miniredis.RunT(t)
    client := redis.NewClient(&redis.Options{Addr: s.Addr()})
    // ... test logic ...
}
```
3. Тест TTL: `s.FastForward(5 * time.Minute)` — перемотка времени
4. Тест Lua-скриптов — miniredis поддерживает EVAL
5. Тест Pipeline, Hash, List, Set, Sorted Set — напиши тесты для каждого типа

### Задание 9. Кэш-слой для Go-приложения
Реализуй generic cache layer:
```go
type Cache[T any] struct {
    client *redis.Client
    prefix string
    ttl    time.Duration
}

func (c *Cache[T]) Get(ctx context.Context, key string) (T, error)
func (c *Cache[T]) Set(ctx context.Context, key string, value T) error
func (c *Cache[T]) Delete(ctx context.Context, key string) error
func (c *Cache[T]) GetOrSet(ctx context.Context, key string, fn func() (T, error)) (T, error)
```
1. Get: Redis → десериализация → return
2. Set: сериализация → Redis с TTL
3. GetOrSet: Get → если miss → fn() → Set → return (cache-aside)
4. Singleflight: `golang.org/x/sync/singleflight` для предотвращения cache stampede
5. Тесты через miniredis

### Задание 10. Production-ready Redis client
Собери production-ready обёртку:
1. Structured logging: все операции логируются (key, duration, error)
2. Metrics: prometheus counters для hits, misses, errors, latency histogram
3. Health check: `Ping()` в readiness probe
4. Graceful shutdown
5. Circuit breaker: `github.com/sony/gobreaker` — fallback при недоступности Redis
6. Retry с exponential backoff
7. Connection pool monitoring
8. Tracing: OpenTelemetry spans для Redis-операций
9. Универсальный интерфейс (для замены на другой cache store)
10. Полный набор тестов

---

## Чекпоинты готовности

- [ ] Умею подключаться к Redis из Go и обрабатывать ошибки
- [ ] Работаю со всеми типами данных из Go
- [ ] Знаю сериализацию: JSON, msgpack, protobuf — и когда что
- [ ] Умею использовать Pipeline и Watch из Go
- [ ] Могу выполнять Lua-скрипты через go-redis
- [ ] Знаю настройку connection pool и мониторинг
- [ ] Правильно обрабатываю ошибки: redis.Nil, timeout, network
- [ ] Тестирую Redis-код через miniredis
- [ ] Реализовал generic cache layer с singleflight
- [ ] Готов к production: логирование, метрики, circuit breaker
