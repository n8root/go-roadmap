# 09. Репликация

## Цель
Настроить и понять streaming replication, logical replication, failover. Уметь использовать реплики из Go.

---

## Задания

### Задание 1. Streaming Replication — настройка master
Используй docker-compose из этой папки (profile: replication).
1. Настрой master (postgresql.conf):
```
wal_level = replica
max_wal_senders = 3
max_replication_slots = 3
hot_standby = on
```
2. Создай пользователя для репликации:
```sql
CREATE ROLE replicator WITH REPLICATION LOGIN PASSWORD 'replpass';
```
3. Настрой pg_hba.conf: `host replication replicator 0.0.0.0/0 md5`
4. Создай replication slot: `SELECT pg_create_physical_replication_slot('replica1');`
5. Проверь: `SELECT * FROM pg_replication_slots;`

### Задание 2. Streaming Replication — настройка replica
1. Создай базовый backup: `pg_basebackup -h pg-master -U replicator -D /var/lib/postgresql/data -Fp -Xs -R`
2. Флаг `-R` создаёт `standby.signal` и настраивает `primary_conninfo` в postgresql.auto.conf
3. Запусти реплику, проверь подключение: `SELECT * FROM pg_stat_replication;` на мастере
4. Вставь данные на мастере — убедись что они появились на реплике (через psql на порту 5433)
5. Попробуй вставить данные на реплике — получишь ошибку `cannot execute INSERT in a read-only transaction`

### Задание 3. Мониторинг репликации
1. На мастере:
```sql
SELECT client_addr, state, sent_lsn, write_lsn, flush_lsn, replay_lsn,
  pg_wal_lsn_diff(sent_lsn, replay_lsn) AS lag_bytes
FROM pg_stat_replication;
```
2. На реплике:
```sql
SELECT pg_last_wal_receive_lsn(), pg_last_wal_replay_lsn(),
  pg_last_xact_replay_timestamp(),
  now() - pg_last_xact_replay_timestamp() AS replication_lag;
```
3. Создай нагрузку на мастер (1000 INSERT/сек) — наблюдай lag
4. Настрой synchronous_commit: `SET synchronous_commit = 'remote_apply';` — реплика подтверждает получение
5. Сравни производительность async vs sync репликации

### Задание 4. Failover
1. Остановь мастер: `docker stop pg-master`
2. На реплике выполни promote: `SELECT pg_promote();` или `pg_ctl promote`
3. Реплика становится мастером — проверь, что можно писать
4. Перенастрой приложение на новый мастер
5. Автоматический failover: настрой `pg_auto_failover` или `Patroni` (описание архитектуры и конфигурации)

### Задание 5. Logical Replication
1. На publisher:
```sql
CREATE PUBLICATION my_pub FOR TABLE users, orders;
```
2. На subscriber:
```sql
CREATE SUBSCRIPTION my_sub CONNECTION 'host=pg-master dbname=practice user=dev password=devpass' PUBLICATION my_pub;
```
3. Вставь данные в users на publisher — увидь их на subscriber
4. Отличие от streaming: logical реплицирует конкретные таблицы, можно фильтровать, разные версии PostgreSQL
5. Используй logical replication для миграции на новый сервер с нулевым downtime

### Задание 6. Read replicas в Go
1. Настрой pgxpool с разными DSN для read и write:
```go
writePool, _ := pgxpool.New(ctx, "postgres://...@master:5432/practice")
readPool, _ := pgxpool.New(ctx, "postgres://...@replica:5432/practice")
```
2. Реализуй middleware/helper: `SELECT` → readPool, `INSERT/UPDATE/DELETE` → writePool
3. Проблема: replication lag — данные записаны, но ещё не появились на реплике. Как решать:
   - Читать из мастера после записи (с таймаутом)
   - Sticky session: после write читать из мастера N секунд
4. Реализуй "read-your-writes" consistency в Go
5. Балансировка между несколькими репликами: round-robin в Go-коде

### Задание 7. WAL и Point-in-Time Recovery
1. Пойми WAL: `SELECT pg_current_wal_lsn();` — текущая позиция в WAL
2. Настрой WAL-архивирование: `archive_mode = on`, `archive_command = 'cp %p /archive/%f'`
3. Создай данные, запомни LSN, удали данные
4. Point-in-Time Recovery: восстанови БД к конкретному LSN:
```
recovery_target_lsn = '0/1234568'
recovery_target_action = 'promote'
```
5. Восстанови к конкретному времени: `recovery_target_time = '2024-06-15 14:30:00'`

### Задание 8. Backup и восстановление
1. Логический backup: `pg_dump -U dev -d practice -F custom -f backup.dump`
2. Восстановление: `pg_restore -U dev -d practice_restored backup.dump`
3. Только схема: `pg_dump --schema-only`; только данные: `pg_dump --data-only`
4. pg_basebackup для физического backup: `pg_basebackup -h localhost -U dev -D /backup -Ft -z`
5. Автоматизируй: напиши cron-скрипт для ежедневных backup + ротация (хранить 7 дней)

### Задание 9. Connection Pooling с PgBouncer
1. Запусти PgBouncer через Docker:
```yaml
pgbouncer:
  image: edoburu/pgbouncer
  environment:
    DATABASE_URL: postgres://dev:devpass@pg-master:5432/practice
    POOL_MODE: transaction
    MAX_CLIENT_CONN: 1000
    DEFAULT_POOL_SIZE: 20
  ports:
    - "6432:6432"
```
2. Подключись к PgBouncer: `psql -h localhost -p 6432 -U dev practice`
3. Режимы пулинга: `session` vs `transaction` vs `statement` — в чём разница?
4. Тест: без PgBouncer 100 горутин × pgxpool → сколько соединений к PostgreSQL? С PgBouncer — сколько?
5. Мониторинг: `SHOW POOLS;`, `SHOW STATS;`, `SHOW CLIENTS;`

### Задание 10. Архитектура для highload
Спроектируй и опиши архитектуру для системы с 100 000 RPS чтения и 10 000 RPS записи:
1. Сколько реплик нужно? Как распределить нагрузку?
2. PgBouncer: где размещать — перед мастером, перед репликами, на стороне приложения?
3. Failover: Patroni + etcd — опиши архитектуру
4. Backup: WAL-архивирование + pg_basebackup — опиши стратегию
5. Мониторинг: какие метрики отслеживать, пороги алертов
6. Масштабирование записи: когда одного мастера недостаточно → переход к шардированию (следующее упражнение)
7. Создай docker-compose для: master + 2 replicas + PgBouncer + мониторинг
8. Нагрузочное тестирование: pgbench для генерации нагрузки
9. Измерь пропускную способность на разных конфигурациях
10. Документируй архитектуру со схемой

---

## Чекпоинты готовности

- [ ] Умею настроить streaming replication master → replica
- [ ] Знаю как мониторить replication lag
- [ ] Умею выполнить ручной failover (promote replica)
- [ ] Понимаю разницу между physical и logical replication
- [ ] Умею разделить read/write нагрузку в Go-приложении
- [ ] Знаю как решать проблему replication lag при чтении
- [ ] Понимаю WAL и Point-in-Time Recovery
- [ ] Умею делать backup/restore (pg_dump, pg_basebackup)
- [ ] Знаю PgBouncer и его режимы пулинга
- [ ] Могу спроектировать архитектуру PostgreSQL для highload
