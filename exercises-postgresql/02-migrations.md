# 02. Миграции базы данных

## Цель
Освоить версионирование схемы БД через миграции с goose: создание, применение, откат, best practices для production.

---

## Задания

### Задание 1. Установка и первая миграция
Установи goose: `go install github.com/pressly/goose/v3/cmd/goose@latest`.
Создай директорию `migrations/`.
Создай первую миграцию: `goose -dir migrations create create_users sql`.
Напиши UP: создание таблицы `users` (id BIGSERIAL PK, email VARCHAR(255) UNIQUE NOT NULL, username VARCHAR(50), created_at TIMESTAMPTZ DEFAULT NOW()).
Напиши DOWN: `DROP TABLE IF EXISTS users;`
Примени: `goose -dir migrations postgres "postgres://dev:devpass@localhost:5432/practice?sslmode=disable" up`.
Проверь: `goose status`.

### Задание 2. Цепочка миграций
Создай 5 последовательных миграций:
1. `create_users` — таблица users
2. `create_projects` — таблица projects с FK на users
3. `create_tasks` — таблица tasks с FK на projects и users
4. `create_labels` — таблица labels + task_labels (M:N)
5. `create_comments` — таблица comments с FK на tasks и users

Примени все: `goose up`. Откати последнюю: `goose down`. Откати до версии 2: `goose down-to 2`. Примени заново: `goose up`.

### Задание 3. Миграция данных (seed)
Создай миграцию `seed_initial_data`, которая:
- UP: вставляет 5 тестовых пользователей, 3 проекта, 10 задач
- DOWN: удаляет seed-данные по конкретным ID

Используй `INSERT INTO ... VALUES` с фиксированными данными. Примени и откати несколько раз — убедись в идемпотентности.

### Задание 4. Безопасные ALTER миграции
Создай миграции для изменений:
1. Добавление nullable-колонки: `ALTER TABLE users ADD COLUMN phone VARCHAR(20);` (безопасно)
2. Добавление колонки с DEFAULT: `ALTER TABLE tasks ADD COLUMN priority VARCHAR(10) DEFAULT 'medium';`
3. Создание индекса CONCURRENTLY: `CREATE INDEX CONCURRENTLY idx_tasks_status ON tasks(status);`
4. Переименование колонки: `ALTER TABLE comments RENAME COLUMN body TO content;`

В каждой миграции напиши корректный DOWN. Примени и откати.

### Задание 5. Опасные миграции
Пойми какие миграции опасны в production:
1. `DROP COLUMN` — данные потеряны необратимо. Напиши миграцию, которая сначала помечает колонку deprecated (добавляет комментарий), и отдельную миграцию для удаления
2. `ALTER COLUMN TYPE` — может заблокировать таблицу. Напиши миграцию, которая меняет тип через создание новой колонки + копирование + переименование
3. `NOT NULL` на существующей колонке — может упасть если есть NULL. Напиши миграцию: сначала UPDATE ... SET col = default WHERE col IS NULL, затем ALTER ... SET NOT NULL
4. Добавление UNIQUE constraint — может упасть при дубликатах. Напиши миграцию с предварительной проверкой

### Задание 6. Go-миграции
Создай миграцию на Go (не SQL):
```
goose -dir migrations create backfill_user_slugs go
```
В Go-миграции:
- UP: прочитай всех users, сгенерируй slug из username (транслитерация), запиши в новую колонку
- DOWN: очисти колонку slug

Это нужно когда SQL недостаточно — сложная трансформация данных.

### Задание 7. Миграции с golang-migrate
Установи `golang-migrate`. Создай тот же набор миграций в его формате:
- `000001_create_users.up.sql` / `000001_create_users.down.sql`
Сравни с goose:
- Формат именования файлов
- CLI-команды
- Поддержка Go-миграций
- Запись версии в БД (таблица schema_migrations vs goose_db_version)

### Задание 8. Встроенные миграции в Go-приложение
Напиши Go-программу, которая при старте автоматически применяет миграции:
```go
import "github.com/pressly/goose/v3"
//go:embed migrations/*.sql
var embedMigrations embed.FS
```
Используй `goose.SetBaseFS(embedMigrations)` и `goose.Up(db, "migrations")`.
Приложение должно: подключиться к БД → применить миграции → вывести текущую версию → запустить основную логику.

### Задание 9. Параллельные миграции и блокировки
Разберись с проблемами конкурентного применения:
1. Два экземпляра приложения стартуют одновременно — оба пытаются мигрировать. Как goose решает это? (advisory lock)
2. Напиши миграцию, которая использует `CREATE INDEX CONCURRENTLY` — пойми почему это нельзя делать внутри транзакции
3. Настрой `goose.SetTableName("custom_versions")` — для разных приложений, использующих одну БД
4. Напиши миграцию с `statement_timeout`: `SET statement_timeout = '5s';` — предотвращение зависания

### Задание 10. CI/CD и стратегия миграций
Разработай стратегию миграций для production:
1. Напиши Makefile с командами: `migrate-up`, `migrate-down`, `migrate-status`, `migrate-create NAME=...`
2. Напиши скрипт проверки: все миграции имеют DOWN, нет DROP COLUMN без предупреждения
3. Опиши процесс деплоя: мигрировать ДО деплоя нового кода (expand) или ПОСЛЕ (contract)?
4. Напиши docker-compose сервис `migrator`, который применяет миграции перед стартом основного приложения
5. Создай документ с правилами миграций для команды: именование, что можно/нельзя, процесс ревью

---

## Чекпоинты готовности

- [ ] Умею создавать и применять SQL-миграции через goose
- [ ] Знаю команды: up, down, down-to, status, create
- [ ] Умею писать корректный DOWN для каждой миграции
- [ ] Понимаю опасности ALTER в production (блокировки, потеря данных)
- [ ] Знаю как безопасно добавлять NOT NULL, менять тип, удалять колонку
- [ ] Умею встраивать миграции в Go-приложение через embed.FS
- [ ] Понимаю проблему конкурентного применения миграций
- [ ] Знаю разницу между goose и golang-migrate
- [ ] Умею настроить CI/CD pipeline с миграциями
- [ ] Могу разработать стратегию миграций для production-проекта
