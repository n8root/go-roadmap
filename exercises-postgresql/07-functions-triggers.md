# 07. Функции и триггеры

## Цель
Освоить PL/pgSQL: функции, процедуры, триггеры. Уметь автоматизировать логику на стороне БД.

---

## Задания

### Задание 1. Простые SQL-функции
1. Функция `user_order_count(uid BIGINT) RETURNS BIGINT` — количество заказов пользователя
2. Функция `format_price(amount NUMERIC) RETURNS TEXT` — форматирование цены: 1234.50 → '1 234,50 ₽'
3. Функция `is_email_valid(email TEXT) RETURNS BOOLEAN` — проверка формата email через регулярку
4. Вызови каждую в SELECT: `SELECT id, username, user_order_count(id) FROM users;`
5. Используй в WHERE: `SELECT * FROM users WHERE user_order_count(id) > 5;`

### Задание 2. PL/pgSQL функции с логикой
1. Функция `get_user_rank(uid BIGINT) RETURNS TEXT` — возвращает ранг пользователя:
   - 0 заказов → 'new'
   - 1-5 → 'bronze'
   - 6-20 → 'silver'
   - 21-50 → 'gold'
   - 51+ → 'platinum'
   Используй IF/ELSIF/ELSE
2. Функция `calculate_discount(uid BIGINT, amount NUMERIC) RETURNS NUMERIC` — скидка зависит от ранга
3. Функция с циклом: `generate_report(start_date DATE, end_date DATE) RETURNS TABLE(day DATE, order_count BIGINT, total_revenue NUMERIC)` — итерация по дням
4. Функция с обработкой исключений: `safe_divide(a NUMERIC, b NUMERIC) RETURNS NUMERIC` — EXCEPTION WHEN division_by_zero
5. Вызови функции из Go через pgx

### Задание 3. Функции, возвращающие наборы строк
1. `RETURNS TABLE(...)` — функция `get_project_summary(pid BIGINT)`, возвращающая статистику по проекту
2. `RETURNS SETOF record` — функция, возвращающая строки из разных таблиц в зависимости от параметра
3. `RETURN QUERY` — внутри функции выполни SELECT и верни результат
4. `RETURN NEXT` — построй результат построчно (в цикле)
5. Используй функцию в FROM: `SELECT * FROM get_project_summary(1);`

### Задание 4. Процедуры (PROCEDURE)
1. Создай процедуру `archive_old_orders(days_old INTEGER)`:
   - Начинает транзакцию (внутри процедуры)
   - Переносит заказы старше N дней в таблицу `archived_orders`
   - Удаляет из `orders`
   - Commit
2. Вызови: `CALL archive_old_orders(90);`
3. Процедура с OUT-параметрами: `PROCEDURE process_refund(order_id BIGINT, OUT success BOOLEAN, OUT message TEXT)`
4. Процедура с промежуточными COMMIT: обработка большого объёма данных батчами (COMMIT каждые 1000 строк)
5. Сравни: когда функция, когда процедура? (процедура — когда нужен контроль транзакций)

### Задание 5. Триггеры — основы
1. Триггер `set_updated_at`: автоматически устанавливает `updated_at = NOW()` при UPDATE:
```sql
CREATE OR REPLACE FUNCTION trigger_set_updated_at() RETURNS TRIGGER AS $$
BEGIN
  NEW.updated_at = NOW();
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_users_updated_at BEFORE UPDATE ON users
FOR EACH ROW EXECUTE FUNCTION trigger_set_updated_at();
```
2. Примени к таблицам: users, projects, tasks
3. Проверь: обнови строку, убедись что updated_at изменился автоматически
4. BEFORE vs AFTER: BEFORE может модифицировать NEW, AFTER — нет (для аудита)
5. FOR EACH ROW vs FOR EACH STATEMENT: в чём разница? Когда что?

