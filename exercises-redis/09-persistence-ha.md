# 09. Persistence, Sentinel, Cluster

## Цель
Настроить Redis для production: персистентность, высокая доступность (Sentinel), горизонтальное масштабирование (Cluster).

---

## Задания

### Задание 1. RDB Snapshots
1. Проверь текущие настройки: `CONFIG GET save` → "900 1 300 10 60 10000"
2. Вставь 100 ключей, найди файл dump.rdb: `docker exec redis-practice ls -la /data/`
3. Ручной snapshot: `BGSAVE` → проверь `LASTSAVE`
4. Перезапусти Redis: `docker restart redis-practice` → проверь что данные на месте
5. Настрой агрессивный save: `CONFIG SET save "10 1"` (каждые 10 сек при 1 изменении)
6. Отключи RDB: `CONFIG SET save ""` → убедись что dump.rdb не обновляется
7. `BGSAVE` использует fork() — child process пишет snapshot, parent продолжает обслуживать. Проверь: `INFO persistence` — rdb_last_bgsave_status, rdb_changes_since_last_save

### Задание 2. AOF (Append Only File)
1. Включи: `CONFIG SET appendonly yes`
2. Вставь данные, найди файл appendonly.aof
3. Режимы fsync:
   - `appendfsync always` — каждая операция (надёжно, медленно)
   - `appendfsync everysec` — каждую секунду (компромисс, рекомендуется)
   - `appendfsync no` — решает ОС
4. `BGREWRITEAOF` — сжатие AOF (удаляет промежуточные команды)
5. Сравни размер AOF и RDB для одних и тех же данных: `ls -la /data/`

### Задание 3. RDB + AOF
1. Включи оба: RDB для быстрого восстановления + AOF для минимальной потери
2. При восстановлении Redis использует AOF (он полнее). Проверь: удали dump.rdb, перезапусти — данные из AOF
3. `INFO persistence` — изучи все поля: aof_enabled, aof_rewrite_in_progress, rdb_last_bgsave_time
4. Backup стратегия: BGSAVE → копировать dump.rdb на внешний storage
5. Для кэша (volatile данные): можно отключить персистентность совсем — быстрее, но данные теряются при рестарте

### Задание 4. Репликация Master-Replica
Используй docker-compose profile sentinel:
1. Запусти: `docker compose --profile sentinel up -d redis-master redis-replica-1 redis-replica-2`
2. На мастере: `INFO replication` → role:master, connected_slaves:2
3. На реплике: `redis-cli -p 6381 INFO replication` → role:slave, master_host
4. Вставь данные на мастере → проверь на реплике: `redis-cli -p 6381 GET key`
5. Попробуй записать на реплику: `redis-cli -p 6381 SET key val` → `READONLY` error

### Задание 5. Redis Sentinel
1. Запусти полный стек: `docker compose --profile sentinel up -d`
2. Проверь Sentinel: `redis-cli -p 26379 SENTINEL master mymaster` — информация о мастере
3. `SENTINEL replicas mymaster` — список реплик
4. Failover: останови мастер `docker stop redis-master`
5. Наблюдай failover: `redis-cli -p 26379 SENTINEL get-master-addr-by-name mymaster` — адрес изменился
6. Одна из реплик стала мастером — проверь запись в неё
7. Восстанови старый мастер: `docker start redis-master` — он станет репликой нового мастера

### Задание 6. Sentinel из Go
1. Подключение через Sentinel:
```go
client := redis.NewFailoverClient(&redis.FailoverOptions{
    MasterName:    "mymaster",
    SentinelAddrs: []string{":26379", ":26380", ":26381"},
    Password:      "masterpass",
})
```
2. Выполни операции — данные идут на текущий мастер
3. Останови мастер → подожди failover → повтори операции — работает с новым мастером
4. Sentinel для read replicas:
```go
client := redis.NewFailoverClient(&redis.FailoverOptions{
    MasterName:    "mymaster",
    SentinelAddrs: []string{":26379"},
    SlaveOnly:     true,
})
```
5. Обработка ошибок при failover: retry с backoff

