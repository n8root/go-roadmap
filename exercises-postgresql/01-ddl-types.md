# 01. DDL и типы данных PostgreSQL

## Цель
Освоить создание таблиц, все типы данных PostgreSQL, ограничения целостности и связи между таблицами.

---

## Задания

### Задание 1. Создание базовых таблиц
Создай таблицы для системы управления проектами:
- `users` (id BIGSERIAL PK, email VARCHAR(255) UNIQUE NOT NULL, username VARCHAR(50) UNIQUE NOT NULL, password_hash TEXT NOT NULL, created_at TIMESTAMPTZ DEFAULT NOW())
- `projects` (id BIGSERIAL PK, name VARCHAR(200) NOT NULL, description TEXT, owner_id BIGINT FK → users, status VARCHAR(20) DEFAULT 'active', created_at TIMESTAMPTZ DEFAULT NOW())

Проверь структуру через `\d users` и `\d projects`.

### Задание 2. Все типы данных
Создай таблицу `type_showcase`, которая демонстрирует все основные типы:
- `id UUID DEFAULT gen_random_uuid() PRIMARY KEY`
- `small_num SMALLINT`, `regular_num INTEGER`, `big_num BIGINT`
- `price NUMERIC(12,2)`, `ratio DOUBLE PRECISION`
- `is_active BOOLEAN DEFAULT true`
- `name VARCHAR(100)`, `bio TEXT`, `code CHAR(6)`
- `birth_date DATE`, `login_time TIME`, `created_at TIMESTAMPTZ`, `duration INTERVAL`
- `tags TEXT[]`, `scores INTEGER[]`
- `metadata JSONB`
- `ip_addr INET`

Вставь 3 строки с заполнением ВСЕХ колонок. Прочитай и убедись что типы работают.

### Задание 3. ENUM и составные типы
Создай ENUM тип `task_priority` со значениями: `low`, `medium`, `high`, `critical`.
Создай ENUM тип `task_status` со значениями: `todo`, `in_progress`, `review`, `done`.
Создай таблицу `tasks` с колонками:
- `id BIGSERIAL PK`
- `title VARCHAR(300) NOT NULL`
- `priority task_priority DEFAULT 'medium'`
- `status task_status DEFAULT 'todo'`
- `project_id BIGINT FK → projects ON DELETE CASCADE`
- `assignee_id BIGINT FK → users ON DELETE SET NULL`
- `due_date DATE`
- `created_at TIMESTAMPTZ DEFAULT NOW()`

Вставь 10 задач с разными приоритетами и статусами.

### Задание 4. Все виды связей
Создай таблицы, демонстрирующие все типы связей:
- **Один к одному**: `user_profiles` (user_id BIGINT UNIQUE FK → users, avatar_url TEXT, bio TEXT)
- **Один ко многим**: `comments` (id BIGSERIAL, task_id BIGINT FK → tasks, author_id BIGINT FK → users, body TEXT)
- **Многие ко многим**: `task_labels` — связь между tasks и новой таблицей `labels` (id SERIAL, name VARCHAR(50) UNIQUE, color VARCHAR(7))

Заполни данными: каждый пользователь имеет профиль, задачи имеют комментарии, к задачам привязаны метки.

### Задание 5. CHECK-ограничения
Добавь ограничения к существующим таблицам:
- `users`: email должен содержать `@` → `CHECK (email LIKE '%@%')`
- `projects`: status может быть только 'active', 'archived', 'deleted'
- `tasks`: due_date не может быть в прошлом при создании (через DEFAULT + CHECK)
- Создай таблицу `time_entries` (id, task_id, user_id, hours NUMERIC CHECK (hours > 0 AND hours <= 24), date DATE, description TEXT) с ограничением уникальности `UNIQUE(task_id, user_id, date)`

Попробуй вставить данные, нарушающие каждое ограничение, — убедись что ошибки информативны.

