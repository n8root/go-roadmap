# 10. Шардирование и партиционирование

## Цель
Освоить горизонтальное масштабирование PostgreSQL: declarative partitioning, шардирование, Citus. Готовность к highload.

---

## Задания

### Задание 1. Declarative Partitioning — RANGE
1. Создай партиционированную таблицу для метрик:
```sql
CREATE TABLE metrics (
  id BIGSERIAL,
  metric_name TEXT NOT NULL,
  value DOUBLE PRECISION NOT NULL,
  ts TIMESTAMPTZ NOT NULL DEFAULT NOW()
) PARTITION BY RANGE (ts);
```
2. Создай партиции по месяцам:
```sql
CREATE TABLE metrics_2024_01 PARTITION OF metrics FOR VALUES FROM ('2024-01-01') TO ('2024-02-01');
CREATE TABLE metrics_2024_02 PARTITION OF metrics FOR VALUES FROM ('2024-02-01') TO ('2024-03-01');
-- ... по 2024-12
```
3. Вставь 1 000 000 строк с датами за 2024 год
4. `EXPLAIN ANALYZE SELECT * FROM metrics WHERE ts BETWEEN '2024-03-01' AND '2024-03-31';` — убедись что сканируется только одна партиция (partition pruning)
5. Сравни запрос к партиционированной и непартиционированной таблице с 10 000 000 строк

### Задание 2. Declarative Partitioning — LIST и HASH
1. LIST-партиционирование по статусу:
```sql
CREATE TABLE orders_partitioned (
  id BIGSERIAL, user_id BIGINT, status TEXT, total NUMERIC, created_at TIMESTAMPTZ
) PARTITION BY LIST (status);

CREATE TABLE orders_pending PARTITION OF orders_partitioned FOR VALUES IN ('pending');
CREATE TABLE orders_paid PARTITION OF orders_partitioned FOR VALUES IN ('paid');
CREATE TABLE orders_shipped PARTITION OF orders_partitioned FOR VALUES IN ('shipped', 'delivered');
CREATE TABLE orders_archived PARTITION OF orders_partitioned FOR VALUES IN ('cancelled', 'archived');
```
2. HASH-партиционирование по user_id:
```sql
CREATE TABLE events (
  id BIGSERIAL, user_id BIGINT, event_type TEXT, data JSONB, ts TIMESTAMPTZ
) PARTITION BY HASH (user_id);

CREATE TABLE events_p0 PARTITION OF events FOR VALUES WITH (MODULUS 4, REMAINDER 0);
CREATE TABLE events_p1 PARTITION OF events FOR VALUES WITH (MODULUS 4, REMAINDER 1);
CREATE TABLE events_p2 PARTITION OF events FOR VALUES WITH (MODULUS 4, REMAINDER 2);
CREATE TABLE events_p3 PARTITION OF events FOR VALUES WITH (MODULUS 4, REMAINDER 3);
```
3. Вставь данные, проверь распределение по партициям
4. Для каждого типа — какие запросы ускоряются, какие нет?
5. Многоуровневое партиционирование: RANGE по дате → HASH по user_id

### Задание 3. Управление партициями
1. Добавление новой партиции: `CREATE TABLE metrics_2025_01 PARTITION OF metrics FOR VALUES FROM ('2025-01-01') TO ('2025-02-01');`
2. Отсоединение партиции: `ALTER TABLE metrics DETACH PARTITION metrics_2024_01;` — данные остаются, но не участвуют в запросах
3. Присоединение существующей таблицы: `ALTER TABLE metrics ATTACH PARTITION old_table FOR VALUES FROM ...;`
4. Автоматическое создание партиций: напиши PL/pgSQL функцию, которая создаёт партиции на месяц вперёд
5. Напиши cron-скрипт (или Go-программу): каждый месяц создаёт новую партицию и архивирует старую (DETACH + pg_dump + DROP)

### Задание 4. Индексы на партиционированных таблицах
1. Создай индекс на родительской таблице — PostgreSQL автоматически создаёт на каждой партиции:
```sql
CREATE INDEX idx_metrics_name ON metrics(metric_name);
```
2. Проверь: `\d+ metrics_2024_01` — индекс присутствует
3. Уникальный индекс на партиционированной таблице: PRIMARY KEY или UNIQUE должен включать ключ партиционирования:
```sql
ALTER TABLE metrics ADD PRIMARY KEY (id, ts); -- ts обязателен
```
4. Частичный индекс на отдельной партиции (не на родительской)
5. Сравни производительность: один большой индекс на 10M строк vs 12 маленьких по 800K

