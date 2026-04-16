# 08. EXPLAIN и оптимизация запросов

## Цель
Научиться читать планы выполнения, находить узкие места и оптимизировать запросы для production-нагрузки.

---

## Задания

### Задание 1. Основы EXPLAIN
1. Выполни `EXPLAIN SELECT * FROM orders WHERE user_id = 42;` — разбери каждое поле:
   - Seq Scan / Index Scan — тип сканирования
   - cost=0.00..1234.56 — стартовая и полная стоимость
   - rows=100 — оценка количества строк
   - width=48 — средний размер строки в байтах
2. `EXPLAIN ANALYZE` — реальное выполнение, не оценка:
   - actual time — реальное время (мс)
   - actual rows — реальное количество строк
   - loops — сколько раз выполнялся узел
   - Planning Time / Execution Time
3. `EXPLAIN (ANALYZE, BUFFERS)` — информация о работе с буферами:
   - shared hit — страницы из кэша
   - shared read — страницы с диска
4. `EXPLAIN (ANALYZE, BUFFERS, FORMAT JSON)` — машиночитаемый формат
5. Визуализируй план: скопируй JSON-вывод в https://explain.dalibo.com/

### Задание 2. Типы сканирования
Подготовь таблицу с 1 000 000 строк. Для каждого типа создай запрос, который его вызывает:
1. **Seq Scan** — полный перебор: `SELECT * FROM orders;` или запрос без индекса
2. **Index Scan** — поиск по индексу + чтение строки: `WHERE user_id = 42` (с индексом)
3. **Index Only Scan** — данные только из индекса: covering index
4. **Bitmap Index Scan + Bitmap Heap Scan** — множество строк по индексу: `WHERE user_id IN (1,2,3,...,100)`
5. Пойми когда PostgreSQL выбирает Seq Scan даже при наличии индекса (низкая селективность, малая таблица)

### Задание 3. Типы JOIN в плане
1. **Nested Loop** — для маленьких таблиц или Index Scan на inner table:
   `SELECT * FROM orders o JOIN users u ON o.user_id = u.id WHERE o.id = 1;`
2. **Hash Join** — для больших таблиц без индекса на join-колонке:
   `SELECT * FROM orders o JOIN (SELECT * FROM users) u ON o.user_id = u.id;`
3. **Merge Join** — когда обе стороны отсортированы:
   `SELECT * FROM orders o JOIN users u ON o.user_id = u.id ORDER BY o.user_id;`
4. Для каждого — когда он оптимален?
5. Отключи один тип и посмотри разницу: `SET enable_hashjoin = off;`

### Задание 4. Анализ медленных запросов
1. Включи pg_stat_statements:
```sql
SELECT query, calls, mean_exec_time, total_exec_time, rows
FROM pg_stat_statements ORDER BY mean_exec_time DESC LIMIT 10;
```
2. Найди самые медленные запросы и проанализируй EXPLAIN ANALYZE для каждого
3. `auto_explain` — автоматическое логирование медленных планов:
```sql
LOAD 'auto_explain';
SET auto_explain.log_min_duration = '100ms';
SET auto_explain.log_analyze = true;
```
4. Настрой `log_min_duration_statement = 100` — логирование запросов дольше 100мс
5. Проверь pg_stat_user_tables: seq_scan vs idx_scan — таблицы, где преобладают seq_scan, нуждаются в индексах

### Задание 5. Оптимизация SELECT
Оптимизируй следующие запросы (для каждого покажи BEFORE и AFTER с EXPLAIN ANALYZE):
1. Медленный: `SELECT * FROM orders WHERE DATE(created_at) = '2024-06-15';`
   → Быстрый: `WHERE created_at >= '2024-06-15' AND created_at < '2024-06-16'` (использует индекс)
2. Медленный: `SELECT * FROM orders WHERE status != 'deleted';`
   → Быстрый: `WHERE status IN ('pending','paid','shipped','delivered')` или частичный индекс
3. Медленный: `SELECT DISTINCT user_id FROM orders;`
   → Быстрый: Loose Index Scan (или CTE с рекурсией для PostgreSQL)
4. Медленный: `SELECT * FROM orders ORDER BY created_at DESC LIMIT 10 OFFSET 1000000;`
   → Быстрый: cursor-based пагинация `WHERE created_at < $last_seen ORDER BY created_at DESC LIMIT 10`
5. Медленный: `SELECT * FROM orders WHERE user_id IN (SELECT id FROM users WHERE status = 'active');`
   → Быстрый: `EXISTS` или `JOIN`

