# 03. Set и Sorted Set

## Цель
Освоить Set для уникальных коллекций и операций множеств. Sorted Set — для ранжирования, лидербордов, приоритетных очередей.

---

## Задания

### Задание 1. Set — основы
1. `SADD tags:post:1 "go" "redis" "backend" "database"` — добавить теги к посту
2. `SMEMBERS tags:post:1` — все элементы множества
3. `SISMEMBER tags:post:1 "go"` → 1 (есть); `SISMEMBER tags:post:1 "python"` → 0 (нет)
4. `SCARD tags:post:1` — количество элементов
5. `SREM tags:post:1 "database"` — удалить элемент
6. `SPOP tags:post:1` — извлечь случайный элемент (удаляет)
7. `SRANDMEMBER tags:post:1 2` — 2 случайных элемента (не удаляет)
8. Добавь одинаковый элемент дважды — убедись что дубликатов нет (SCARD не изменился)
9. `SMOVE source dest member` — переместить элемент между множествами
10. `SSCAN tags:post:1 0 MATCH *` — итеративный обход

### Задание 2. Set — операции множеств
Создай два множества тегов:
```
SADD tags:post:1 "go" "redis" "backend" "api"
SADD tags:post:2 "go" "kafka" "backend" "microservices"
```
1. `SINTER tags:post:1 tags:post:2` — пересечение: общие теги (go, backend)
2. `SUNION tags:post:1 tags:post:2` — объединение: все уникальные теги
3. `SDIFF tags:post:1 tags:post:2` — разность: теги только в post:1 (redis, api)
4. `SINTERSTORE common_tags tags:post:1 tags:post:2` — сохранить пересечение в новый ключ
5. `SINTERCARD 2 tags:post:1 tags:post:2` — количество общих элементов (без перечисления)

### Задание 3. Set — паттерны
1. **Онлайн-пользователи**: `SADD online user:1 user:2 user:5`. Проверка: `SISMEMBER online user:3`. Кол-во: `SCARD online`
2. **Уникальные посетители за день**: `SADD visitors:2024-06-15 user:1 user:2`. Кол-во: `SCARD visitors:2024-06-15`
3. **Подписки/друзья**: `SADD friends:user:1 user:2 user:3 user:5`. Общие друзья: `SINTER friends:user:1 friends:user:2`
4. **Дедупликация**: проверяй SISMEMBER перед обработкой — обработан ли event_id
5. **Голосование**: `SADD voted:post:123 user:42` — один голос от пользователя, SCARD — количество голосов

### Задание 4. Sorted Set — основы
1. `ZADD leaderboard 100 "alice" 85 "bob" 92 "charlie" 78 "dave"` — добавить с score
2. `ZSCORE leaderboard "alice"` → "100"
3. `ZRANK leaderboard "alice"` → 3 (ранг, 0-indexed, от наименьшего score)
4. `ZREVRANK leaderboard "alice"` → 0 (ранг от наибольшего)
5. `ZRANGE leaderboard 0 -1 WITHSCORES` — все элементы по возрастанию score
6. `ZREVRANGE leaderboard 0 2 WITHSCORES` — топ-3
7. `ZRANGEBYSCORE leaderboard 80 100 WITHSCORES` — элементы с score от 80 до 100
8. `ZREM leaderboard "dave"` — удалить элемент
9. `ZCARD leaderboard` — количество элементов
10. `ZINCRBY leaderboard 10 "bob"` — увеличить score bob на 10

### Задание 5. Sorted Set — диапазонные запросы
1. `ZRANGEBYSCORE leaderboard -inf +inf` — все элементы
2. `ZRANGEBYSCORE leaderboard 90 +inf LIMIT 0 10` — top с score >= 90, первые 10
3. `ZRANGEBYLEX leaderboard "[a" "[d"` — лексикографический диапазон (когда score одинаковый)
4. `ZCOUNT leaderboard 80 100` — количество элементов с score от 80 до 100
5. `ZREMRANGEBYSCORE leaderboard -inf 50` — удалить все с score < 50
6. `ZREMRANGEBYRANK leaderboard 0 -4` — оставить только топ-3

### Задание 6. Sorted Set — агрегация
1. Создай два Sorted Set:
```
ZADD week1 100 "alice" 80 "bob" 90 "charlie"
ZADD week2 95 "alice" 110 "bob" 85 "dave"
```
2. `ZUNIONSTORE total 2 week1 week2 AGGREGATE SUM` — сумма score за обе недели
3. `ZINTERSTORE common 2 week1 week2 AGGREGATE MAX` — пересечение с максимальным score
4. `ZUNIONSTORE weighted 2 week1 week2 WEIGHTS 0.3 0.7` — взвешенное объединение (70% вес последней недели)
5. `ZDIFF 2 week1 week2` — элементы только в week1