### Задание 6. ALTER TABLE
Выполни серию изменений:
1. Добавь колонку `phone VARCHAR(20)` в `users`
2. Добавь колонку `estimated_hours NUMERIC(6,1) DEFAULT 0` в `tasks`
3. Переименуй `tasks.body` → нет, переименуй `comments.body` → `content`
4. Измени тип `projects.description` с TEXT на VARCHAR(2000)
5. Добавь составное ограничение UNIQUE(project_id, title) в `tasks`
6. Добавь DEFAULT значение для `tasks.due_date` → `CURRENT_DATE + INTERVAL '7 days'`

Проверь каждое изменение через `\d table_name`.

### Задание 7. CASCADE и ссылочная целостность
Проверь поведение при удалении:
1. Удали пользователя, у которого есть проекты → что произойдёт? (RESTRICT по умолчанию)
2. Измени FK `projects.owner_id` на `ON DELETE CASCADE` → удали пользователя → убедись что проект удалён
3. Измени FK `tasks.assignee_id` на `ON DELETE SET NULL` → удали пользователя → убедись что assignee стал NULL
4. Попробуй удалить label, привязанный к задаче → настрой CASCADE на связующей таблице
5. Создай цепочку: user → project → task → comment. Удали user — убедись что вся цепочка удалена.

### Задание 8. Временные и неуправляемые таблицы
1. Создай `TEMPORARY TABLE temp_report` — убедись, что она пропадает после отключения
2. Создай `UNLOGGED TABLE fast_logs` (id BIGSERIAL, message TEXT, ts TIMESTAMPTZ) — для данных, которые не критичны при crash
3. Создай таблицу через `CREATE TABLE ... AS SELECT ...` — скопируй данные из tasks
4. Создай таблицу `CREATE TABLE ... (LIKE tasks INCLUDING ALL)` — копия структуры
5. Сравни INSERT-производительность LOGGED vs UNLOGGED на 100 000 строках через `generate_series`

### Задание 9. Схемы (schemas)
1. Создай schema `audit`: `CREATE SCHEMA audit;`
2. Создай в ней `audit.action_log` (id, table_name, action, old_data JSONB, new_data JSONB, user_id, ts)
3. Создай schema `reporting` с таблицей для агрегированных данных
4. Настрой `search_path`: `SET search_path TO public, audit, reporting;`
5. Убедись, что таблицы из разных схем доступны и не конфликтуют

### Задание 10. Проектирование схемы для highload
Спроектируй схему для системы мониторинга (аналог Prometheus):
- `metrics` — описание метрик (id, name, type ENUM (counter, gauge, histogram), labels JSONB, created_at)
- `metric_values` — значения (metric_id, value DOUBLE PRECISION, labels JSONB, ts TIMESTAMPTZ) — ожидается миллионы записей/день
- `alerts` — правила алертов (id, metric_id, condition TEXT, threshold NUMERIC, is_active BOOLEAN)
- `alert_events` — срабатывания (id, alert_id, value NUMERIC, ts TIMESTAMPTZ, resolved_at TIMESTAMPTZ)

Подумай:
- Какие типы данных оптимальны для каждого поля?
- Где нужен BIGSERIAL vs SERIAL?
- Какие ограничения целостности?
- Почему metric_values не должна иметь BIGSERIAL PK?

---

## Чекпоинты готовности

- [ ] Умею создавать таблицы с любыми типами данных PostgreSQL
- [ ] Понимаю разницу между VARCHAR, TEXT, CHAR
- [ ] Знаю когда использовать NUMERIC vs DOUBLE PRECISION (деньги vs метрики)
- [ ] Умею создавать и использовать ENUM типы
- [ ] Знаю все виды ограничений: PK, FK, UNIQUE, NOT NULL, CHECK, DEFAULT
- [ ] Умею создавать связи: 1:1, 1:N, M:N
- [ ] Знаю разницу между ON DELETE CASCADE, SET NULL, RESTRICT
- [ ] Умею модифицировать таблицы через ALTER TABLE
- [ ] Понимаю что такое schemas и search_path
- [ ] Могу спроектировать схему для highload-системы с обоснованием выбора типов
