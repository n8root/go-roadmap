# 07. Конфигурация и Retention

## Цель
Освоить конфигурацию Kafka: retention, compaction, настройки broker/topic/producer/consumer.

---

## Задания

### Задание 1. Retention по времени
1. Default retention: `retention.ms=604800000` (7 дней)
2. Создай топик с коротким retention: `kafka-topics --create --topic short-lived --partitions 1 --config retention.ms=60000 --bootstrap-server localhost:9092`
3. Отправь 100 сообщений, подожди 2 минуты, прочитай `--from-beginning` — старые удалены
4. Изменение: `kafka-configs --alter --topic short-lived --add-config retention.ms=3600000 --bootstrap-server localhost:9092`
5. Для разных данных — разный retention: логи (1 день), события (7 дней), audit (365 дней)

### Задание 2. Retention по размеру
1. `retention.bytes=1073741824` — максимум 1GB на партицию
2. Создай топик: `--config retention.bytes=1048576` (1MB)
3. Заполни > 1MB → старые сегменты удалятся
4. `-1` = неограниченный размер (по умолчанию)
5. Комбинация: если задан и time, и bytes — что сработает первым, то и удалит

### Задание 3. Log Compaction
1. Создай compact-топик: `--config cleanup.policy=compact`
2. Отправь несколько значений с одним ключом:
```
user-1:v1
user-1:v2
user-1:v3
```
3. После compaction останется только `user-1:v3`
4. Tombstone: отправь `user-1:` (пустое значение) — ключ будет удалён
5. Настройки compaction: `min.cleanable.dirty.ratio`, `delete.retention.ms`, `segment.ms`

### Задание 4. Segments
1. Данные хранятся в segments (файлах): .log (данные), .index (offset → position), .timeindex (timestamp → offset)
2. `segment.ms=3600000` — новый сегмент каждый час
3. `segment.bytes=1073741824` — новый сегмент каждый 1GB
4. Посмотри файлы: `docker exec kafka ls /var/lib/kafka/data/test-events-0/`
5. Retention удаляет целые сегменты (не отдельные сообщения) — поэтому segment.ms влияет на гранулярность retention

### Задание 5. Broker Configuration
Основные настройки broker:
1. `num.partitions=3` — default количество партиций для auto-created topics
2. `default.replication.factor=1` — default replication
3. `auto.create.topics.enable=false` — отключи auto-создание (production best practice)
4. `message.max.bytes=1048576` — максимальный размер сообщения (1MB default)
5. `num.io.threads=8`, `num.network.threads=3` — I/O и network threads
6. `log.dirs=/var/lib/kafka/data` — директория данных
7. `min.insync.replicas=2` — минимум ISR для acks=all
8. `unclean.leader.election.enable=false` — не выбирать out-of-sync реплику лидером (data safety)
9. Примени каждую настройку, проверь эффект
10. Документируй: какие настройки критичны для data safety vs performance

### Задание 6. Topic-Level Configuration
1. `retention.ms`, `retention.bytes` — сколько хранить
2. `cleanup.policy` — `delete` (default), `compact`, `delete,compact`
3. `compression.type` — `producer` (use producer's), `gzip`, `snappy`, `lz4`, `zstd`
4. `max.message.bytes` — max размер сообщения для конкретного топика
5. `min.insync.replicas` — override broker setting
6. Просмотр: `kafka-configs --describe --topic my-topic --bootstrap-server localhost:9092`
7. Override per-topic: `kafka-configs --alter --topic my-topic --add-config compression.type=snappy --bootstrap-server localhost:9092`

### Задание 7. Producer Configuration
```go
w := &kafka.Writer{
    Addr:         kafka.TCP("localhost:9092"),
    Topic:        "test-events",
    Balancer:     &kafka.Hash{},
    BatchSize:    100,
    BatchBytes:   1048576,
    BatchTimeout: 10 * time.Millisecond,
    RequiredAcks: kafka.RequireAll,
    MaxAttempts:  10,
    ReadTimeout:  10 * time.Second,
    WriteTimeout: 10 * time.Second,
    Compression:  kafka.Snappy,
    Async:        false,
}
```
1. Для каждого параметра — объясни что делает и рекомендуемое значение
2. `Async: true` — WriteMessages возвращается немедленно, без ожидания ack. Быстро, но при ошибке сложнее обработать
3. Compression: `Snappy` (быстрый, умеренное сжатие) vs `Zstd` (лучшее сжатие, медленнее) vs `LZ4` (самый быстрый)
4. Benchmark: Snappy vs Zstd vs None — throughput, compression ratio, CPU
5. `MaxAttempts` vs `RequiredAcks` — как взаимодействуют?

### Задание 8. Consumer Configuration
```go
r := kafka.NewReader(kafka.ReaderConfig{
    Brokers:           []string{"localhost:9092"},
    GroupID:           "my-service",
    Topic:             "test-events",
    MinBytes:          1,
    MaxBytes:          10e6,
    MaxWait:           500 * time.Millisecond,
    CommitInterval:    0,
    StartOffset:       kafka.FirstOffset,
    SessionTimeout:    30 * time.Second,
    RebalanceTimeout:  60 * time.Second,
    HeartbeatInterval: 3 * time.Second,
    RetentionTime:     24 * time.Hour,
    ReadBackoffMin:    100 * time.Millisecond,
    ReadBackoffMax:    1 * time.Second,
})
```
1. `SessionTimeout` vs `HeartbeatInterval`: heartbeat = 1/3 session timeout
2. `CommitInterval`: 0 = manual, >0 = auto commit каждые N ms
3. `MinBytes`/`MaxBytes`: trade-off latency vs throughput
4. `MaxWait`: сколько ждать данных если MinBytes не набрано
5. Для каждого параметра — протестируй влияние на latency и throughput

### Задание 9. Мониторинг конфигурации
1. Broker config: `kafka-configs --describe --entity-type brokers --entity-name 1 --bootstrap-server localhost:9092`
2. Topic config: `kafka-configs --describe --entity-type topics --entity-name my-topic --bootstrap-server localhost:9092`
3. Dynamic config vs static config: что можно менять без перезагрузки?
4. Config validation: `kafka-configs --alter --add-config invalid.param=1` → error
5. kafka-ui: просмотр и редактирование конфигурации через GUI

### Задание 10. Production Configuration Template
Создай шаблон конфигурации для production:
1. Broker: безопасные defaults (auto.create=false, unclean.leader=false, min.isr=2)
2. Разные топики:
   - Orders: retention=30d, replication=3, min.isr=2, cleanup=delete
   - User profiles: cleanup=compact, replication=3
   - Metrics: retention=7d, compression=zstd, replication=2
   - Logs: retention=1d, compression=snappy, replication=1
3. Producer: acks=all для orders, acks=1 для logs
4. Consumer: manual commit для orders, auto commit для logs
5. Документируй каждую настройку с обоснованием
6. Makefile для создания всех топиков с правильной конфигурацией
7. CI проверка: скрипт, валидирующий конфигурацию топиков
8. Changelog: документируй все изменения конфигурации

---

## Чекпоинты готовности

- [ ] Знаю retention по времени и размеру
- [ ] Понимаю log compaction и tombstones
- [ ] Знаю структуру segments: .log, .index, .timeindex
- [ ] Освоил основные настройки broker
- [ ] Умею настраивать topic-level конфигурацию
- [ ] Знаю все параметры producer и их влияние
- [ ] Знаю все параметры consumer и их влияние
- [ ] Умею мониторить конфигурацию через CLI и kafka-ui
- [ ] Создал production configuration template
- [ ] Могу обосновать выбор каждой настройки
