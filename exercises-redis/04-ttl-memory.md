# 04. TTL, eviction и управление памятью

## Цель
Понять как Redis управляет памятью, политики вытеснения, мониторинг. Уметь настроить Redis для production.

---

## Задания

### Задание 1. TTL в деталях
1. Создай 10 ключей с разными TTL: 10s, 30s, 60s, 120s, 300s
2. Мониторь через цикл: `while true; do redis-cli TTL key; sleep 5; done`
3. `OBJECT IDLETIME key` — сколько секунд ключ не запрашивался (для LRU)
4. `OBJECT FREQ key` — частота доступа (для LFU, Redis 4.0+)
5. `DEBUG SLEEP 0` + `OBJECT HELP` — изучи все подкоманды OBJECT

### Задание 2. Maxmemory и политики вытеснения
1. Настрой: `CONFIG SET maxmemory 10mb` (через redis-cli)
2. `CONFIG SET maxmemory-policy allkeys-lru`
3. Заполняй Redis данными, пока не достигнешь лимита:
```bash
for i in $(seq 1 100000); do redis-cli SET "key:$i" "$(head -c 100 /dev/urandom | base64)"; done
```
4. Проверь что старые ключи вытеснены: `EXISTS key:1` → 0
5. `INFO memory` — used_memory, used_memory_peak, maxmemory

### Задание 3. Сравнение политик вытеснения
Для каждой политики — настрой, заполни, проверь поведение:
1. `noeviction` — ошибка OOM при записи. `(error) OOM command not allowed when used memory > 'maxmemory'`
2. `allkeys-lru` — вытеснение наименее недавно использованного
3. `allkeys-lfu` — вытеснение наименее часто используемого
4. `volatile-lru` — LRU только среди ключей с TTL. Ключи без TTL не вытесняются!
5. `volatile-ttl` — вытеснение ключей с наименьшим оставшимся TTL
6. `allkeys-random` — случайное вытеснение
7. Тест: создай 10 "горячих" ключей (частый доступ) и 10 000 "холодных". С LRU горячие сохранятся? С LFU?

### Задание 4. Мониторинг памяти
1. `INFO memory`:
```
used_memory: 1234567
used_memory_human: 1.18M
used_memory_rss: 2345678
mem_fragmentation_ratio: 1.90
maxmemory: 10485760
```
2. `used_memory` vs `used_memory_rss`: RSS включает фрагментацию OS. ratio > 1.5 — фрагментация
3. `MEMORY USAGE key` — точный размер конкретного ключа в байтах
4. `MEMORY DOCTOR` — рекомендации по настройке памяти
5. `MEMORY STATS` — детальная разбивка памяти по категориям
6. `DBSIZE` — количество ключей в текущей БД

### Задание 5. Оптимизация памяти
1. Кодировки: маленькие Hash (< hash-max-ziplist-entries) хранятся как ziplist (компактно). Проверь:
```
HSET small a 1 b 2 c 3
OBJECT ENCODING small  -- ziplist
HSET big field1 val1 field2 val2 ... (129 полей)
OBJECT ENCODING big  -- hashtable
```
2. Проверь пороги: `CONFIG GET hash-max-*`
3. Оптимизация String: короткие строки (< 44 байт) → embstr, длинные → raw, целые числа → int
4. Маленькие Set (< set-max-intset-entries) с числами → intset (очень компактно)
5. Паттерн memory-efficient: вместо 1000 ключей `user:N:field` → один hash `user:bucket:N/100` с полями `N:field`

### Задание 6. MEMORY USAGE и профилирование
1. Создай ключи разных типов, сравни MEMORY USAGE:
   - String "hello" vs String с 1KB данных
   - Hash с 5 полями vs Hash с 100 полями
   - List с 10 элементами vs List с 10 000
   - Set с 5 числами vs Set с 5 строками
   - Sorted Set с 10 vs 1000 элементов
2. Найди самые "тяжёлые" ключи: `redis-cli --bigkeys`
3. `redis-cli --memkeys` — анализ памяти по ключам
4. Посчитай overhead: MEMORY USAGE для хеша с 10 полями × 1000 хешей vs общий INFO memory
5. Lazy freeing: `CONFIG SET lazyfree-lazy-eviction yes` — асинхронное освобождение памяти

### Задание 7. Key expiration internals
1. Passive expiration: ключ удаляется при доступе к нему (GET expired key → nil)
2. Active expiration: Redis каждые 100мс проверяет 20 случайных ключей с TTL, удаляет expired
3. Если > 25% проверенных expired — повторяет немедленно (до 25мс)
4. Имплементация в Go: добавь 100 000 ключей с TTL 30s. Через 31s проверь `DBSIZE` — все ли удалены? (нет, удаление постепенное)
5. `CONFIG SET hz 100` — частота background tasks (default 10). Увеличение → быстрее очистка, но больше CPU

### Задание 8. Оптимизация для highload
1. Большие ключи (> 1MB) замедляют Redis — найди через `--bigkeys` и разбей
2. O(N) команды на больших коллекциях: KEYS, SMEMBERS на 1M элементов — блокирует Redis
3. Замени KEYS → SCAN, SMEMBERS → SSCAN для больших коллекций
4. Pipeline vs single commands: замерь 10 000 операций — pipeline быстрее в 5-10x
5. Пул соединений: 1 соединение vs пул из 10 — throughput при 100 горутинах

### Задание 9. Redis databases и FLUSHDB
1. `SELECT 1` — переключиться на БД 1 (по умолчанию 0-15)
2. `SET key val` в БД 1 → `SELECT 0` → `GET key` → nil (изоляция)
3. `FLUSHDB` — очистить текущую БД
4. `FLUSHALL` — очистить ВСЕ БД (опасно!)
5. `SWAPDB 0 1` — атомарно поменять местами две БД
6. Паттерн blue-green deploy: загрузить данные в БД 1 → `SWAPDB 0 1` → мгновенное переключение
7. На practice — лучше использовать prefix namespace вместо SELECT: `app1:key`, `app2:key`

### Задание 10. Production конфигурация
Настрой Redis для production:
1. `maxmemory` — установи 75% от доступной RAM
2. `maxmemory-policy` — выбери подходящую (allkeys-lru для кэша, noeviction для персистентных данных)
3. `maxmemory-samples` — увеличь для лучшей точности LRU (default 5, рекомендуется 10)
4. `tcp-keepalive 300` — keep-alive для обнаружения мёртвых соединений
5. `timeout 300` — закрывать idle-соединения через 5 минут
6. `maxclients 10000` — лимит соединений
7. Составь финальный redis.conf с комментариями для каждой настройки
8. Напиши скрипт мониторинга: проверяет memory, connections, hit rate, slow queries
9. Настрой алерты: memory > 80%, hit_rate < 90%, connected_clients > 80% maxclients
10. Документируй конфигурацию и обоснование каждого параметра

---

## Чекпоинты готовности

- [ ] Понимаю все политики вытеснения и когда какую использовать
- [ ] Знаю разницу used_memory vs used_memory_rss и что такое фрагментация
- [ ] Умею профилировать память: MEMORY USAGE, --bigkeys, --memkeys
- [ ] Понимаю внутренние кодировки и пороги переключения (ziplist, intset)
- [ ] Знаю паттерны оптимизации памяти
- [ ] Понимаю passive vs active expiration
- [ ] Знаю какие O(N) команды опасны для production
- [ ] Умею настроить Redis для production с обоснованием
- [ ] Могу мониторить Redis и настроить алерты
- [ ] Понимаю trade-offs: память vs CPU, точность LRU vs производительность
