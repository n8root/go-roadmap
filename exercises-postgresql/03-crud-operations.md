# 03. DML — CRUD операции

## Цель
Довести до автоматизма все операции вставки, выборки, обновления и удаления данных, включая продвинутые конструкции.

---

## Задания

### Задание 1. INSERT во всех формах
Используя таблицы из упражнения 01:
1. Вставь 5 пользователей по одному с RETURNING id, created_at
2. Вставь 10 пользователей одним запросом (batch insert)
3. Используй `INSERT INTO ... SELECT` — скопируй пользователей в таблицу `archived_users` (создай её)
4. Используй `INSERT ... ON CONFLICT (email) DO UPDATE SET username = EXCLUDED.username` — вставь пользователя с дублирующим email
5. Используй `INSERT ... ON CONFLICT DO NOTHING` — попробуй вставить дубликат, убедись что ошибки нет

### Задание 2. Массовая вставка данных
1. Вставь 100 000 строк в таблицу `metric_values` через `generate_series`:
```sql
INSERT INTO metric_values (metric_id, value, ts)
SELECT 1, random() * 100, generate_series('2024-01-01', '2024-12-31', '5 minutes'::interval);
```
2. Замерь время вставки через `\timing`
3. Вставь те же 100 000 строк через COPY (создай CSV файл)
4. Сравни время INSERT vs COPY
5. Вставь 1 000 000 строк — какой метод быстрее и на сколько?

### Задание 3. SELECT — фильтрация и сортировка
Напиши запросы:
1. Все задачи со статусом 'in_progress' или 'review', отсортированные по приоритету (critical первый)
2. Пользователи, зарегистрированные за последние 30 дней, у которых email на @gmail.com (ILIKE)
3. Задачи без исполнителя (assignee_id IS NULL) с дедлайном в ближайшую неделю
4. Продукты с ценой BETWEEN 100 AND 1000, отсортированные по цене DESC, LIMIT 20 OFFSET 40
5. Cursor-based пагинация: `WHERE id > $1 ORDER BY id LIMIT 20` — реализуй для 3 страниц

### Задание 4. Агрегатные функции и GROUP BY
1. Количество задач по каждому статусу: `GROUP BY status`
2. Для каждого проекта: количество задач, количество завершённых, процент завершения
3. Средний, минимальный, максимальный estimated_hours по приоритету
4. Пользователи с более чем 5 задачами (HAVING)
5. Количество задач, созданных по дням за последний месяц: `DATE_TRUNC('day', created_at)`
6. Нарастающий итог: для каждой даты — сколько всего задач было создано к этому моменту (window function hint)

### Задание 5. UPDATE — все варианты
1. Обнови статус задачи по ID, верни обновлённую строку через RETURNING
2. Обнови все задачи проекта: смени статус на 'archived' с WHERE project_id = ...
3. UPDATE с подзапросом: установи estimated_hours = средний estimated_hours по проекту для задач, где он NULL
4. UPDATE с FROM (JOIN): обнови задачи — установи assignee_id владельцу проекта для задач без исполнителя
```sql
UPDATE tasks t SET assignee_id = p.owner_id
FROM projects p WHERE t.project_id = p.id AND t.assignee_id IS NULL;
```
5. Условный UPDATE с CASE: измени приоритет задач — если просрочена, приоритет = 'critical'

### Задание 6. DELETE и TRUNCATE
1. Удали комментарии старше 90 дней с RETURNING — посчитай удалённые
2. Удали пользователя с CASCADE — проверь удаление всех связанных данных
3. Soft delete: добавь колонку `deleted_at TIMESTAMPTZ` к tasks. Вместо DELETE делай `UPDATE SET deleted_at = NOW()`. Создай VIEW `active_tasks` без удалённых
4. Сравни производительность DELETE FROM big_table и TRUNCATE big_table на таблице с 500 000 строк
5. TRUNCATE с RESTART IDENTITY vs без — в чём разница для SERIAL/BIGSERIAL

### Задание 7. CTE (Common Table Expressions)
1. Напиши CTE для подсчёта: сначала найди проекты с > 5 задачами, затем для каждого выведи количество завершённых
2. Используй несколько CTE в одном запросе: active_users → their_projects → task_counts
3. CTE с модификацией: `WITH deleted AS (DELETE FROM tasks WHERE status = 'done' RETURNING *) SELECT COUNT(*) FROM deleted;`
4. Рекурсивный CTE: обойди дерево категорий (parent_id → id) и выведи полный путь
5. Рекурсивный CTE: генерация дат — все рабочие дни текущего месяца

### Задание 8. UPSERT-паттерны для Go
Напиши SQL-запросы, которые будешь использовать в Go:
1. Create or update user profile: `INSERT ... ON CONFLICT (user_id) DO UPDATE SET ... RETURNING *`
2. Bulk upsert: `INSERT INTO ... VALUES ($1,$2), ($3,$4) ... ON CONFLICT ... DO UPDATE`
3. Conditional upsert: обновляй только если новые данные "свежее" (по timestamp)
4. Increment counter: `INSERT INTO counters (key, value) VALUES ($1, 1) ON CONFLICT (key) DO UPDATE SET value = counters.value + 1 RETURNING value`
5. Реализуй каждый из этих запросов в Go через pgx

### Задание 9. Window Functions
1. `ROW_NUMBER()` — пронумеруй задачи в каждом проекте по дате создания
2. `RANK()` и `DENSE_RANK()` — ранжируй пользователей по количеству задач
3. `LAG()` и `LEAD()` — для каждой metric_value покажи предыдущее и следующее значение
4. `SUM() OVER()` — нарастающий итог estimated_hours по проекту
5. `PARTITION BY` + frame: среднее за скользящее окно 7 дней для metric_values

### Задание 10. Сложные аналитические запросы
Напиши запросы для dashboard проектной системы:
1. Топ-5 пользователей по количеству завершённых задач за текущий месяц с процентом от общего
2. Прогнозируемая дата завершения проекта (на основе текущей скорости закрытия задач)
3. "Burndown chart" данные: количество оставшихся задач по дням
4. Найди "бутылочные горлышки": задачи в статусе 'review' дольше 3 дней
5. Сводная таблица (pivot): строки — проекты, столбцы — статусы, значения — количество задач

```sql
SELECT p.name,
  COUNT(*) FILTER (WHERE t.status = 'todo') AS todo,
  COUNT(*) FILTER (WHERE t.status = 'in_progress') AS in_progress,
  COUNT(*) FILTER (WHERE t.status = 'review') AS review,
  COUNT(*) FILTER (WHERE t.status = 'done') AS done
FROM projects p LEFT JOIN tasks t ON p.id = t.project_id
GROUP BY p.name;
```

---

## Чекпоинты готовности

- [ ] Могу написать INSERT в любой форме: одиночный, batch, SELECT, UPSERT
- [ ] Знаю разницу INSERT vs COPY по производительности
- [ ] Свободно использую WHERE с AND/OR/IN/BETWEEN/LIKE/IS NULL
- [ ] Умею агрегировать данные с GROUP BY и HAVING
- [ ] Знаю все формы UPDATE: простой, с подзапросом, с FROM/JOIN
- [ ] Понимаю разницу DELETE vs TRUNCATE и когда что использовать
- [ ] Умею писать CTE, включая рекурсивные
- [ ] Знаю основные window functions: ROW_NUMBER, RANK, LAG, SUM OVER
- [ ] Могу написать сложный аналитический запрос с несколькими CTE и window functions
- [ ] Умею реализовать UPSERT-паттерны для Go-приложений
