# 06. Транзакции и блокировки

## Цель
Глубоко понять механизмы транзакций PostgreSQL: уровни изоляции, блокировки, deadlocks, MVCC. Уметь применять в Go.

---

## Задания

### Задание 1. Основы транзакций
1. Выполни транзакцию вручную в psql:
```sql
BEGIN;
INSERT INTO users (email, username) VALUES ('tx@test.com', 'txuser');
SELECT * FROM users WHERE email = 'tx@test.com'; -- видишь строку
ROLLBACK;
SELECT * FROM users WHERE email = 'tx@test.com'; -- строки нет
```
2. Повтори с COMMIT вместо ROLLBACK — строка сохранена
3. Транзакция с ошибкой: BEGIN → INSERT (ОК) → INSERT (дубликат email) → ошибка → весь блок отменён
4. SAVEPOINT: BEGIN → INSERT → SAVEPOINT sp1 → INSERT (ошибка) → ROLLBACK TO sp1 → COMMIT (первый INSERT сохранён)
5. Напиши Go-код с pgx: `tx, _ := conn.Begin(ctx)` → defer tx.Rollback → операции → tx.Commit()

### Задание 2. Read Committed (уровень по умолчанию)
Открой два терминала psql (два соединения).
1. Терминал 1: BEGIN; SELECT SUM(total) FROM orders WHERE user_id = 1;
   Терминал 2: UPDATE orders SET total = total + 100 WHERE user_id = 1; COMMIT;
   Терминал 1: SELECT SUM(total) FROM orders WHERE user_id = 1; -- видишь новое значение!
   → Non-repeatable read
2. Терминал 1: BEGIN; SELECT COUNT(*) FROM orders WHERE user_id = 1;
   Терминал 2: INSERT INTO orders (user_id, status, total) VALUES (1, 'pending', 500); COMMIT;
   Терминал 1: SELECT COUNT(*) FROM orders WHERE user_id = 1; -- количество изменилось!
   → Phantom read
3. Документируй: в Read Committed каждый SELECT видит последний commit на момент выполнения
4. Почему это безопасно для большинства веб-приложений?
5. Lost update: два терминала читают total, прибавляют 100, пишут — один update потерян. Как предотвратить?

### Задание 3. Repeatable Read
1. Повтори эксперименты из задания 2 с `BEGIN ISOLATION LEVEL REPEATABLE READ;`
2. Non-repeatable read: убедись, что повторный SELECT возвращает те же данные (даже после commit в другом терминале)
3. Phantom read: убедись, что INSERT в другом терминале не виден
4. Serialization error: оба терминала пытаются обновить одну строку:
   T1: BEGIN REPEATABLE READ; UPDATE orders SET total = 500 WHERE id = 1;
   T2: BEGIN REPEATABLE READ; UPDATE orders SET total = 600 WHERE id = 1; -- ждёт
   T1: COMMIT;
   T2: ERROR: could not serialize access
5. Напиши Go-код с retry при serialization error:
```go
for retries := 0; retries < 3; retries++ {
    tx, _ := conn.BeginTx(ctx, pgx.TxOptions{IsoLevel: pgx.RepeatableRead})
    // ... операции ...
    if err := tx.Commit(ctx); err != nil {
        if isSerializationError(err) { continue }
        return err
    }
    break
}
```

### Задание 4. Serializable
1. `BEGIN ISOLATION LEVEL SERIALIZABLE;` — самый строгий уровень
2. Write skew anomaly: два врача хотят взять отпуск, минимум 1 должен остаться:
```sql
-- Таблица: doctors (id, name, on_call BOOLEAN)
-- T1: видит 2 on_call, снимает себя → T2: видит 2 on_call, снимает себя → оба off
-- В Serializable один из них получит ошибку
```
3. Реализуй сценарий и убедись, что Serializable предотвращает аномалию
4. Замерь overhead: выполни 1000 транзакций в Read Committed и Serializable — сравни скорость
5. Когда использовать Serializable: финансовые операции, бронирование, инвентарь

### Задание 5. Блокировки строк
1. `SELECT ... FOR UPDATE` — блокирует строки для обновления:
   T1: BEGIN; SELECT * FROM orders WHERE id = 1 FOR UPDATE;
   T2: BEGIN; SELECT * FROM orders WHERE id = 1 FOR UPDATE; -- ждёт T1
   T1: UPDATE ... COMMIT;
   T2: получает строку
2. `FOR NO KEY UPDATE` — мягче, не блокирует FK-связанные операции
3. `FOR SHARE` — разрешает другим читать с FOR SHARE, но блокирует FOR UPDATE
4. `SKIP LOCKED` — пропустить заблокированные строки (для очередей):
```sql
SELECT * FROM tasks WHERE status = 'pending' ORDER BY created_at LIMIT 1 FOR UPDATE SKIP LOCKED;
```
5. `NOWAIT` — вернуть ошибку вместо ожидания:
```sql
SELECT * FROM orders WHERE id = 1 FOR UPDATE NOWAIT;
-- ERROR: could not obtain lock on row
```

