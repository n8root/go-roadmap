# Упражнения по PostgreSQL

Практические упражнения для Go-разработчика: от базового SQL до репликации и шардирования.

## Запуск

```bash
# Базовый запуск (только PostgreSQL)
docker compose up -d postgres-master

# С pgAdmin
docker compose --profile tools up -d

# С репликой (для упражнений 09-10)
docker compose --profile replication up -d

# Подключение через psql
docker exec -it pg-master psql -U dev -d practice
```

## Структура

| #  | Тема | Фокус |
|----|------|-------|
| 01 | DDL и типы данных | CREATE, ALTER, DROP, типы PostgreSQL |
| 02 | Миграции | goose, версионирование схемы |
| 03 | DML — CRUD операции | INSERT, SELECT, UPDATE, DELETE |
| 04 | JOIN и подзапросы | Все виды JOIN, CTE, EXISTS |
| 05 | Индексы | B-tree, GIN, GiST, частичные, составные |
| 06 | Транзакции | Уровни изоляции, блокировки, deadlock |
| 07 | Функции и триггеры | PL/pgSQL, триггеры, аудит |
| 08 | EXPLAIN и оптимизация | Планы запросов, оптимизация, pg_stat |
| 09 | Репликация | Streaming replication, failover |
| 10 | Шардирование и партиционирование | Declarative partitioning, Citus, highload |

Каждое упражнение содержит 10 заданий с возрастающей сложностью и чекпоинты для самопроверки.

## Подключение из Go

```
host=localhost port=5432 user=dev password=devpass dbname=practice sslmode=disable
```