### Задание 7. Redis Cluster — теория и setup
Создай Cluster через docker-compose (6 узлов: 3 master + 3 replica):
1. Запусти 6 инстансов Redis с `--cluster-enabled yes`:
```bash
for port in 7001 7002 7003 7004 7005 7006; do
  docker run -d --name redis-$port --net redis-cluster \
    redis:7-alpine redis-server --port $port --cluster-enabled yes --cluster-config-file nodes.conf
done
```
2. Создай кластер:
```bash
redis-cli --cluster create host:7001 host:7002 host:7003 host:7004 host:7005 host:7006 --cluster-replicas 1
```
3. `CLUSTER INFO` — информация о кластере
4. `CLUSTER NODES` — все узлы и их слоты
5. 16384 hash slots распределены между 3 мастерами. Ключ → CRC16(key) % 16384 → слот → нода

### Задание 8. Redis Cluster — использование
1. Запись: `SET user:1 data` → Redis вычисляет слот → перенаправляет на нужный мастер
2. `MOVED` redirect: если попал не на ту ноду → клиент перенаправляется
3. Hash tags: `{user:1}:profile` и `{user:1}:orders` попадают на один слот (по содержимому в `{}`)
4. Multi-key операции: `MGET key1 key2` — работает только если оба ключа на одном слоте
5. Проверь: `CLUSTER KEYSLOT key` — в какой слот попадает ключ

### Задание 9. Redis Cluster из Go
1. Подключение:
```go
client := redis.NewClusterClient(&redis.ClusterOptions{
    Addrs: []string{":7001", ":7002", ":7003"},
})
```
2. Обычные операции работают прозрачно: `client.Set(ctx, "key", "val", 0)`
3. Pipeline в Cluster: go-redis автоматически группирует команды по слотам
4. Hash tags: используй `{user:42}:profile`, `{user:42}:orders` для colocated данных
5. Тест: вставь 10 000 ключей → проверь распределение через `CLUSTER KEYSLOT`

### Задание 10. Архитектура для production
Спроектируй Redis-инфраструктуру для highload:
1. Выбор: Standalone + Sentinel vs Cluster
   - Sentinel: данные помещаются на одну ноду, нужен failover
   - Cluster: данные не помещаются на одну ноду, нужно шардирование
2. Sizing: сколько памяти нужно? Формула: data_size × 2 (overhead) × replication_factor
3. Мониторинг: какие метрики отслеживать для каждого компонента
4. Backup: RDB snapshot каждый час + AOF → S3
5. Security: requirepass, ACL, TLS, network isolation
6. Создай полную конфигурацию: docker-compose + redis.conf + sentinel.conf + мониторинг
7. Нагрузочный тест: redis-benchmark с разными размерами данных и количеством клиентов
8. Failover drill: останови мастер, замерь время восстановления, проверь потерю данных
9. Upgrade strategy: rolling upgrade без downtime
10. Документируй архитектуру: схема, настройки, runbook для инцидентов

---

## Чекпоинты готовности

- [ ] Понимаю RDB и AOF: механизм, настройка, trade-offs
- [ ] Умею настроить Master-Replica репликацию
- [ ] Умею настроить Sentinel для automatic failover
- [ ] Могу подключиться через Sentinel из Go (NewFailoverClient)
- [ ] Понимаю Redis Cluster: hash slots, MOVED redirect
- [ ] Знаю hash tags для colocated данных в Cluster
- [ ] Умею работать с Cluster из Go (NewClusterClient)
- [ ] Могу выбрать: Sentinel vs Cluster для конкретного сценария
- [ ] Знаю security best practices: auth, ACL, TLS
- [ ] Могу спроектировать production Redis-инфраструктуру
