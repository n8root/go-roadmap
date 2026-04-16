# 10. Highload и Production

## Цель
Подготовить Kafka к production: мониторинг, масштабирование, security, операционные процедуры.

---

## Задания

### Задание 1. Мониторинг Kafka
1. JMX метрики: Kafka экспортирует через JMX. Используй `jmx-exporter` для Prometheus:
```yaml
kafka:
  environment:
    KAFKA_JMX_PORT: 9999
    KAFKA_JMX_HOSTNAME: kafka
```
2. Ключевые метрики broker:
   - `kafka.server:type=BrokerTopicMetrics,name=MessagesInPerSec` — входящие msg/sec
   - `kafka.server:type=BrokerTopicMetrics,name=BytesInPerSec` — входящие bytes/sec
   - `kafka.server:type=ReplicaManager,name=UnderReplicatedPartitions` — проблемы репликации (должно быть 0)
   - `kafka.controller:type=KafkaController,name=OfflinePartitionsCount` — оффлайн партиции (должно быть 0)
3. Consumer LAG: `kafka-consumer-groups --describe` или через JMX
4. Prometheus + Grafana: установи, настрой dashboard
5. Создай алерты: UnderReplicated > 0, OfflinePartitions > 0, consumer LAG > threshold

### Задание 2. Performance Tuning — Broker
1. OS tuning:
   - `vm.swappiness=1` — минимизировать swap
   - `vm.dirty_ratio=60`, `vm.dirty_background_ratio=5` — flush settings
   - `net.core.wmem_max=2097152`, `net.core.rmem_max=2097152` — socket buffers
2. Disk: SSD предпочтительно. Для HDD: отдельный диск для log.dirs и для OS
3. JVM: `-Xmx6g -Xms6g` — фиксированный heap. `-XX:+UseG1GC`
4. `num.io.threads=8`, `num.network.threads=3`, `num.replica.fetchers=4`
5. Benchmark: `kafka-producer-perf-test.sh` и `kafka-consumer-perf-test.sh`:
```bash
kafka-producer-perf-test --topic perf-test --num-records 1000000 --record-size 1024 --throughput -1 --producer-props bootstrap.servers=localhost:9092
```

### Задание 3. Performance Tuning — Producer
1. Batch size: увеличь `batch.size` (default 16KB → 64KB-256KB)
2. Linger: `linger.ms=5` (ждать 5ms для заполнения batch) — увеличивает latency, но throughput↑
3. Buffer memory: `buffer.memory=33554432` (32MB) — буфер для batch
4. Compression: `compression.type=lz4` — лучший баланс скорость/сжатие для high throughput
5. Benchmark: протестируй каждую настройку — замерь throughput и latency

### Задание 4. Performance Tuning — Consumer
1. `fetch.min.bytes=1024` — ждать минимум 1KB данных (снижает количество fetch)
2. `max.poll.records=500` — максимум записей за один poll
3. `fetch.max.wait.ms=500` — максимальное ожидание данных
4. Parallel processing: несколько горутин обрабатывают сообщения параллельно
5. Batch processing: обработка пачками (bulk insert в БД вместо одиночных)

### Задание 5. Масштабирование Kafka
1. Horizontal scaling: добавление новых брокеров
2. Запусти кластер из 3 брокеров: `docker compose --profile cluster up -d`
3. Partition reassignment: перераспределение партиций при добавлении нового брокера:
```bash
kafka-reassign-partitions --bootstrap-server localhost:9092 \
  --reassignment-json-file reassign.json --execute
```
4. Rack awareness: `broker.rack=rack1` — реплики на разных стойках
5. Capacity planning: 10TB данных, 100K msg/sec → сколько брокеров нужно?