### Задание 6. Advisory Locks
1. Session-level advisory lock:
```sql
SELECT pg_advisory_lock(12345); -- захватить
-- ... критическая секция ...
SELECT pg_advisory_unlock(12345); -- освободить
```
2. Transaction-level: `pg_advisory_xact_lock(12345)` — автоматически освобождается при COMMIT/ROLLBACK
3. Try-lock (неблокирующий): `SELECT pg_try_advisory_lock(12345);` — возвращает true/false
4. Реализуй в Go: distributed cron — только один экземпляр выполняет задачу:
```go
row := conn.QueryRow(ctx, "SELECT pg_try_advisory_lock($1)", jobID)
var acquired bool
row.Scan(&acquired)
if !acquired { return } // другой экземпляр уже выполняет
defer conn.Exec(ctx, "SELECT pg_advisory_unlock($1)", jobID)
```
5. Используй advisory lock для миграций — предотврати одновременное выполнение

### Задание 7. Deadlocks
1. Создай deadlock:
   T1: BEGIN; UPDATE orders SET total = 100 WHERE id = 1;
   T2: BEGIN; UPDATE orders SET total = 200 WHERE id = 2;
   T1: UPDATE orders SET total = 100 WHERE id = 2; -- ждёт T2
   T2: UPDATE orders SET total = 200 WHERE id = 1; -- DEADLOCK! PostgreSQL убивает одну транзакцию
2. Проверь лог: `ERROR: deadlock detected`
3. Предотвращение: всегда блокируй строки в одинаковом порядке (по ID по возрастанию)
4. Настрой `deadlock_timeout`: `SET deadlock_timeout = '1s';`
5. Напиши Go-код, который корректно обрабатывает deadlock и делает retry

### Задание 8. MVCC (Multi-Version Concurrency Control)
1. Пойми механизм: PostgreSQL хранит несколько версий строки (xmin, xmax)
```sql
SELECT xmin, xmax, * FROM orders LIMIT 5;
```
2. Обнови строку — увидь, что xmin изменился (новая версия)
3. Начни транзакцию, обнови строку, не коммить. В другом терминале — прочитай (видишь старую версию)
4. Мёртвые строки (dead tuples): после UPDATE старая версия остаётся. Проверь:
```sql
SELECT relname, n_dead_tup, n_live_tup FROM pg_stat_user_tables WHERE relname = 'orders';
```
5. VACUUM: запусти `VACUUM orders;` — мёртвые строки очищены. `VACUUM FULL orders;` — перестроение таблицы

### Задание 9. Транзакции в Go — паттерны
Реализуй в Go:
1. Базовая транзакция: создание заказа + позиций заказа в одной транзакции
2. Transaction helper с автоматическим rollback/commit:
```go
func WithTx(ctx context.Context, pool *pgxpool.Pool, fn func(tx pgx.Tx) error) error
```
3. Retry-логика для Repeatable Read: автоматический retry при serialization error
4. Nested transactions через SAVEPOINT:
```go
func WithSavepoint(ctx context.Context, tx pgx.Tx, name string, fn func() error) error
```
5. Тест: запусти 100 горутин, каждая инкрементирует счётчик в транзакции. Проверь, что итоговое значение = 100 (без race condition)

### Задание 10. Транзакции в highload
1. Оптимизация: держи транзакции как можно короче. Измерь lock contention при длинных vs коротких транзакциях
2. Реализуй Outbox pattern: в одной транзакции сохрани данные + событие в таблицу outbox. Отдельный worker читает outbox и публикует в Kafka
3. Two-Phase Commit (2PC): `PREPARE TRANSACTION 'tx_id';` → `COMMIT PREPARED 'tx_id';` — для распределённых транзакций
4. Saga pattern: реализуй цепочку операций с компенсирующими транзакциями (бронирование: резерв → оплата → подтверждение, при ошибке — компенсация)
5. Мониторинг: напиши запрос для поиска "застрявших" транзакций:
```sql
SELECT pid, age(now(), xact_start), state, query
FROM pg_stat_activity WHERE state = 'idle in transaction' AND xact_start < now() - interval '5 minutes';
```

---

## Чекпоинты готовности

- [ ] Понимаю BEGIN, COMMIT, ROLLBACK, SAVEPOINT
- [ ] Знаю все уровни изоляции и их аномалии (dirty read, non-repeatable read, phantom read, serialization anomaly)
- [ ] Могу воспроизвести каждую аномалию в двух терминалах
- [ ] Умею использовать FOR UPDATE, FOR SHARE, SKIP LOCKED, NOWAIT
- [ ] Знаю advisory locks и когда они нужны
- [ ] Могу создать и предотвратить deadlock
- [ ] Понимаю MVCC: xmin, xmax, dead tuples, VACUUM
- [ ] Умею писать транзакции в Go с retry-логикой
- [ ] Знаю паттерны: Outbox, Saga, 2PC
- [ ] Могу мониторить и диагностировать проблемы с транзакциями
