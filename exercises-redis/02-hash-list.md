# 02. Hash и List

## Цель
Освоить Hash для хранения объектов и List для очередей — два самых используемых типа после String.

---

## Задания

### Задание 1. Hash — основы
1. Создай хеш пользователя:
```
HSET user:1 name "Alice" email "alice@example.com" age 30 role "admin" active 1
```
2. `HGET user:1 name` — получить одно поле
3. `HMGET user:1 name email age` — получить несколько полей
4. `HGETALL user:1` — все поля и значения
5. `HKEYS user:1` — только ключи; `HVALS user:1` — только значения

### Задание 2. Hash — модификация
1. `HSET user:1 phone "+7999123456"` — добавить поле
2. `HDEL user:1 phone` — удалить поле
3. `HEXISTS user:1 phone` — проверить существование поля (0)
4. `HINCRBY user:1 age 1` — инкремент числового поля
5. `HINCRBYFLOAT user:1 balance 99.99` — инкремент дробного поля
6. `HLEN user:1` — количество полей
7. `HSETNX user:1 created_at "2024-01-01"` — установить только если поля нет
8. Создай 1000 хешей user:1..user:1000 со всеми полями
9. `HSCAN user:1 0 MATCH *` — итеративный обход полей (для больших хешей)
10. `HRANDFIELD user:1 3` — получить 3 случайных поля (Redis 6.2+)

### Задание 3. Hash vs String для объектов
Сравни два подхода хранения пользователя:
1. Подход String + JSON:
```
SET user:1 '{"name":"Alice","email":"alice@example.com","age":30}'
```
2. Подход Hash:
```
HSET user:1 name Alice email alice@example.com age 30
```
3. Обнови одно поле: в Hash — `HSET user:1 age 31` (O(1)). В String — GET → десериализация → изменение → сериализация → SET
4. Получи одно поле: Hash — `HGET user:1 age`. String — GET + десериализация всего объекта
5. `MEMORY USAGE user:1` — сравни потребление памяти обоих подходов для 5, 10, 50 полей

### Задание 4. Hash — паттерны
1. **Хранение сессий**: `HSET session:token123 user_id 42 role admin ip "1.2.3.4" created_at 1720000000`
   `EXPIRE session:token123 86400` — TTL 24 часа
2. **Корзина**: `HSET cart:user:42 product:1 3 product:5 1 product:12 2` — product_id → quantity
   `HINCRBY cart:user:42 product:1 1` — добавить ещё один товар
3. **Конфигурация**: `HSET config:app max_connections 100 timeout 30 debug false`
4. **Счётчики по категориям**: `HINCRBY stats:2024-06-15 page_views 1`, `HINCRBY stats:2024-06-15 api_calls 1`
5. Реализуй каждый паттерн, протестируй чтение/обновление

### Задание 5. List — основы
1. `RPUSH queue "task1" "task2" "task3"` — добавить в конец
2. `LPUSH queue "task0"` — добавить в начало
3. `LRANGE queue 0 -1` — получить все элементы
4. `LLEN queue` — длина списка
5. `LINDEX queue 0` — элемент по индексу
6. `LPOP queue` — извлечь из начала
7. `RPOP queue` — извлечь из конца
8. `LPOS queue "task2"` — позиция элемента
9. `LINSERT queue BEFORE "task2" "task1.5"` — вставить перед элементом
10. `LTRIM queue 0 99` — оставить только первые 100 элементов (ограничение длины)

### Задание 6. List — очередь задач (FIFO)
1. Producer: `RPUSH task_queue '{"type":"email","to":"user@test.com","body":"Hello"}'`
2. Consumer: `LPOP task_queue` — извлечь и обработать
3. Блокирующий consumer: `BLPOP task_queue 30` — ждать до 30 секунд (не тратит CPU на polling)
4. Надёжная очередь (RPOPLPUSH):
```
RPOPLPUSH task_queue processing_queue
-- обработать задачу
LREM processing_queue 1 task_data
```
5. Если consumer упал — задача остаётся в processing_queue. Worker: переместить обратно в task_queue

### Задание 7. List — паттерны
1. **Лента новостей**: `LPUSH feed:user:42 '{"post_id":123,"text":"Hello"}'` + `LTRIM feed:user:42 0 99` (последние 100)
2. **Последние N действий**: `LPUSH recent:user:42 "viewed product:5"` + `LTRIM` для ограничения
3. **Круговая очередь**: RPOPLPUSH из списка в тот же список
4. **Стек (LIFO)**: LPUSH + LPOP
5. **Ограниченный лог**: LPUSH + LTRIM — всегда фиксированная длина

### Задание 8. List — LMPOP и LPOS (Redis 7+)
1. `LMPOP 2 queue1 queue2 LEFT COUNT 3` — извлечь из первого непустого списка
2. `LPOS queue "task2" RANK 2` — позиция второго вхождения
3. `LPOS queue "task" MAXLEN 100` — искать только в первых 100 элементах
4. Паттерн priority queue: несколько списков (high/medium/low), LMPOP с приоритетом
5. Сравни с Sorted Set для приоритетной очереди — когда что лучше?

### Задание 9. Производительность Hash и List
1. Вставь 100 000 хешей по 10 полей — замерь время и память (`INFO memory`)
2. Вставь 100 000 элементов в список — замерь время
3. LRANGE на список с 1 000 000 элементов: `LRANGE list 0 9` vs `LRANGE list 500000 500009` — скорость?
4. Hash с 10 полями vs 1000 полей — разница в HGETALL?
5. `hash-max-ziplist-entries` и `hash-max-ziplist-value` — когда Redis переключает кодировку hash (ziplist → hashtable)?

### Задание 10. Go — Hash и List
Реализуй в Go с go-redis:
1. CRUD для пользователя через Hash: Create (HSet), Read (HGetAll → struct), Update (HSet partial), Delete (Del)
2. Очередь задач: producer добавляет (RPush), consumer читает (BLPop) в отдельной горутине
3. Корзина покупок: AddItem (HIncrBy), RemoveItem (HDel), GetCart (HGetAll), ClearCart (Del)
4. Rate counter через Hash: `HINCRBY stats:2024-06-15:api /users 1` — подсчёт вызовов по эндпоинтам
5. Pipeline для batch-операций: создай 1000 хешей через Pipeline, сравни время с последовательным HSet

---

## Чекпоинты готовности

- [ ] Знаю все команды Hash: HSET, HGET, HMGET, HGETALL, HDEL, HINCRBY
- [ ] Понимаю когда Hash лучше String+JSON и наоборот
- [ ] Умею реализовать паттерны: сессия, корзина, конфигурация через Hash
- [ ] Знаю все команды List: LPUSH, RPUSH, LPOP, RPOP, LRANGE, LTRIM
- [ ] Умею реализовать очередь задач через List (FIFO + BLPOP)
- [ ] Знаю паттерн надёжной очереди (RPOPLPUSH)
- [ ] Понимаю ограничения List: O(N) для доступа по индексу в середине
- [ ] Умею работать с Hash и List из Go через go-redis
- [ ] Знаю о кодировках (ziplist vs hashtable) и порогах переключения
- [ ] Могу выбрать правильный тип данных для конкретной задачи
