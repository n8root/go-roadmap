# 08. Паттерны использования Redis

## Цель
Довести до автоматизма основные production-паттерны: кэширование, сессии, rate limiting, distributed lock, очереди.

---

## Задания

### Задание 1. Cache-Aside (Lazy Loading)
Реализуй в Go полный цикл:
1. `GetUser(id)`: Redis GET → if miss → PostgreSQL SELECT → Redis SET (TTL 5 min) → return
2. `UpdateUser(id, data)`: PostgreSQL UPDATE → Redis DEL (инвалидация)
3. `DeleteUser(id)`: PostgreSQL DELETE → Redis DEL
4. Инвалидация списков: при изменении пользователя инвалидируй `users:list:*` (через SCAN + DEL)
5. Тест: создай пользователя → GET (miss, 500ms) → GET (hit, <1ms) → UPDATE → GET (miss, 500ms)
6. Замерь hit rate: добавь middleware, считающий hits/misses
7. Singleflight: `golang.org/x/sync/singleflight` — 100 одновременных GET на один ключ → только 1 запрос к БД
8. Stale-while-revalidate: при miss верни stale данные, а в фоне обнови
9. Тёплый кэш: при старте приложения загрузи 100 популярных записей
10. Benchmark: API с кэшем vs без — замерь RPS через wrk

### Задание 2. Сессии пользователей
1. Создай сессию при логине:
```go
token := uuid.New().String()
client.HSet(ctx, "session:"+token, map[string]interface{}{
    "user_id": 42, "role": "admin", "ip": "1.2.3.4",
    "created_at": time.Now().Unix(),
})
client.Expire(ctx, "session:"+token, 24*time.Hour)
```
2. Middleware: извлечь token из cookie → `HGetAll("session:"+token)` → добавить user_id в context
3. Logout: `DEL session:token`
4. Продление: при каждом запросе `EXPIRE session:token 24h` (sliding expiration)
5. Список активных сессий пользователя: `SADD user:42:sessions token1 token2`
6. Logout all devices: получить все токены из Set → DEL каждый → DEL Set
7. Ограничение: максимум 5 сессий — при создании 6-й удалить самую старую
8. Secure: храни IP и User-Agent, проверяй при каждом запросе
9. Тест: создай 1000 сессий, прочитай, удали — замерь скорость
10. Сравни с JWT: Redis сессии отзываемы мгновенно, JWT — нет

### Задание 3. Rate Limiting
1. Fixed window counter:
```go
func IsAllowed(ctx context.Context, key string, limit int, window time.Duration) bool {
    pipe := client.Pipeline()
    incr := pipe.Incr(ctx, key)
    pipe.Expire(ctx, key, window)
    pipe.Exec(ctx)
    return incr.Val() <= int64(limit)
}
```
2. Sliding window (Sorted Set): точнее, но дороже. Реализуй
3. Token bucket: начальные токены, пополнение со временем
4. HTTP middleware: 429 Too Many Requests + Retry-After header
5. Per-user и per-IP rate limiting
6. Разные лимиты для разных эндпоинтов: /api/search — 10/min, /api/data — 100/min
7. Distributed rate limiting: работает across multiple app instances
8. Graceful degradation: если Redis недоступен — пропускать (fail open) или блокировать (fail closed)?
9. Тест: запусти 200 запросов/сек при лимите 100/мин — проверь что лишние отклоняются
10. Мониторинг: логируй rejected requests, dashboard для rate limit hits

### Задание 4. Distributed Lock
1. Простой lock: `SET lock:resource owner NX EX 30`
2. Unlock через Lua (проверка owner):
```go
unlockScript := redis.NewScript(`
    if redis.call("GET", KEYS[1]) == ARGV[1] then
        return redis.call("DEL", KEYS[1])
    end
    return 0
`)
```
3. Retry с backoff: если lock занят — подожди + retry (exponential backoff)
4. Lock extension: фоновая горутина продлевает lock пока работа идёт
5. Таймаут: если не получил lock за 10 сек — ошибка
6. Reentrant lock: один и тот же owner может повторно захватить (INCR + DECR)
7. Read-write lock: множественные читатели, один писатель
8. Тест: 10 горутин пытаются захватить один lock — только одна успешно
9. Сравни с advisory lock в PostgreSQL — когда что?
10. Redlock: алгоритм для Redis Cluster (описание + простая имплементация)

### Задание 5. Лидерборд
Реализуй API для игрового лидерборда:
1. `UpdateScore(playerID, score)` → ZADD
2. `GetTopN(n)` → ZREVRANGE WITHSCORES
3. `GetRank(playerID)` → ZREVRANK + ZSCORE
4. `GetAroundPlayer(playerID, count)` → ZREVRANK → ZREVRANGE rank-count..rank+count
5. Weekly reset: RENAME + новый ZADD
6. All-time best: ZUNIONSTORE с AGGREGATE MAX
7. Multiple leaderboards: по уровню, по региону, по друзьям (ZINTERSTORE)
8. Пагинация: GetPage(page, pageSize)
9. Нагрузочный тест: 100 000 игроков, 1000 обновлений/сек
10. API: HTTP endpoints для каждой операции

