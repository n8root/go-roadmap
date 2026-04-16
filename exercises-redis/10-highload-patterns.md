# 10. Highload-паттерны

## Цель
Решать production-проблемы Redis: cache stampede, hot keys, thundering herd. Готовность к highload-системам.

---

## Задания

### Задание 1. Cache Stampede
1. Воспроизведи проблему:
```go
// 100 горутин одновременно запрашивают один ключ, которого нет в кэше
// Все 100 идут в БД
var dbCalls atomic.Int64
for i := 0; i < 100; i++ {
    go func() {
        val, _ := client.Get(ctx, "popular_key").Result()
        if errors.Is(err, redis.Nil) {
            dbCalls.Add(1)
            data := fetchFromDB() // 100 вызовов!
            client.Set(ctx, "popular_key", data, 5*time.Minute)
        }
    }()
}
```
2. Решение 1: singleflight — из 100 горутин только 1 идёт в БД:
```go
var group singleflight.Group
result, _, _ := group.Do("popular_key", func() (interface{}, error) {
    return fetchFromDB(), nil
})
```
3. Решение 2: mutex lock в Redis — `SETNX lock:popular_key 1 EX 5` — только один загружает, остальные ждут
4. Решение 3: probabilistic early expiration — обновляй кэш заранее (до истечения TTL):
```go
ttl := client.TTL(ctx, key).Val()
if ttl < 30*time.Second && rand.Float64() < 0.1 { // 10% шанс обновить
    go refreshCache(key)
}
```
5. Benchmark: 1000 concurrent requests — сравни DB calls с каждым решением

### Задание 2. Cache Penetration
1. Проблема: запросы несуществующих данных всегда пробивают кэш в БД:
```go
// user_id = -1 не существует → всегда miss → всегда запрос к БД
val := client.Get(ctx, "user:-1") // nil
db.QueryRow("SELECT * FROM users WHERE id = -1") // empty
// Ни кэш не заполняется, ни результата нет
```
2. Решение 1: кэширование null-значений:
```go
if user == nil {
    client.Set(ctx, key, "NULL", 30*time.Second) // короткий TTL для null
}
```
3. Решение 2: Bloom filter — быстрая проверка "точно не существует":
```go
import "github.com/bits-and-blooms/bloom/v3"
filter := bloom.NewWithEstimates(1000000, 0.01) // 1M elements, 1% false positive
filter.Add([]byte("user:1"))
if !filter.Test([]byte("user:-1")) { return nil } // точно не существует
```
4. Решение 3: валидация входных данных — отклоняй невалидные ID до обращения к кэшу/БД
5. Нагрузочный тест: 10 000 запросов несуществующих ключей — с защитой и без

### Задание 3. Cache Avalanche
1. Проблема: все ключи истекают одновременно → весь трафик на БД
2. Решение: staggered TTL — добавь случайный разброс:
```go
baseTTL := 5 * time.Minute
jitter := time.Duration(rand.Int63n(60)) * time.Second
client.Set(ctx, key, val, baseTTL + jitter)
```
3. Cache warming при старте: загрузи популярные данные при деплое
4. Multi-layer cache: L1 (in-memory, sync.Map) + L2 (Redis) — даже при падении Redis есть L1
5. Circuit breaker: при недоступности Redis → fallback на БД с ограничением RPS

### Задание 4. Hot Keys
1. Проблема: один ключ получает 50% всех запросов (сессия популярного пользователя, viral пост)
2. Обнаружение: `redis-cli --hotkeys` (requires LFU policy) или `OBJECT FREQ key`
3. Решение 1: локальный кэш L1 для горячих ключей (sync.Map + short TTL)
4. Решение 2: replication — несколько копий ключа с суффиксом: `hot_key:1`, `hot_key:2`, `hot_key:3` — читать из случайной
5. Решение 3: в Cluster — hash tags для распределения нагрузки

### Задание 5. Big Keys
1. Найди: `redis-cli --bigkeys` — сканирует все ключи, находит самые большие по типам
2. Проблема: SET/GET ключа 10MB блокирует Redis на время передачи
3. Проблема: DEL ключа с 1M элементов в Set — блокировка
4. Решение: разбей big key на chunks: `data:part:1`, `data:part:2`, ...
5. Решение: UNLINK вместо DEL — асинхронное удаление
6. Решение: Hash с тысячами полей → разбей на bucket хеши: `hash:0`, `hash:1` (по 100 полей каждый)
7. Мониторинг: alert при MEMORY USAGE > threshold

