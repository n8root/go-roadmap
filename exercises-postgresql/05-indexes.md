# 05. Индексы

## Цель
Глубоко понять все типы индексов PostgreSQL, научиться выбирать правильный индекс и измерять его эффект.

---

## Задания

### Задание 1. B-tree — основы
Подготовка: создай таблицу `orders` с 1 000 000 строк:
```sql
CREATE TABLE orders (
  id BIGSERIAL PRIMARY KEY,
  user_id BIGINT NOT NULL,
  status VARCHAR(20) NOT NULL,
  total NUMERIC(12,2) NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
INSERT INTO orders (user_id, status, total, created_at)
SELECT
  (random() * 10000)::bigint,
  (ARRAY['pending','paid','shipped','delivered','cancelled'])[floor(random()*5+1)::int],
  (random() * 10000)::numeric(12,2),
  NOW() - (random() * 365)::int * INTERVAL '1 day'
FROM generate_series(1, 1000000);
```

1. Выполни `EXPLAIN ANALYZE SELECT * FROM orders WHERE user_id = 42;` — увидь Seq Scan
2. Создай индекс: `CREATE INDEX idx_orders_user_id ON orders(user_id);`
3. Повтори запрос — увидь Index Scan. Сравни cost и actual time
4. Проверь: `SELECT pg_size_pretty(pg_relation_size('idx_orders_user_id'));` — размер индекса
5. Выполни `EXPLAIN ANALYZE SELECT * FROM orders WHERE status = 'pending';` — будет ли использоваться индекс по status? Почему?

### Задание 2. Составные индексы
1. Создай составной индекс: `CREATE INDEX idx_orders_user_status ON orders(user_id, status);`
2. Проверь 4 запроса через EXPLAIN ANALYZE:
   - `WHERE user_id = 42` — используется? (да, leftmost prefix)
   - `WHERE status = 'pending'` — используется? (нет, не первая колонка)
   - `WHERE user_id = 42 AND status = 'pending'` — используется? (да, обе колонки)
   - `WHERE status = 'pending' AND user_id = 42` — используется? (да, оптимизатор переставит)
3. Создай обратный индекс: `(status, user_id)` — повтори те же 4 запроса
4. Индекс для сортировки: `CREATE INDEX idx_orders_created ON orders(created_at DESC);`
   - `ORDER BY created_at DESC LIMIT 10` — используется?
   - `ORDER BY created_at ASC LIMIT 10` — используется? (да, backward scan)
5. Правило порядка: первым в составном индексе ставь колонку с наибольшей селективностью

### Задание 3. Частичные (partial) индексы
1. Создай частичный индекс: `CREATE INDEX idx_orders_pending ON orders(user_id) WHERE status = 'pending';`
2. Сравни размер с полным индексом по user_id
3. `EXPLAIN ANALYZE SELECT * FROM orders WHERE user_id = 42 AND status = 'pending';` — используется?
4. `EXPLAIN ANALYZE SELECT * FROM orders WHERE user_id = 42 AND status = 'paid';` — используется? (нет)
5. Примени: создай частичный индекс для "активных" записей — WHERE deleted_at IS NULL. Это типичный паттерн для soft delete

### Задание 4. UNIQUE и covering индексы
1. Создай UNIQUE индекс: `CREATE UNIQUE INDEX idx_orders_unique ON orders(user_id, created_at);` — попробуй вставить дубликат
2. Covering index (INCLUDE): `CREATE INDEX idx_orders_cover ON orders(user_id) INCLUDE (status, total);`
3. `EXPLAIN ANALYZE SELECT status, total FROM orders WHERE user_id = 42;` — увидь "Index Only Scan" (данные берутся из индекса, не из таблицы)
4. Без INCLUDE — `SELECT *` — увидь "Index Scan" (нужно обращение к таблице)
5. Когда использовать INCLUDE: часто запрашиваемые поля + фильтр по конкретным колонкам

### Задание 5. GIN-индексы для JSONB и массивов
1. Создай таблицу с JSONB: `products (id BIGSERIAL, name TEXT, attributes JSONB)`. Вставь 100 000 строк с разными attributes
2. `EXPLAIN ANALYZE SELECT * FROM products WHERE attributes @> '{"color": "red"}';` — без индекса
3. Создай GIN-индекс: `CREATE INDEX idx_products_attrs ON products USING gin(attributes);`
4. Повтори запрос — сравни скорость. Попробуй: `attributes ? 'color'`, `attributes @> '{"size": "M"}'`
5. GIN для массивов: добавь колонку `tags TEXT[]`, создай GIN-индекс. Запросы: `tags @> ARRAY['sale']`, `tags && ARRAY['new', 'hot']`