### Задание 5. Application-level шардирование
Реализуй в Go:
1. Два PostgreSQL-инстанса (используй порты 5432 и 5434):
```go
shards := []*pgxpool.Pool{shard0Pool, shard1Pool}
func getShard(userID int64) *pgxpool.Pool {
    return shards[userID % int64(len(shards))]
}
```
2. Запись: INSERT в нужный шард по user_id
3. Чтение по user_id: запрос к конкретному шарду
4. Чтение без user_id (search): scatter-gather — запрос ко ВСЕМ шардам параллельно, merge результатов
5. Проблемы: join между шардами, глобальные уникальные ID (UUID или snowflake), миграция данных

### Задание 6. Шардирование — ключ шардирования
1. Выбери ключ шардирования для разных систем:
   - Соцсеть: user_id (все данные пользователя на одном шарде)
   - Интернет-магазин: tenant_id (мультитенантность)
   - Метрики: metric_id + time range
   - Чат: room_id (все сообщения комнаты вместе)
2. Проблема hot shard: один шард получает больше нагрузки. Как обнаружить? Как решить?
3. Resharding: добавление нового шарда. Consistent hashing — объясни и реализуй
4. Cross-shard запросы: агрегация данных со всех шардов
5. Глобальные таблицы: справочники (countries, currencies), которые одинаковы на всех шардах

### Задание 7. Citus — distributed PostgreSQL
1. Запусти Citus через Docker:
```yaml
citus-coordinator:
  image: citusdata/citus:12.1
  ports: ["5432:5432"]
  environment:
    POSTGRES_PASSWORD: pass
citus-worker-1:
  image: citusdata/citus:12.1
  environment:
    POSTGRES_PASSWORD: pass
citus-worker-2:
  image: citusdata/citus:12.1
  environment:
    POSTGRES_PASSWORD: pass
```
2. Добавь workers: `SELECT citus_add_node('citus-worker-1', 5432);`
3. Создай distributed table: `SELECT create_distributed_table('orders', 'user_id');`
4. Вставь данные через координатор — они автоматически распределятся по workers
5. Запросы: `WHERE user_id = 42` → один worker; `SELECT COUNT(*) FROM orders` → все workers → агрегация

### Задание 8. Citus — продвинутое
1. Reference tables (справочники): `SELECT create_reference_table('countries');` — копия на каждом worker
2. Colocated tables: `SELECT create_distributed_table('order_items', 'user_id', colocate_with => 'orders');` — JOIN без network
3. Реализуй запрос с JOIN между colocated tables — убедись что JOIN выполняется локально на worker
4. Cross-shard query: JOIN с non-colocated table — увидь network shuffle
5. Мониторинг: `SELECT * FROM citus_stat_statements;` — статистика распределённых запросов

### Задание 9. Foreign Data Wrapper (FDW)
1. Настрой postgres_fdw для доступа к данным на другом сервере:
```sql
CREATE EXTENSION postgres_fdw;
CREATE SERVER remote_server FOREIGN DATA WRAPPER postgres_fdw OPTIONS (host 'pg-replica', dbname 'practice', port '5432');
CREATE USER MAPPING FOR dev SERVER remote_server OPTIONS (user 'dev', password 'devpass');
IMPORT FOREIGN SCHEMA public FROM SERVER remote_server INTO foreign_schema;
```
2. Выполни запрос к foreign table — данные прозрачно читаются с другого сервера
3. Используй FDW для шардирования: каждый шард — foreign server, view объединяет данные
4. Ограничения FDW: производительность, отсутствие push-down для некоторых операций
5. Сравни FDW vs application-level шардирование: latency, удобство, гибкость

### Задание 10. Архитектура распределённой системы
Спроектируй архитектуру для e-commerce с 1 000 000 заказов/день:
1. Выбери стратегию: partitioning (одна БД) vs шардирование (несколько БД) vs Citus
2. Ключ шардирования для каждой таблицы
3. Как обеспечить глобальные уникальные ID? (UUID v7, snowflake, sequences с шагом)
4. Как делать аналитические запросы по всем шардам?
5. Как мигрировать с одной БД на шардированную без downtime?
6. Нарисуй архитектуру: приложение → PgBouncer → coordinator → shards + replicas
7. Оцени ресурсы: CPU, RAM, disk для каждого компонента
8. План capacity: когда добавлять новые шарды?
9. Disaster recovery: что делать при потере шарда?
10. Документируй все trade-offs и обоснования

---

## Чекпоинты готовности

- [ ] Умею создавать RANGE, LIST, HASH партиции
- [ ] Понимаю partition pruning и его влияние на производительность
- [ ] Умею управлять партициями: создание, отсоединение, архивирование
- [ ] Знаю ограничения: PK должен включать ключ партиционирования
- [ ] Умею реализовать application-level шардирование в Go
- [ ] Понимаю выбор ключа шардирования и его последствия
- [ ] Имею базовый опыт работы с Citus (distributed + reference tables)
- [ ] Знаю FDW и его применение
- [ ] Могу спроектировать распределённую архитектуру PostgreSQL
- [ ] Готов к проектированию highload-системы с обоснованием решений