### Задание 7. Sorted Set — лидерборд
Реализуй полноценный лидерборд:
1. Добавь 10 000 игроков: `ZADD game:leaderboard score player_name`
2. Топ-10: `ZREVRANGE game:leaderboard 0 9 WITHSCORES`
3. Позиция конкретного игрока: `ZREVRANK game:leaderboard "player:42"` + `ZSCORE`
4. Соседи по рангу (player ± 5): получи ранг → `ZRANGE ... rank-5 rank+5`
5. Еженедельный сброс: `RENAME game:leaderboard game:leaderboard:archive:week42` + новый ZADD
6. Исторический лучший результат: `ZUNIONSTORE game:alltime 2 game:alltime game:leaderboard AGGREGATE MAX`
7. Пагинация: `ZREVRANGE game:leaderboard offset count WITHSCORES`

### Задание 8. Sorted Set — приоритетная очередь и scheduling
1. Приоритетная очередь: score = приоритет
```
ZADD priority_queue 1 '{"task":"urgent","id":1}' 5 '{"task":"normal","id":2}' 10 '{"task":"low","id":3}'
ZPOPMIN priority_queue  -- извлечь самый приоритетный (наименьший score)
```
2. Delayed queue: score = Unix timestamp выполнения
```
ZADD delayed_queue 1720000000 '{"task":"send_reminder"}'
-- Worker: ZRANGEBYSCORE delayed_queue -inf NOW → обработать → ZREM
```
3. Rate limiter sliding window: score = timestamp запроса
```
ZADD rate:user:42 timestamp request_id
ZREMRANGEBYSCORE rate:user:42 -inf (NOW - 60s)
ZCARD rate:user:42  -- количество запросов за последнюю минуту
```
4. Очередь с TTL: `ZADD + EXPIRE` — вся очередь имеет TTL
5. Идемпотентная обработка: member = event_id, score = timestamp. Повторная вставка → update score

### Задание 9. Sorted Set vs другие типы
Сравни для каждого сценария:
1. Лидерборд: Sorted Set vs Hash + отдельная сортировка — что быстрее?
2. Очередь: List vs Sorted Set — когда что? (List = FIFO, SortedSet = приоритет/delay)
3. Уникальные элементы: Set vs Sorted Set — когда нужен score, когда нет?
4. Timeline/Feed: List vs Sorted Set — что лучше для ленты с сортировкой по времени?
5. Счётчики: String (INCR) vs Sorted Set (ZINCRBY) — когда нужен ранжированный подсчёт?

### Задание 10. Go — Set и Sorted Set
Реализуй в Go:
1. Система тегов: добавление/удаление тегов к постам, поиск постов по тегам (SINTER), рекомендация тегов (SUNION)
2. Лидерборд: UpdateScore, GetTopN, GetRank, GetAroundPlayer — все через Sorted Set
3. Sliding window rate limiter: `IsAllowed(userID string, limit int, window time.Duration) bool` через ZADD + ZREMRANGEBYSCORE + ZCARD
4. Delayed job scheduler: `Schedule(job Job, executeAt time.Time)` + Worker, который каждую секунду проверяет ZRANGEBYSCORE
5. Online presence: `GoOnline(userID)`, `GoOffline(userID)`, `GetOnlineCount()`, `GetCommonFriends(user1, user2)` через Set

---

## Чекпоинты готовности

- [ ] Знаю все команды Set: SADD, SREM, SISMEMBER, SMEMBERS, SINTER, SUNION, SDIFF
- [ ] Умею применять операции множеств для реальных задач
- [ ] Знаю все команды Sorted Set: ZADD, ZRANGE, ZRANGEBYSCORE, ZRANK, ZINCRBY, ZPOPMIN
- [ ] Могу реализовать лидерборд с пагинацией и ранжированием
- [ ] Умею использовать Sorted Set как приоритетную очередь
- [ ] Знаю паттерн delayed queue через score = timestamp
- [ ] Умею реализовать sliding window rate limiter через Sorted Set
- [ ] Понимаю агрегацию: ZUNIONSTORE, ZINTERSTORE с WEIGHTS и AGGREGATE
- [ ] Могу обосновать выбор между Set/SortedSet/List/Hash для задачи
- [ ] Реализовал все паттерны в Go с go-redis