### Задание 6. Оптимизация JOIN
1. Отсутствие индекса на FK: измерь JOIN без индекса на orders.user_id → добавь → сравни
2. N+1 запрос из Go: плохо — цикл по users, для каждого SELECT заказы. Хорошо — один JOIN или IN
3. Слишком много JOIN: если > 5 JOIN, рассмотри денормализацию или разбиение на подзапросы
4. JOIN с функцией: `ON LOWER(u.email) = LOWER(...)` — используй expression index
5. Materialized view для тяжёлых JOIN:
```sql
CREATE MATERIALIZED VIEW mv_order_summary AS SELECT ... FROM orders JOIN users ... GROUP BY ...;
REFRESH MATERIALIZED VIEW CONCURRENTLY mv_order_summary;
```

### Задание 7. Оптимизация записи
1. Batch INSERT: сравни вставку 10 000 строк по одной vs batch (VALUES) vs COPY
2. Отключение индексов при массовой загрузке: `DROP INDEX` → COPY → `CREATE INDEX` — замерь разницу
3. `UNLOGGED TABLE` для промежуточных данных — замерь скорость вставки vs обычная
4. Отключение trigger при массовой загрузке: `ALTER TABLE orders DISABLE TRIGGER ALL;`
5. `fillfactor`: `ALTER TABLE orders SET (fillfactor = 70);` — резервирует место для UPDATE без создания dead tuples

### Задание 8. VACUUM и maintenance
1. `VACUUM ANALYZE orders;` — очистка dead tuples + обновление статистики
2. `VACUUM FULL orders;` — полная перестройка (блокирует таблицу!)
3. Мониторинг bloat:
```sql
SELECT relname, n_dead_tup, n_live_tup, 
  round(n_dead_tup::numeric / GREATEST(n_live_tup, 1) * 100, 2) AS dead_pct
FROM pg_stat_user_tables ORDER BY n_dead_tup DESC;
```
4. Настройка autovacuum: `autovacuum_vacuum_threshold`, `autovacuum_vacuum_scale_factor`
5. pg_repack — перестройка таблицы без блокировки (альтернатива VACUUM FULL)

### Задание 9. Статистика и планировщик
1. `ANALYZE orders;` — обновление статистики. Проверь: `SELECT * FROM pg_stats WHERE tablename = 'orders';`
2. `default_statistics_target`: увеличь для колонок с неравномерным распределением:
   `ALTER TABLE orders ALTER COLUMN status SET STATISTICS 1000;`
3. Посмотри гистограмму: `SELECT most_common_vals, most_common_freqs FROM pg_stats WHERE attname = 'status';`
4. Расширенная статистика для коррелированных колонок:
   `CREATE STATISTICS stat_orders_user_status (dependencies) ON user_id, status FROM orders;`
5. Пойми ошибки оценки: когда estimated rows сильно отличается от actual rows — планировщик выбирает плохой план

### Задание 10. Production checklist
Создай чеклист оптимизации для production-приложения:
1. Проверь pg_stat_statements — топ-10 по total_time и mean_time
2. Проверь pg_stat_user_tables — таблицы с seq_scan >> idx_scan
3. Проверь pg_stat_user_indexes — неиспользуемые индексы (idx_scan = 0)
4. Проверь bloat — таблицы с dead_pct > 20%
5. Проверь `idle in transaction` — долгие незакрытые транзакции
6. Проверь connection count: `SELECT count(*) FROM pg_stat_activity;`
7. Напиши скрипт мониторинга, который выводит все метрики одним запросом
8. Настрой алерты: запрос дольше 5s, bloat > 50%, connections > 80% от max
9. Создай runbook: что делать при деградации производительности
10. Напиши Grafana-dashboard запросы для PostgreSQL метрик

---

## Чекпоинты готовности

- [ ] Свободно читаю EXPLAIN ANALYZE вывод
- [ ] Знаю все типы сканирования: Seq, Index, Index Only, Bitmap
- [ ] Знаю типы JOIN в плане: Nested Loop, Hash, Merge
- [ ] Умею находить медленные запросы через pg_stat_statements
- [ ] Могу оптимизировать SELECT: переписать WHERE, убрать функции из фильтров
- [ ] Знаю оптимизации записи: batch, COPY, UNLOGGED, fillfactor
- [ ] Понимаю VACUUM, autovacuum, bloat
- [ ] Знаю как работает статистика PostgreSQL (pg_stats, ANALYZE)
- [ ] Умею создавать materialized views для тяжёлых запросов
- [ ] Могу провести аудит производительности production-базы