### Задание 6. GiST и специализированные индексы
1. GiST для полнотекстового поиска: добавь колонку `search_vector TSVECTOR` в products
```sql
UPDATE products SET search_vector = to_tsvector('english', name || ' ' || COALESCE(attributes->>'description', ''));
CREATE INDEX idx_products_search ON products USING gist(search_vector);
```
2. Выполни полнотекстовый поиск: `WHERE search_vector @@ to_tsquery('english', 'laptop & gaming')`
3. GiST для диапазонов: создай таблицу `events (id, name, during TSTZRANGE)` с индексом GiST. Запрос: пересечение диапазонов
4. BRIN-индекс для time-series: создай индекс `CREATE INDEX idx_orders_created_brin ON orders USING brin(created_at);`
5. Сравни размер BRIN vs B-tree для created_at. Когда BRIN лучше? (данные физически отсортированы по колонке)

### Задание 7. Индексы и NULL
1. B-tree индекс включает NULL — проверь: `WHERE col IS NULL` использует индекс?
2. Создай индекс: `CREATE INDEX idx_orders_delivered ON orders(created_at) WHERE status = 'delivered';`
3. `WHERE status IS NOT NULL` — используется ли обычный индекс по status?
4. Многоколоночный индекс: `(status, user_id)` — `WHERE status IS NULL AND user_id = 42` — работает?
5. Паттерн: `COALESCE(col, 'default')` — индекс по COALESCE? Нужен expression index

### Задание 8. Expression индексы
1. Индекс на выражение: `CREATE INDEX idx_users_lower_email ON users(LOWER(email));`
   - `WHERE LOWER(email) = 'test@example.com'` — используется
   - `WHERE email = 'test@example.com'` — НЕ используется (другое выражение)
2. Индекс на дату: `CREATE INDEX idx_orders_date ON orders(DATE(created_at));`
   - `WHERE DATE(created_at) = '2024-06-15'` — используется
3. Индекс на JSONB-поле: `CREATE INDEX idx_products_color ON products((attributes->>'color'));`
4. Индекс на вычисление: `CREATE INDEX idx_orders_year_month ON orders(EXTRACT(YEAR FROM created_at), EXTRACT(MONTH FROM created_at));`
5. Ловушка: `WHERE created_at::date = '2024-06-15'` — НЕ использует expression index на DATE(created_at). Надо точное совпадение выражения

### Задание 9. Управление индексами
1. `REINDEX INDEX idx_name;` — перестроить индекс (при bloat)
2. `CREATE INDEX CONCURRENTLY` — создание без блокировки таблицы. В чём отличие от обычного CREATE INDEX?
3. Найди неиспользуемые индексы:
```sql
SELECT schemaname, relname, indexrelname, idx_scan
FROM pg_stat_user_indexes WHERE idx_scan = 0 AND indexrelname NOT LIKE '%pkey';
```
4. Найди дублирующиеся индексы (один покрывает другой)
5. Посчитай общий размер всех индексов таблицы:
```sql
SELECT pg_size_pretty(pg_indexes_size('orders'));
```

### Задание 10. Стратегия индексирования для production
Для таблицы `orders` с 10 000 000 строк:
1. Проанализируй типичные запросы приложения:
   - Список заказов пользователя с пагинацией
   - Заказы за период с фильтром по статусу
   - Поиск по номеру заказа
   - Агрегация: выручка по дням
   - Последние 10 заказов
2. Спроектируй набор индексов для этих запросов
3. Оцени размер каждого индекса (pg_relation_size)
4. Проверь каждый запрос через EXPLAIN ANALYZE
5. Документируй решения: какой индекс для какого запроса, trade-off между скоростью чтения и записи

---

## Чекпоинты готовности

- [ ] Знаю как B-tree индекс ускоряет поиск (от Seq Scan к Index Scan)
- [ ] Понимаю правило leftmost prefix для составных индексов
- [ ] Умею создавать и применять частичные индексы
- [ ] Знаю что такое covering index (INCLUDE) и Index Only Scan
- [ ] Умею работать с GIN для JSONB и массивов
- [ ] Знаю когда использовать GiST (полнотекстовый поиск, диапазоны)
- [ ] Понимаю BRIN и когда он эффективнее B-tree
- [ ] Умею создавать expression индексы
- [ ] Могу находить неиспользуемые и дублирующиеся индексы
- [ ] Могу спроектировать стратегию индексирования для production-таблицы
