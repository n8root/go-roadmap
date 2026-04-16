# 01. String и базовые команды

## Цель
Освоить основной тип данных Redis — String, управление ключами, TTL и атомарные операции.

---

## Задания

### Задание 1. SET и GET
1. Подключись к Redis: `redis-cli`
2. `SET greeting "Hello, Redis!"` → `GET greeting` — базовая запись/чтение
3. `SET counter 100` → `GET counter` — Redis хранит числа как строки
4. `SET user:1:name "Alice"` — используй `:` как разделитель namespace
5. `SET user:1:email "alice@example.com"` → `KEYS user:1:*` — найди все ключи пользователя

### Задание 2. Опции SET
1. `SET key value EX 60` — установить с TTL 60 секунд. Проверь: `TTL key`
2. `SET key value PX 5000` — TTL в миллисекундах
3. `SET key value NX` — установить только если ключ НЕ существует (для блокировок)
4. `SET key value XX` — установить только если ключ существует (для обновлений)
5. `SET key value GET` — установить и вернуть предыдущее значение (атомарная замена)

### Задание 3. MSET и MGET
1. `MSET user:2:name "Bob" user:2:email "bob@test.com" user:2:age "25"` — множественная установка
2. `MGET user:2:name user:2:email user:2:age` — множественное получение (один round-trip!)
3. Вставь 100 ключей через MSET (группами по 20)
4. Получи 100 ключей через MGET — замерь время vs 100 отдельных GET
5. `MSETNX key1 val1 key2 val2` — множественный SET NX. Атомарность: если хотя бы один существует — ни один не установится

### Задание 4. INCR, DECR и атомарные операции
1. `SET visits 0` → `INCR visits` (5 раз) → `GET visits` — должно быть "5"
2. `INCRBY visits 10` → `GET visits` — "15"
3. `DECR visits` → `DECRBY visits 3` — "11"
4. `INCRBYFLOAT price 0.5` — инкремент с дробной частью
5. Атомарность: два клиента одновременно делают INCR — race condition невозможна. Проверь: `redis-benchmark -c 10 -n 10000 INCR counter` — результат ровно 10000

### Задание 5. TTL и управление временем жизни
1. `SETEX session:abc123 3600 "user_data"` — создать с TTL 1 час
2. `TTL session:abc123` — сколько секунд осталось
3. `PTTL session:abc123` — в миллисекундах
4. `EXPIRE session:abc123 7200` — продлить до 2 часов
5. `PERSIST session:abc123` — убрать TTL (ключ живёт вечно)
6. `EXPIREAT key 1720000000` — установить абсолютное время удаления (Unix timestamp)
7. Создай 10 ключей с TTL от 5 до 50 секунд. Наблюдай их исчезновение через `KEYS *` и `TTL`

### Задание 6. Управление ключами
1. `EXISTS key` — проверить существование (0 или 1)
2. `TYPE key` — тип значения (string, list, set, zset, hash)
3. `RENAME old_key new_key` — переименовать
4. `DEL key1 key2 key3` — удалить несколько ключей
5. `UNLINK key` — асинхронное удаление (не блокирует Redis для больших значений)
6. `OBJECT ENCODING key` — внутреннее представление (int, embstr, raw)
7. `STRLEN key` — длина строки
8. `APPEND key " more text"` — добавить к строке
9. `GETRANGE key 0 4` — подстрока
10. `SCAN 0 MATCH user:* COUNT 100` — итеративный обход ключей (безопасно для production, в отличие от KEYS)

### Задание 7. Битовые операции
1. `SETBIT online_users 42 1` — пометить user_id=42 как онлайн
2. `GETBIT online_users 42` → 1 (онлайн)
3. `BITCOUNT online_users` — количество онлайн-пользователей
4. Создай bitmap для каждого дня: `SETBIT active:2024-06-15 user_id 1`
5. `BITOP AND result active:2024-06-15 active:2024-06-16` — пользователи, активные в оба дня

### Задание 8. HyperLogLog
1. `PFADD unique_visitors "user1" "user2" "user3"` — добавить элементы
2. `PFCOUNT unique_visitors` — приблизительное количество уникальных (погрешность ~0.81%)
3. Добавь 1 000 000 уникальных элементов: `for i in $(seq 1 1000000); do redis-cli PFADD visitors "user:$i"; done`
4. `PFCOUNT visitors` — сколько показывает? Размер ключа: `MEMORY USAGE visitors` — ~12KB вместо мегабайтов
5. `PFMERGE combined visitors_day1 visitors_day2` — объединение

### Задание 9. Паттерны именования ключей
Разработай и задокументируй конвенцию именования:
1. `object-type:id:field` — `user:42:profile`, `order:123:status`
2. Namespace: `app:env:type:id` — `myapp:prod:user:42`
3. Составные ключи: `cache:users:page:1:limit:20`
4. TTL в имени (anti-pattern): не добавляй TTL в имя ключа
5. Создай 50 ключей по своей конвенции для e-commerce: пользователи, товары, корзины, сессии

### Задание 10. Бенчмарки и лимиты
1. `redis-benchmark -t set,get -n 100000 -c 50` — замерь RPS для SET и GET
2. `redis-benchmark -t set -n 100000 -d 1024` — SET с value 1KB
3. `redis-benchmark -t set -n 100000 -d 10240` — SET с value 10KB. Сравни RPS
4. Максимальный размер value: 512MB. Но рекомендуемый — до 100KB. Почему?
5. `INFO stats` — посмотри: total_commands_processed, keyspace_hits, keyspace_misses. Рассчитай hit rate

---

## Чекпоинты готовности

- [ ] Знаю SET/GET и все опции SET (EX, NX, XX, GET)
- [ ] Умею использовать MSET/MGET для batch-операций
- [ ] Знаю INCR/DECR для атомарных счётчиков
- [ ] Понимаю TTL: SETEX, EXPIRE, PERSIST, TTL/PTTL
- [ ] Знаю SCAN вместо KEYS для production
- [ ] Умею работать с битовыми операциями (SETBIT, BITCOUNT)
- [ ] Знаю HyperLogLog для подсчёта уникальных элементов
- [ ] Разработал конвенцию именования ключей
- [ ] Понимаю внутренние кодировки (OBJECT ENCODING)
- [ ] Знаю производительность Redis и её зависимость от размера данных