### Задание 6. Slow Commands
1. `SLOWLOG GET 10` — последние медленные команды
2. Настрой порог: `CONFIG SET slowlog-log-slower-than 1000` (1ms)
3. Опасные команды: `KEYS *`, `SMEMBERS` на большом Set, `HGETALL` на большом Hash
4. Замени: KEYS → SCAN, SMEMBERS → SSCAN, HGETALL → HSCAN (для больших коллекций)
5. `RENAME` — O(1), но `DEL` большого ключа — O(N). Используй UNLINK
6. Запрети опасные команды: `rename-command KEYS ""`, `rename-command FLUSHALL ""`
7. Мониторинг: dashboard со slowlog, alert при > 10 slow commands/min

### Задание 7. Connection Management
1. Пул соединений в go-redis: PoolSize, MinIdleConns, MaxIdleConns
2. `CLIENT LIST` — все подключения. Найди: idle connections, long-running commands
3. `CONFIG SET timeout 300` — закрывать idle connections через 5 мин
4. `CLIENT KILL` — принудительно закрыть проблемное соединение
5. `maxclients` — лимит. Формула: app_instances × pool_size < maxclients (с запасом)
6. PgBouncer-аналог для Redis: Twemproxy, Redis Proxy
7. Connection pooling в Go: мониторинг PoolStats(), alert при TotalConns → maxclients

### Задание 8. Graceful Degradation
1. Redis упал — приложение должно продолжать работать (медленнее, но без ошибок)
2. Circuit breaker pattern:
```go
cb := gobreaker.NewCircuitBreaker(gobreaker.Settings{
    MaxRequests: 5,
    Interval:    10 * time.Second,
    Timeout:     30 * time.Second,
})
result, err := cb.Execute(func() (interface{}, error) {
    return client.Get(ctx, key).Result()
})
```
3. Fallback chain: Redis → in-memory cache → database
4. Feature flags: отключить кэширование конкретных данных без деплоя
5. Canary deploy: новый код → 5% трафика → мониторинг hit rate → 100%

### Задание 9. Redis в микросервисах
1. Shared cache: несколько сервисов используют один Redis → namespace prefix: `svc1:key`, `svc2:key`
2. Service-local cache: каждый сервис — свой Redis → изоляция, но дублирование
3. Инвалидация across services: Pub/Sub для оповещения об изменениях
4. Distributed tracing: OpenTelemetry spans для Redis-операций across services
5. Multi-region: Redis в каждом регионе → синхронизация через application layer или CRDT

### Задание 10. Production Checklist
Создай и пройди чеклист:
1. [ ] Persistence: RDB + AOF настроены, backup в S3 каждый час
2. [ ] HA: Sentinel или Cluster настроен, failover протестирован
3. [ ] Security: auth, ACL, TLS, network isolation
4. [ ] Memory: maxmemory = 75% RAM, подходящая eviction policy
5. [ ] Monitoring: INFO metrics → Prometheus → Grafana, slowlog alerts
6. [ ] Clients: pool size настроен, timeout настроен, circuit breaker
7. [ ] Performance: no big keys, no slow commands, pipeline для batch
8. [ ] Cache patterns: cache-aside + singleflight + staggered TTL
9. [ ] Disaster recovery: tested backup restore, documented runbook
10. [ ] Load test: redis-benchmark + application benchmark, capacity planning

Для каждого пункта — реализуй, протестируй, задокументируй.

---

## Чекпоинты готовности

- [ ] Знаю cache stampede/penetration/avalanche и решения для каждого
- [ ] Умею обнаруживать и решать проблему hot keys
- [ ] Знаю как работать с big keys: обнаружение, разбиение, UNLINK
- [ ] Умею находить и устранять slow commands
- [ ] Понимаю connection management и пулинг
- [ ] Реализовал graceful degradation с circuit breaker
- [ ] Знаю паттерны Redis в микросервисах
- [ ] Прошёл production checklist
- [ ] Готов к проектированию и поддержке Redis для highload
- [ ] Имею автоматизм в решении типичных production-проблем Redis
