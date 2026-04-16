# 05. Транзакции, Lua-скрипты, Pipeline

## Цель
Освоить атомарные операции Redis: MULTI/EXEC, Lua-скрипты для сложной логики, Pipeline для batch-операций.

---

## Задания

### Задание 1. MULTI/EXEC — основы
1. Простая транзакция:
```
MULTI
SET user:1:balance 100
SET user:2:balance 200
EXEC
```
2. Убедись что все команды выполнились или ни одна:
```
MULTI
SET key1 val1
INVALID_COMMAND  -- ошибка синтаксиса
SET key2 val2
EXEC  -- все команды отменены
```
3. `DISCARD` — отмена транзакции до EXEC
4. Ошибка runtime (не синтаксическая): INCR на строке — транзакция выполнится, но с ошибкой в одной команде
5. Redis транзакции НЕ поддерживают rollback — все команды выполняются, ошибки не откатывают остальные

### Задание 2. WATCH — оптимистическая блокировка
1. Терминал 1:
```
WATCH balance:user:1
GET balance:user:1  -- "100"
MULTI
DECRBY balance:user:1 50
INCRBY balance:user:2 50
EXEC  -- если balance не изменился — success
```
2. Терминал 2 (между GET и EXEC в T1): `SET balance:user:1 200`
3. Терминал 1: `EXEC` возвращает (nil) — транзакция отменена, данные не испорчены
4. Реализуй CAS (Compare-And-Swap) паттерн: WATCH → GET → проверка → MULTI → SET → EXEC
5. WATCH нескольких ключей: `WATCH key1 key2` — транзакция отменяется если хотя бы один изменился

### Задание 3. Lua-скрипты — основы
1. Inline скрипт: `EVAL "return 'Hello from Lua'" 0`
2. Доступ к ключам: `EVAL "return redis.call('GET', KEYS[1])" 1 mykey`
3. Аргументы: `EVAL "return redis.call('SET', KEYS[1], ARGV[1])" 1 mykey "myvalue"`
4. Условная логика:
```
EVAL "
  local current = redis.call('GET', KEYS[1])
  if current then
    return redis.call('INCR', KEYS[1])
  else
    redis.call('SET', KEYS[1], ARGV[1])
    return ARGV[1]
  end
" 1 counter 100
```
5. Атомарность: Lua-скрипт выполняется атомарно — никакая другая команда не выполнится во время скрипта

### Задание 4. Lua — distributed lock
1. Acquire lock:
```
EVAL "
  if redis.call('SET', KEYS[1], ARGV[1], 'NX', 'EX', ARGV[2]) then
    return 1
  end
  return 0
" 1 lock:resource owner_id 30
```
2. Release lock (только владелец может освободить):
```
EVAL "
  if redis.call('GET', KEYS[1]) == ARGV[1] then
    return redis.call('DEL', KEYS[1])
  end
  return 0
" 1 lock:resource owner_id
```
3. Без Lua: GET + DEL не атомарно → race condition. С Lua — атомарно
4. Extend lock (продлить TTL):
```
EVAL "
  if redis.call('GET', KEYS[1]) == ARGV[1] then
    return redis.call('EXPIRE', KEYS[1], ARGV[2])
  end
  return 0
" 1 lock:resource owner_id 30
```
5. Реализуй в Go: `AcquireLock`, `ReleaseLock`, `ExtendLock` через EVAL

### Задание 5. Lua — rate limiter
1. Fixed window:
```
EVAL "
  local current = redis.call('INCR', KEYS[1])
  if current == 1 then
    redis.call('EXPIRE', KEYS[1], ARGV[2])
  end
  if current > tonumber(ARGV[1]) then
    return 0
  end
  return 1
" 1 rate:user:42:minute 100 60
```
2. Sliding window (точный):
```
EVAL "
  local now = tonumber(ARGV[1])
  local window = tonumber(ARGV[2])
  local limit = tonumber(ARGV[3])
  redis.call('ZREMRANGEBYSCORE', KEYS[1], '-inf', now - window)
  local count = redis.call('ZCARD', KEYS[1])
  if count >= limit then return 0 end
  redis.call('ZADD', KEYS[1], now, now .. ':' .. math.random())
  redis.call('EXPIRE', KEYS[1], window)
  return 1
" 1 rate:user:42 1718000000 60 100
```
3. Token bucket: EVAL с подсчётом токенов и пополнением
4. Реализуй все три алгоритма в Go
5. Сравни производительность: fixed window vs sliding window (redis-benchmark или Go benchmark)