### Задание 6. Очередь задач
1. Простая FIFO: RPUSH + BLPOP
2. Надёжная очередь: RPOPLPUSH в processing → обработка → LREM
3. Retry: при ошибке — RPUSH обратно, счётчик попыток в Hash
4. Dead Letter Queue: после N retry → RPUSH в dlq
5. Приоритетная: BRPOP от high, medium, low (первый непустой)
6. Delayed: Sorted Set + score=executeAt + worker, polling каждую секунду
7. Multiple workers: несколько горутин-consumer
8. Graceful shutdown: WaitGroup для завершения текущих задач
9. Мониторинг: LLEN для размера очереди, оповещение если > порог
10. Benchmark: throughput — сколько задач/сек обрабатывает один worker?

### Задание 7. Кэширование HTTP-ответов
1. Middleware: ключ = `cache:GET:/api/users?page=1`, значение = response body + headers
2. TTL по типу ресурса: списки — 2 мин, детали — 10 мин, статика — 1 час
3. Conditional requests: ETag из Redis → If-None-Match → 304 Not Modified
4. Cache invalidation patterns: exact key, prefix (SCAN), tag-based
5. Vary header: разный кэш для разных Accept-Language
6. Сжатие: gzip response перед сохранением в Redis
7. Cache warming: при деплое — прогрей популярные страницы
8. Bypass: query param `?nocache=1` для отладки
9. Metrics: response time с кэшем vs без, hit rate по endpoint
10. Тест: AB-тестирование с Apache Bench — RPS с кэшем vs без

### Задание 8. Геолокация (GEO)
1. `GEOADD locations 37.6173 55.7558 "Moscow" 30.3158 59.9343 "Saint-Petersburg"`
2. `GEODIST locations "Moscow" "Saint-Petersburg" km` — расстояние
3. `GEOSEARCH locations FROMMEMBER "Moscow" BYRADIUS 700 km ASC` — города в радиусе
4. `GEOSEARCH locations FROMLONLAT 37.6 55.7 BYBOX 100 100 km` — города в прямоугольнике
5. Реализуй в Go: "найти ближайшие N магазинов к координатам пользователя"
6. Обнови координаты курьера каждые 5 сек → GEOADD
7. Найди все заказы в радиусе от курьера → GEOSEARCH
8. Реализуй геозоны: при обновлении координат проверь, в какую зону попал объект
9. Benchmark: 100 000 точек, GEOSEARCH по радиусу — скорость?
10. Комбинация: GEO + Sorted Set для ранжирования по расстоянию + рейтингу

### Задание 9. Инвалидация кэша
Реализуй разные стратегии:
1. TTL-based: самый простой, данные устаревают через N секунд
2. Event-based: при UPDATE в PostgreSQL → публикуй в Redis Pub/Sub → subscriber инвалидирует
3. Tag-based: `SADD tag:users cache:user:1 cache:user:2` → при инвалидации тега — удалить все связанные ключи
4. Version-based: ключ = `cache:v3:users:list` → при изменении инкремент версии → старые ключи протухнут
5. Write-through: при записи в БД — сразу обновить кэш (не удалить)
6. Сравни подходы: задержка, сложность, consistency
7. Проблема: DELETE key между чтением из БД и SET → stale данные. Решение?
8. Проблема: множественные инстансы → local cache + Redis → двойная инвалидация
9. Реализуй event-based через PostgreSQL LISTEN/NOTIFY → Go → Redis DEL
10. Тест: создай race condition при инвалидации, реши через Lua или singleflight

### Задание 10. Мониторинг и observability
1. `INFO` — полная статистика Redis
2. `INFO memory` — used_memory, fragmentation_ratio, evicted_keys
3. `INFO stats` — keyspace_hits, keyspace_misses → hit_rate = hits / (hits + misses)
4. `SLOWLOG GET 10` — последние 10 медленных команд
5. `CLIENT LIST` — все подключённые клиенты
6. `MONITOR` — real-time все команды (только для debug!)
7. `LATENCY LATEST` — измерение задержки событий
8. Напиши Go-service, который каждые 30 сек собирает метрики и выводит dashboard
9. Prometheus exporter: используй `oliver006/redis_exporter` или напиши свой
10. Алерты: memory > 80%, hit_rate < 90%, evicted_keys > 0 (для non-cache), connected_clients > 80%

---

## Чекпоинты готовности

- [ ] Реализовал cache-aside с singleflight и stale-while-revalidate
- [ ] Реализовал сессии через Hash с sliding expiration
- [ ] Реализовал rate limiter (fixed window + sliding window)
- [ ] Реализовал distributed lock с Lua и retry
- [ ] Реализовал лидерборд с пагинацией
- [ ] Реализовал очередь задач с retry и DLQ
- [ ] Знаю GEO-команды и их применение
- [ ] Понимаю стратегии инвалидации кэша и их trade-offs
- [ ] Умею мониторить Redis: INFO, SLOWLOG, CLIENT LIST
- [ ] Все паттерны реализованы в Go и покрыты тестами