### Задание 6. Security
1. Authentication: SASL/PLAIN, SASL/SCRAM, mTLS
2. Authorization: ACLs — кто может read/write какие топики
```bash
kafka-acls --add --allow-principal User:producer-user --operation Write --topic orders --bootstrap-server localhost:9092
kafka-acls --add --allow-principal User:consumer-user --operation Read --topic orders --group my-group --bootstrap-server localhost:9092
```
3. Encryption: SSL/TLS для шифрования данных в transit
4. Encryption at rest: OS-level encryption для kafka log dirs
5. Audit: логирование всех операций — кто что когда

### Задание 7. Multi-DC и Disaster Recovery
1. MirrorMaker 2: репликация топиков между кластерами (DC1 → DC2)
2. Active-Passive: primary DC для записи, secondary — hot standby
3. Active-Active: оба DC принимают записи. Проблема: конфликты, дубликаты
4. RPO/RTO: какое время простоя допустимо? Какая потеря данных?
5. DR drill: останови primary DC → переключись на secondary → проверь данные

### Задание 8. Operational Procedures
1. Rolling restart: перезагрузка брокеров по одному без потери доступности:
   - Проверь ISR для всех партиций
   - Останови один брокер
   - Дождись: все партиции ISR на оставшихся
   - Обнови, запусти, дождись ISR
   - Повтори для следующего
2. Topic migration: создай новый топик с правильной конфигурацией → MirrorMaker → switch consumers
3. Adding partitions: увеличение без потери данных (но key routing может измениться)
4. Decommission broker: `kafka-reassign-partitions` → перенести все партиции → удалить брокер
5. Log recovery: при corruption — `kafka-dump-log` для анализа, `--verify-index-only`

### Задание 9. Kafka Connect
1. Что такое: framework для streaming данных между Kafka и внешними системами
2. Source connector: PostgreSQL → Kafka (CDC через Debezium)
3. Sink connector: Kafka → Elasticsearch / S3 / PostgreSQL
4. Docker: `docker run confluentinc/cp-kafka-connect`
5. Создай pipeline: PostgreSQL → Kafka → Elasticsearch (full-text search)

### Задание 10. Production Checklist
Создай и пройди полный чеклист:
1. [ ] Cluster: min 3 brokers, rack-aware, replication factor >= 3
2. [ ] Topics: explicit creation (no auto-create), appropriate partitions, retention
3. [ ] Security: authentication, authorization, encryption
4. [ ] Monitoring: JMX → Prometheus → Grafana, LAG alerts
5. [ ] Producer: acks=all, idempotent, batch+compression, error handling
6. [ ] Consumer: manual commit, idempotent processing, DLQ, graceful shutdown
7. [ ] Performance: benchmarked, tuned (batch, compression, threads)
8. [ ] Operations: rolling restart procedure, backup/restore, DR plan
9. [ ] Testing: integration tests, chaos tests, load tests
10. [ ] Documentation: architecture diagram, runbook, configuration changelog

Для финального проекта:
- Реализуй систему из 5+ микросервисов, общающихся через Kafka
- 3 брокера с replication factor 3
- Мониторинг через Prometheus + Grafana
- Graceful shutdown, DLQ, retry для каждого consumer
- Нагрузочное тестирование: 10K msg/sec sustained
- Chaos test: убей broker → убедись что система продолжает работать
- Docker Compose для всей инфраструктуры
- Документация: архитектура, API events, runbook

---

## Чекпоинты готовности

- [ ] Умею мониторить Kafka: JMX, Prometheus, Grafana
- [ ] Знаю performance tuning: broker, producer, consumer
- [ ] Умею масштабировать Kafka: добавление брокеров, partition reassignment
- [ ] Знаю security: SASL, ACL, TLS
- [ ] Понимаю multi-DC и disaster recovery стратегии
- [ ] Знаю operational procedures: rolling restart, partition migration
- [ ] Имею представление о Kafka Connect
- [ ] Прошёл production checklist
- [ ] Реализовал multi-service систему с Kafka
- [ ] Готов проектировать и поддерживать Kafka в production highload-системах