### Задание 6. EVALSHA и кэширование скриптов
1. `SCRIPT LOAD "return redis.call('GET', KEYS[1])"` — загрузить скрипт, получить SHA
2. `EVALSHA sha1 1 mykey` — выполнить по SHA (экономит bandwidth)
3. `SCRIPT EXISTS sha1` — проверить наличие
4. `SCRIPT FLUSH` — очистить кэш скриптов
5. В go-redis: `script := redis.NewScript(luaCode)` → `script.Run(ctx, client, keys, args)` — автоматически EVALSHA с fallback на EVAL

### Задание 7. Pipeline — основы
1. Без Pipeline (6 round-trips):
```
SET key1 val1
SET key2 val2
SET key3 val3
GET key1
GET key2
GET key3
```
2. С Pipeline (1 round-trip):
```
redis-cli --pipe <<EOF
SET key1 val1
SET key2 val2
SET key3 val3
GET key1
GET key2
GET key3
EOF
```
3. В Go:
```go
pipe := client.Pipeline()
pipe.Set(ctx, "key1", "val1", 0)
pipe.Set(ctx, "key2", "val2", 0)
get1 := pipe.Get(ctx, "key1")
cmds, err := pipe.Exec(ctx)
fmt.Println(get1.Val())
```
4. Замерь: 10 000 SET через Pipeline vs по одному — разница в скорости
5. Pipeline + транзакция: `client.TxPipeline()` — MULTI + команды + EXEC в одном round-trip

### Задание 8. Pipeline — продвинутое
1. Pipeline с условной логикой: нельзя! Pipeline не видит результаты предыдущих команд до Exec. Для условной логики — Lua
2. Размер Pipeline: 10 команд vs 1000 vs 10000 — замерь latency и throughput. Оптимум: 100-1000
3. Pipeline + error handling: некоторые команды могут вернуть ошибку, остальные — успех
4. Параллельные Pipeline из нескольких горутин
5. Pipeline для cache warming: загрузить 10 000 ключей при старте приложения

### Задание 9. Комбинация: Lua + Pipeline для сложных операций
1. Lua-скрипт для атомарного transfer:
```lua
local from_balance = tonumber(redis.call('GET', KEYS[1]))
local amount = tonumber(ARGV[1])
if from_balance >= amount then
  redis.call('DECRBY', KEYS[1], amount)
  redis.call('INCRBY', KEYS[2], amount)
  return 1
end
return 0
```
2. Pipeline для batch-операций + Lua для атомарных — когда что?
3. MULTI/EXEC vs Lua: MULTI не позволяет условную логику, Lua — позволяет
4. Benchmark: MULTI/EXEC vs Lua vs Pipeline для одинаковых операций
5. Реализуй в Go: кэш-сервис с Pipeline для batch SET/GET и Lua для атомарного UPSERT

### Задание 10. Production-паттерны
1. Idempotent operations с Lua: SETNX + обработка, атомарно
2. Circuit breaker: Lua-скрипт считает ошибки и блокирует вызовы при пороге
3. Distributed semaphore: ZADD с TTL для ограничения конкурентных операций
4. Batch invalidation: Pipeline для удаления сотен ключей кэша при обновлении
5. Реализуй всё в Go, напиши unit-тесты с miniredis (in-memory Redis для тестов):
```go
import "github.com/alicebob/miniredis/v2"
s := miniredis.RunT(t)
client := redis.NewClient(&redis.Options{Addr: s.Addr()})
```

---

## Чекпоинты готовности

- [ ] Знаю MULTI/EXEC и их ограничения (нет rollback, нет условной логики)
- [ ] Умею использовать WATCH для оптимистической блокировки
- [ ] Могу писать Lua-скрипты для атомарных операций
- [ ] Реализовал distributed lock через Lua
- [ ] Реализовал rate limiter через Lua (fixed window + sliding window)
- [ ] Знаю EVALSHA для оптимизации
- [ ] Умею использовать Pipeline из Go
- [ ] Понимаю когда Lua vs Pipeline vs MULTI/EXEC
- [ ] Могу тестировать Redis-код через miniredis
- [ ] Готов применять все паттерны в production Go-приложении