### Задание 6. Триггеры — аудит
Создай полноценную систему аудита:
1. Таблица `audit.changes` (id, table_name, operation, old_data JSONB, new_data JSONB, changed_by TEXT, changed_at TIMESTAMPTZ)
2. Универсальная триггер-функция:
```sql
CREATE OR REPLACE FUNCTION audit.log_changes() RETURNS TRIGGER AS $$
BEGIN
  IF TG_OP = 'INSERT' THEN
    INSERT INTO audit.changes (table_name, operation, new_data, changed_at)
    VALUES (TG_TABLE_NAME, 'INSERT', to_jsonb(NEW), NOW());
  ELSIF TG_OP = 'UPDATE' THEN
    INSERT INTO audit.changes (table_name, operation, old_data, new_data, changed_at)
    VALUES (TG_TABLE_NAME, 'UPDATE', to_jsonb(OLD), to_jsonb(NEW), NOW());
  ELSIF TG_OP = 'DELETE' THEN
    INSERT INTO audit.changes (table_name, operation, old_data, changed_at)
    VALUES (TG_TABLE_NAME, 'DELETE', to_jsonb(OLD), NOW());
  END IF;
  RETURN COALESCE(NEW, OLD);
END;
$$ LANGUAGE plpgsql;
```
3. Навесь триггер на users, projects, tasks
4. Выполни CRUD-операции и проверь лог аудита
5. Напиши запрос: история изменений конкретной строки

### Задание 7. Триггеры — валидация и автоматизация
1. Триггер валидации: при INSERT в orders проверь, что user_id существует и активен
2. Триггер автоматического пересчёта: при INSERT/UPDATE/DELETE в order_items автоматически пересчитай orders.total
3. Триггер нотификации: при INSERT в orders выполни `NOTIFY new_order, order_id::text` — Go-приложение может слушать
4. Триггер soft delete: перехвати DELETE на tasks, вместо удаления установи deleted_at = NOW()
5. Триггер ограничения: не разрешай больше 100 задач в одном проекте (COUNT + RAISE EXCEPTION)

### Задание 8. LISTEN/NOTIFY
1. В psql: `LISTEN new_order;` — в другом терминале: `NOTIFY new_order, 'order_id:42';`
2. Напиши Go-код, который слушает канал через pgx:
```go
conn.Exec(ctx, "LISTEN new_order")
for {
    notification, _ := conn.WaitForNotification(ctx)
    fmt.Printf("Channel: %s, Payload: %s\n", notification.Channel, notification.Payload)
}
```
3. Создай триггер, который делает NOTIFY при создании заказа
4. Go-приложение: слушает NOTIFY → инвалидирует кэш Redis при изменении данных
5. Несколько каналов: LISTEN orders_channel, LISTEN users_channel — обработка разных событий

### Задание 9. Оптимизация функций
1. `IMMUTABLE` vs `STABLE` vs `VOLATILE`:
   - IMMUTABLE: `format_price` (одинаковый результат для одних аргументов)
   - STABLE: `user_order_count` (может измениться в пределах транзакции)
   - VOLATILE: `random()` (каждый вызов — разный результат)
2. Замерь разницу: IMMUTABLE функция в WHERE вызывается один раз, VOLATILE — для каждой строки
3. `PARALLEL SAFE` — разрешает параллельное выполнение функции
4. `COST` — подсказка оптимизатору о стоимости функции: `COST 100` для тяжёлых функций
5. Избегай N+1: не вызывай функцию в SELECT для каждой строки — перепиши через JOIN или подзапрос

### Задание 10. Функции для Go-приложения
Реализуй полезные функции для реального приложения:
1. `create_order_with_items(uid BIGINT, items JSONB) RETURNS BIGINT` — создание заказа с позициями атомарно
2. `get_dashboard_stats() RETURNS JSONB` — агрегированная статистика одним запросом (вместо 5 отдельных)
3. `search_products(query TEXT, filters JSONB, page INT, per_page INT) RETURNS TABLE(...)` — поиск с фильтрами и пагинацией
4. `transfer_funds(from_uid BIGINT, to_uid BIGINT, amount NUMERIC) RETURNS BOOLEAN` — перевод средств с блокировкой
5. Вызови каждую из Go через pgx и обработай результат

---

## Чекпоинты готовности

- [ ] Умею создавать SQL и PL/pgSQL функции
- [ ] Знаю разницу между FUNCTION и PROCEDURE
- [ ] Умею писать функции, возвращающие TABLE и SETOF
- [ ] Знаю все виды триггеров: BEFORE/AFTER, INSERT/UPDATE/DELETE, ROW/STATEMENT
- [ ] Могу реализовать систему аудита через триггеры
- [ ] Умею использовать LISTEN/NOTIFY из Go
- [ ] Понимаю IMMUTABLE/STABLE/VOLATILE и их влияние на производительность
- [ ] Могу автоматизировать бизнес-логику через триггеры
- [ ] Умею вызывать функции PostgreSQL из Go через pgx
- [ ] Понимаю когда логику держать в БД, а когда в приложении
