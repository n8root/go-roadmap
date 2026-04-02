# Пет-проект 5: Сервис мониторинга доступности (Uptime Monitor)

## Описание проекта

Сервис для мониторинга доступности веб-сервисов, API и инфраструктуры. Периодически проверяет заданные URL/endpoints, отслеживает время ответа, фиксирует даунтаймы, отправляет алерты при сбоях. Предоставляет веб-дашборд со статусами и публичную страницу статуса для клиентов.

Бизнес-ценность:

- Мониторинг всех внутренних и внешних сервисов компании из единой точки
- Мгновенные алерты при падении сервиса (Telegram, email, webhook)
- История инцидентов и аптайма — прозрачность для команды и руководства
- SLA-отчёты для клиентов (99.9% uptime) — доказательная база
- Замена платных решений (UptimeRobot, Pingdom, Better Uptime) собственным инструментом
- Status page для клиентов — публичная страница с текущим состоянием сервисов

## Технологический стек

- Go 1.22+
- chi — HTTP-роутер (REST API)
- pgx — драйвер PostgreSQL
- goose — миграции базы данных
- go-redis — клиент Redis
- kafka-go (segmentio) — клиент Apache Kafka
- slog — структурированное логирование
- net/http — HTTP-клиент для проверок доступности
- crypto/tls — проверка TLS-сертификатов
- Docker и Docker Compose — контейнеризация
- testcontainers-go — интеграционные тесты
- golangci-lint — линтер
- Makefile — автоматизация команд
- Prometheus client_golang — экспорт собственных метрик

## Функциональные требования

### Управление мониторами (REST API)

- POST /api/v1/monitors — создание монитора
  - Принимает JSON с полями: name (обязательно), url (обязательно), method (GET/POST/HEAD, по умолчанию GET), expected_status (по умолчанию 200), timeout_ms (по умолчанию 30000), interval_seconds (по умолчанию 60, минимум 10), headers (опционально, объект), body (опционально, строка), body_contains (опционально, строка для проверки в ответе), alert_channel_ids (опционально, список UUID)
  - Валидация URL: формат, разрешимость DNS, поддержка http/https
  - Валидация interval_seconds: минимум 10, максимум 3600
  - Валидация timeout_ms: минимум 1000, максимум 60000
  - Ответ: id (uuid), name, url, method, status ("unknown"), created_at
  - Статус 201 Created

- GET /api/v1/monitors — список мониторов
  - Параметры запроса: status (up/down/paused/unknown), is_active (true/false), page (по умолчанию 1), per_page (по умолчанию 20, максимум 100)
  - Ответ: items (список мониторов с текущим статусом и uptime за 24h), total, page, per_page

- GET /api/v1/monitors/:id — детали монитора
  - Ответ: полная информация о мониторе + последние 100 проверок + текущий статус + uptime за 24h/7d/30d
  - Если монитор не найден — 404 Not Found

- PUT /api/v1/monitors/:id — обновление настроек монитора
  - Принимает те же поля, что и POST (все опциональные)
  - Нельзя обновить монитор в момент проверки (оптимистичная блокировка через updated_at)
  - Ответ: обновлённый монитор
  - Если монитор не найден — 404 Not Found

- DELETE /api/v1/monitors/:id — удаление монитора
  - Каскадное удаление: checks, incidents, связи с alert_channels
  - Ответ: 204 No Content
  - Если монитор не найден — 404 Not Found

- POST /api/v1/monitors/:id/pause — приостановка мониторинга
  - Устанавливает is_active = false
  - Checker прекращает проверки для этого монитора
  - Ответ: обновлённый монитор со статусом "paused"

- POST /api/v1/monitors/:id/resume — возобновление мониторинга
  - Устанавливает is_active = true
  - Статус сбрасывается на "unknown" до первой успешной проверки
  - Ответ: обновлённый монитор

### Статус и история

- GET /api/v1/monitors/:id/checks — история проверок
  - Параметры запроса: from (ISO 8601), to (ISO 8601), is_up (true/false), page, per_page
  - Ответ: items (список объектов: id, checked_at, status_code, response_time_ms, is_up, error, tls_expires_at), total, page, per_page
  - Сортировка: по checked_at DESC

- GET /api/v1/monitors/:id/uptime — аптайм за период
  - Параметры запроса: period (24h, 7d, 30d, 90d — по умолчанию 24h)
  - Ответ: uptime_percentage (число с 4 знаками после запятой), total_checks, successful_checks, failed_checks, avg_response_time_ms, min_response_time_ms, max_response_time_ms, downtime_minutes, period

- GET /api/v1/monitors/:id/incidents — список инцидентов
  - Параметры запроса: page, per_page, status (ongoing/resolved)
  - Ответ: items (список объектов: id, started_at, resolved_at, duration_seconds, cause, checks_failed), total, page, per_page
  - Ongoing-инцидент: resolved_at == null

### Дашборд

- GET /api/v1/dashboard — общая сводка
  - Ответ: total_monitors, up_count, down_count, paused_count, unknown_count
  - monitors — список всех мониторов с полями: id, name, url, current_status (up/down/paused/unknown), last_check_at, response_time_ms, uptime_24h
  - Данные берутся из Redis-кэша (обновляется при каждой проверке)

- GET /api/v1/status — публичная страница статуса
  - Ответ: monitors (только мониторы с is_public = true) с полями: name, current_status, uptime_7d, uptime_30d
  - incidents — инциденты за последние 7 дней: monitor_name, started_at, resolved_at, duration_seconds, cause
  - overall_status — "operational" (все up), "degraded" (хотя бы один down), "major_outage" (> 50% down)
  - Не требует аутентификации

### Алертинг

- POST /api/v1/alert-channels — создание канала алерта
  - Типы каналов:
    - telegram — config: chat_id (строка), bot_token (строка)
    - email — config: address (строка, валидный email)
    - webhook — config: url (строка, валидный URL), method (POST/PUT, по умолчанию POST), headers (объект, опционально), secret (строка, опционально — для HMAC-подписи)
  - Принимает JSON: name (обязательно), type (обязательно), config (обязательно, объект)
  - Валидация config в зависимости от type
  - Ответ: id, name, type, is_active, created_at
  - Статус 201 Created

- GET /api/v1/alert-channels — список каналов
  - Ответ: items (id, name, type, is_active, created_at)

- PUT /api/v1/alert-channels/:id — обновление канала
  - Принимает: name, config, is_active
  - Если канал не найден — 404 Not Found

- DELETE /api/v1/alert-channels/:id — удаление канала
  - Каскадное удаление связей с мониторами
  - Ответ: 204 No Content

- POST /api/v1/alert-channels/:id/test — тестовый алерт
  - Отправляет тестовое сообщение в канал
  - Ответ: success (boolean), error (строка, если не удалось)

### Логика алертов

- Алерт при N последовательных неудачных проверках (настраиваемо на уровне монитора, по умолчанию 3)
- Алерт при восстановлении (recovery) — когда монитор переходит из down в up
- Cooldown между алертами: не чаще 1 раза в 5 минут на один монитор (настраивается)
- Cooldown реализован через Redis с ключом alert:cooldown:{monitor_id}
- Содержимое алерта (down): имя монитора, URL, HTTP-код ответа (если был), ошибка, количество неудачных проверок подряд
- Содержимое алерта (recovery): имя монитора, URL, длительность простоя, количество пропущенных проверок
- Содержимое алерта (SSL): имя монитора, URL, дата истечения сертификата, дней до истечения
- Все алерты логируются в таблицу alert_log

### Checker (планировщик и воркеры)

- Scheduler: горутина с тикером (1 секунда), на каждом тике проверяет, какие мониторы пора проверить
  - Критерий: now() - last_checked_at >= interval_seconds
  - last_checked_at хранится в Redis для скорости
  - Только активные мониторы (is_active = true)
- Для каждого монитора создаётся задача, отправляемая в worker pool
- Worker pool: ограниченное количество concurrent HTTP-проверок через семафор (buffered channel)
  - Размер пула настраивается (по умолчанию 50)
- Каждая проверка выполняет:
  - HTTP-запрос с указанным методом (GET/POST/HEAD)
  - Установка custom headers
  - Установка body (для POST)
  - Context с timeout
  - Измерение response_time (от отправки запроса до получения первого байта ответа)
  - Проверка status_code == expected_status
  - Проверка body_contains (если указано): поиск подстроки в теле ответа
  - Для HTTPS: извлечение срока действия TLS-сертификата
- Результат записывается в PostgreSQL (таблица checks) и Redis (latest status)
- При смене статуса (up -> down или down -> up):
  - Публикация события в Kafka (топик: monitor-events)
  - Типы событий: monitor.down, monitor.up, monitor.ssl_expiring
  - Формат: JSON с полями event_type, monitor_id, monitor_name, url, timestamp, payload (детали)

### SSL-мониторинг

- При каждой HTTPS-проверке извлекается срок действия TLS-сертификата
- Сертификат записывается в поле tls_expires_at таблицы checks
- Проверка порогов: если до истечения сертификата осталось менее N дней — событие monitor.ssl_expiring
- Пороги (дней до истечения): 30, 14, 7, 3, 1
- Алерт отправляется не чаще 1 раза в день на один монитор для одного порога
- Дедупликация SSL-алертов через Redis с ключом alert:ssl:{monitor_id}:{threshold_days} и TTL 24 часа

### Health check

- GET /api/v1/health — проверка здоровья сервиса
  - Проверяет: PostgreSQL (ping), Redis (ping), Kafka (metadata request)
  - Ответ: status ("ok", "degraded", "down"), checks (список: name, status, response_time_ms)
  - "degraded" — хотя бы одна проверка failed, "down" — PostgreSQL недоступен

## Нефункциональные требования (метрики)

- Check execution overhead: < 100 мс (без учёта response time целевого сервиса)
- Поддержка 1000 мониторов с интервалом 60 секунд = ~17 проверок/сек
- Поддержка 100 мониторов с интервалом 10 секунд = ~10 проверок/сек
- Alert delivery: < 10 секунд от обнаружения проблемы до отправки уведомления
- Uptime calculation accuracy: 99.99% (погрешность не более 0.01%)
- History retention: 90 дней (автоматическая очистка через партиционирование)
- API response time: < 50 мс (p95) для CRUD-операций
- Dashboard response time: < 100 мс (p95) благодаря Redis-кэшу
- Потребление памяти в idle: < 100 МБ (API Server + Checker вместе)
- Время старта сервиса: < 5 секунд

## Архитектура

### Компоненты системы

- API Server (cmd/api-server/)
  - chi HTTP-роутер для REST API
  - CRUD мониторов, каналов алертов
  - Дашборд и статус-эндпоинты
  - Health check
  - Prometheus /metrics эндпоинт
  - Порт: 8080

- Checker Service (cmd/checker/)
  - Scheduler — горутина с тикером, определяет какие мониторы пора проверить
  - Worker pool — пул горутин для выполнения HTTP-проверок
  - Сохраняет результаты в PostgreSQL и Redis
  - Публикует события смены статуса в Kafka
  - Health check на отдельном порту (8081)

- Alert Worker (cmd/alert-worker/)
  - Kafka consumer (consumer group: alert-workers)
  - Читает события monitor.down, monitor.up, monitor.ssl_expiring
  - Проверяет cooldown через Redis
  - Отправляет уведомления через соответствующий канал (Telegram API, SMTP, HTTP webhook)
  - Логирует результат отправки в alert_log

### Взаимодействие компонентов

- API Server получает запросы от пользователя, записывает/читает данные из PostgreSQL, читает кэш из Redis
- Checker Service работает автономно: читает список активных мониторов из PostgreSQL, выполняет проверки, записывает результаты в PostgreSQL, обновляет latest status в Redis, публикует события в Kafka при смене статуса
- Alert Worker потребляет события из Kafka, определяет каналы оповещения для монитора (читает из PostgreSQL/Redis), проверяет cooldown в Redis, отправляет уведомления, пишет лог в PostgreSQL
- Redis используется как общее хранилище для: latest status каждого монитора (ключ monitor:status:{id}), cooldown алертов (ключ alert:cooldown:{monitor_id}), дедупликации SSL-алертов, кэша дашборда

### Clean Architecture (для каждого компонента)

- transport — HTTP-хендлеры (chi), middleware
- service — бизнес-логика: управление мониторами, расчёт uptime, детекция инцидентов
- repository — доступ к данным: PostgreSQL (pgx), Redis (go-redis)
- domain — структуры данных: Monitor, Check, Incident, AlertChannel, доменные ошибки
- checker — планировщик, worker pool, HTTP-клиент для проверок
- alerting — отправка уведомлений (Telegram, email, webhook), форматирование сообщений

### PostgreSQL

- Таблицы: monitors, checks, incidents, alert_channels, monitor_alert_channels, alert_log
- Партиционирование таблицы checks по месяцам (checked_at) для эффективной очистки
- Миграции через goose

### Redis

- monitor:status:{id} — хэш с полями: status, last_check_at, response_time_ms, status_code
- monitor:last_check:{id} — timestamp последней проверки (для scheduler)
- alert:cooldown:{monitor_id} — флаг с TTL (cooldown между алертами)
- alert:ssl:{monitor_id}:{threshold} — дедупликация SSL-алертов с TTL 24 часа
- dashboard:summary — кэш сводки дашборда с TTL 10 секунд

### Kafka

- Топик monitor-events: 3 партиции, replication factor 1 (для разработки)
- Ключ партиционирования: monitor_id (события одного монитора попадают в одну партицию для сохранения порядка)
- Consumer group: alert-workers

### Graceful shutdown

- Перехват сигналов SIGINT и SIGTERM
- API Server: http.Server.Shutdown — завершение текущих HTTP-запросов
- Checker: ожидание завершения текущих проверок (WaitGroup), остановка scheduler
- Alert Worker: закрытие Kafka consumer, ожидание завершения текущих отправок
- Закрытие соединений с PostgreSQL, Redis, Kafka
- Таймаут на graceful shutdown: 15 секунд

### Конфигурация

- Через переменные окружения
- Структура: server (port, read_timeout, write_timeout), database (dsn, max_conns, min_conns), redis (addr, password, db), kafka (brokers, topic), checker (worker_pool_size, default_timeout_ms, default_interval_seconds), alerting (cooldown_seconds, consecutive_failures)

## Схема базы данных

### Таблица monitors

- id — UUID PRIMARY KEY DEFAULT gen_random_uuid()
- name — VARCHAR(255) NOT NULL
- url — TEXT NOT NULL
- method — VARCHAR(10) NOT NULL DEFAULT 'GET' CHECK (method IN ('GET', 'POST', 'HEAD'))
- expected_status — INTEGER NOT NULL DEFAULT 200
- timeout_ms — INTEGER NOT NULL DEFAULT 30000
- interval_seconds — INTEGER NOT NULL DEFAULT 60 CHECK (interval_seconds >= 10)
- headers — JSONB NOT NULL DEFAULT '{}'
- body — TEXT
- body_contains — VARCHAR(1000)
- is_active — BOOLEAN NOT NULL DEFAULT true
- is_public — BOOLEAN NOT NULL DEFAULT false
- consecutive_failures_threshold — INTEGER NOT NULL DEFAULT 3
- created_at — TIMESTAMPTZ NOT NULL DEFAULT now()
- updated_at — TIMESTAMPTZ NOT NULL DEFAULT now()

Индексы:

- monitors_is_active_idx — индекс по is_active WHERE is_active = true (для scheduler)
- monitors_is_public_idx — индекс по is_public WHERE is_public = true (для status page)

### Таблица checks (партиционированная)

- id — BIGSERIAL
- monitor_id — UUID NOT NULL REFERENCES monitors(id) ON DELETE CASCADE
- status_code — INTEGER
- response_time_ms — INTEGER
- is_up — BOOLEAN NOT NULL
- error — TEXT
- tls_expires_at — TIMESTAMPTZ
- checked_at — TIMESTAMPTZ NOT NULL DEFAULT now()

Партиционирование:

- PARTITION BY RANGE (checked_at)
- Создание партиций помесячно: checks_2024_01, checks_2024_02, ...
- Автоматическое создание партиций на 3 месяца вперёд через миграцию
- Удаление партиций старше 90 дней через cron-задачу или фоновую горутину

Индексы (на каждой партиции):

- checks_monitor_id_checked_at_idx — составной индекс по (monitor_id, checked_at DESC)
- checks_checked_at_idx — индекс по checked_at (для очистки)
- checks_monitor_id_is_up_idx — составной индекс по (monitor_id, is_up) WHERE is_up = false (для детекции инцидентов)

### Таблица incidents

- id — BIGSERIAL PRIMARY KEY
- monitor_id — UUID NOT NULL REFERENCES monitors(id) ON DELETE CASCADE
- started_at — TIMESTAMPTZ NOT NULL
- resolved_at — TIMESTAMPTZ
- cause — TEXT NOT NULL
- checks_failed — INTEGER NOT NULL DEFAULT 0

Индексы:

- incidents_monitor_id_started_at_idx — составной индекс по (monitor_id, started_at DESC)
- incidents_resolved_at_idx — индекс по resolved_at WHERE resolved_at IS NULL (для текущих инцидентов)

### Таблица alert_channels

- id — UUID PRIMARY KEY DEFAULT gen_random_uuid()
- name — VARCHAR(255) NOT NULL
- type — VARCHAR(20) NOT NULL CHECK (type IN ('telegram', 'email', 'webhook'))
- config — JSONB NOT NULL
- is_active — BOOLEAN NOT NULL DEFAULT true
- created_at — TIMESTAMPTZ NOT NULL DEFAULT now()

### Таблица monitor_alert_channels

- monitor_id — UUID NOT NULL REFERENCES monitors(id) ON DELETE CASCADE
- alert_channel_id — UUID NOT NULL REFERENCES alert_channels(id) ON DELETE CASCADE
- PRIMARY KEY (monitor_id, alert_channel_id)

### Таблица alert_log

- id — BIGSERIAL PRIMARY KEY
- monitor_id — UUID NOT NULL REFERENCES monitors(id) ON DELETE CASCADE
- channel_id — UUID NOT NULL REFERENCES alert_channels(id) ON DELETE CASCADE
- alert_type — VARCHAR(20) NOT NULL CHECK (alert_type IN ('down', 'up', 'ssl'))
- message — TEXT NOT NULL
- sent_at — TIMESTAMPTZ NOT NULL DEFAULT now()
- success — BOOLEAN NOT NULL

Индексы:

- alert_log_monitor_id_sent_at_idx — составной индекс по (monitor_id, sent_at DESC)

## API спецификация

### POST /api/v1/monitors

Тело запроса (JSON):

- name — строка, обязательное, 1-255 символов
- url — строка, обязательное, валидный HTTP/HTTPS URL
- method — строка, опциональное ("GET", "POST", "HEAD"), по умолчанию "GET"
- expected_status — число, опциональное, по умолчанию 200
- timeout_ms — число, опциональное, 1000-60000, по умолчанию 30000
- interval_seconds — число, опциональное, 10-3600, по умолчанию 60
- headers — объект, опциональное, ключ-значение
- body — строка, опциональное (для POST-запросов)
- body_contains — строка, опциональное, подстрока для проверки в теле ответа
- is_public — boolean, опциональное, по умолчанию false
- alert_channel_ids — список UUID, опциональное

Тело ответа (JSON), статус 201 Created:

- id — строка UUID
- name, url, method, expected_status, timeout_ms, interval_seconds, headers, body, body_contains, is_active (true), is_public, current_status ("unknown"), alert_channel_ids, created_at, updated_at

Ошибки:

- 400 Bad Request — невалидные данные (невалидный URL, interval < 10, timeout < 1000)
- 404 Not Found — указанный alert_channel_id не найден

### GET /api/v1/monitors

Тело ответа (JSON), статус 200 OK:

- items — список мониторов (id, name, url, method, is_active, current_status, last_check_at, response_time_ms, uptime_24h)
- total, page, per_page

Параметры: status (up/down/paused/unknown), is_active, page, per_page (макс. 100).

### GET /api/v1/monitors/:id

Тело ответа (JSON), статус 200 OK:

- Полный объект монитора (все поля из POST-ответа)
- uptime — объект: uptime_24h, uptime_7d, uptime_30d (проценты)
- avg_response_time_ms — число (за 24h)
- last_checks — список последних 100 проверок (checked_at, status_code, response_time_ms, is_up, error)

### PUT /api/v1/monitors/:id

Тело запроса: те же поля, что POST, все опциональные. Ответ: обновлённый монитор. Ошибки: 400, 404.

### DELETE /api/v1/monitors/:id

Ответ: 204 No Content. Ошибки: 404.

### POST /api/v1/monitors/:id/pause и /resume

- pause: ответ — монитор с is_active=false, current_status="paused". Ошибки: 404, 409 (уже приостановлен)
- resume: ответ — монитор с is_active=true, current_status="unknown". Ошибки: 404, 409 (уже активен)

### GET /api/v1/monitors/:id/checks

Параметры: from, to (ISO 8601), is_up (boolean), page, per_page (макс. 100).

Ответ: items (id, checked_at, status_code, response_time_ms, is_up, error, tls_expires_at), total, page, per_page.

### GET /api/v1/monitors/:id/uptime

Параметр: period (24h, 7d, 30d, 90d).

Ответ: uptime_percentage, total_checks, successful_checks, failed_checks, avg_response_time_ms, min_response_time_ms, max_response_time_ms, downtime_minutes, period.

### GET /api/v1/monitors/:id/incidents

Параметры: status (ongoing/resolved), page, per_page.

Ответ: items (id, started_at, resolved_at, duration_seconds, cause, checks_failed), total, page, per_page.

### GET /api/v1/dashboard

Ответ: total_monitors, up_count, down_count, paused_count, unknown_count, monitors (id, name, url, current_status, last_check_at, response_time_ms, uptime_24h).

### GET /api/v1/status

Ответ: overall_status ("operational"/"degraded"/"major_outage"), monitors (name, current_status, uptime_7d, uptime_30d), recent_incidents за 7 дней (monitor_name, started_at, resolved_at, duration_seconds, cause).

### POST /api/v1/alert-channels

Тело запроса: name (обязательное), type ("telegram"/"email"/"webhook", обязательное), config (объект, обязательное — содержимое зависит от type).

Ответ (201 Created): id, name, type, is_active, created_at. Ошибки: 400 (невалидный type или config).

### POST /api/v1/alert-channels/:id/test

Ответ: success (boolean), error (строка или null).

### Формат ошибок (единый для всех эндпоинтов)

Тело ответа (JSON):

- error — строка, код ошибки (например "monitor_not_found", "invalid_url", "channel_not_found", "already_paused")
- message — строка, человекочитаемое описание ошибки

## Конкурентные паттерны

### Scheduler (fan-out)

- Одна горутина с time.Ticker (1 секунда)
- На каждом тике: получение списка мониторов, у которых наступило время проверки
- Для каждого монитора: отправка задачи в канал задач (chan CheckTask)
- Если канал полон (worker pool перегружен) — логирование предупреждения, пропуск до следующего тика
- Обновление last_check_at в Redis сразу при отправке задачи (предотвращение дублирования)

### Worker pool (семафор)

- Фиксированное количество горутин-воркеров (по умолчанию 50)
- Каждый воркер читает из канала задач, выполняет HTTP-проверку, записывает результат
- Семафор через buffered channel: sem := make(chan struct{}, poolSize)
- Каждый воркер перед началом проверки: sem <- struct{}{}, после завершения: <-sem
- Альтернативная реализация: N горутин слушают один канал задач (fan-out pattern)

### Context timeout

- Для каждого HTTP-запроса создаётся context с timeout = monitor.timeout_ms
- При превышении timeout: запрос отменяется, результат = is_up: false, error: "timeout exceeded"
- Родительский context от checker service (для graceful shutdown)

### Graceful shutdown

- sync.WaitGroup для отслеживания активных проверок
- При получении сигнала: scheduler останавливается, новые задачи не создаются
- WaitGroup.Wait() — ожидание завершения текущих проверок
- Таймаут 15 секунд — если проверки не завершились, принудительное завершение через context.Cancel

### Rate limiting алертов

- Per-monitor cooldown через Redis: SET alert:cooldown:{monitor_id} 1 EX {cooldown_seconds} NX
- Если SET NX вернул false — cooldown активен, алерт не отправляется
- Cooldown применяется только к down-алертам, recovery-алерт отправляется всегда
- SSL-алерты: дедупликация через отдельный ключ с TTL 24 часа

### Incident detection

- После каждой проверки: подсчёт последовательных неудачных проверок
- Хранение consecutive_failures в Redis: INCR при fail, DELETE при success
- Если consecutive_failures == threshold: создание инцидента в PostgreSQL + событие monitor.down
- Если was_down && is_up: закрытие инцидента (resolved_at = now()) + событие monitor.up
- Атомарная проверка через Redis WATCH/MULTI или Lua-скрипт для предотвращения race conditions

## Требования к тестам

### Unit-тесты

- Monitor validation
  - Валидный HTTP URL проходит проверку
  - Валидный HTTPS URL проходит проверку
  - URL без схемы отклоняется
  - URL с невалидным хостом отклоняется
  - Пустой URL отклоняется
  - interval_seconds < 10 отклоняется
  - interval_seconds > 3600 отклоняется
  - timeout_ms < 1000 отклоняется
  - timeout_ms > 60000 отклоняется
  - Пустое имя монитора отклоняется
  - Невалидный HTTP method отклоняется
  - expected_status вне диапазона 100-599 отклоняется

- Uptime calculation
  - 100 проверок, все successful — uptime 100%
  - 100 проверок, 1 failed — uptime 99%
  - 100 проверок, все failed — uptime 0%
  - Пустой список проверок — uptime 0% (или N/A)
  - Корректный расчёт avg/min/max response_time
  - Корректный расчёт downtime_minutes на основе interval_seconds

- Incident detection logic
  - 1 неудачная проверка при threshold=3 — инцидент НЕ создаётся
  - 2 неудачные проверки подряд при threshold=3 — инцидент НЕ создаётся
  - 3 неудачные проверки подряд при threshold=3 — инцидент создаётся
  - Неудачные проверки с успешной между ними — счётчик сбрасывается
  - Восстановление после инцидента — инцидент закрывается с resolved_at

- Alert cooldown logic
  - Первый алерт проходит (cooldown не активен)
  - Второй алерт в пределах cooldown — блокируется
  - Алерт после истечения cooldown — проходит
  - Recovery-алерт игнорирует cooldown — всегда проходит

- SSL certificate expiration
  - Сертификат истекает через 45 дней — нет алерта
  - Сертификат истекает через 30 дней — алерт (порог 30)
  - Сертификат истекает через 7 дней — алерт (порог 7)
  - Сертификат уже истёк — алерт (порог 1)
  - Определение правильного порога для дедупликации

- Scheduler: next check time
  - Монитор с interval=60, last_check 61 секунду назад — пора проверять
  - Монитор с interval=60, last_check 30 секунд назад — не пора
  - Монитор с interval=60, никогда не проверялся — пора проверять
  - Неактивный монитор — пропускается

- Check result evaluation
  - Status code 200, expected 200 — is_up: true
  - Status code 500, expected 200 — is_up: false
  - Timeout — is_up: false, error: "timeout exceeded"
  - DNS resolution error — is_up: false, error содержит описание
  - Connection refused — is_up: false, error содержит описание
  - body_contains "OK", ответ содержит "OK" — is_up: true
  - body_contains "OK", ответ не содержит "OK" — is_up: false

- Alert message formatting
  - Down-алерт содержит: имя, URL, код ответа, ошибку
  - Recovery-алерт содержит: имя, URL, длительность простоя
  - SSL-алерт содержит: имя, URL, дату истечения, дней до истечения
  - Telegram-формат: Markdown с эмодзи
  - Webhook-формат: JSON

### Интеграционные тесты

- Full flow: create monitor -> checker runs -> check saved -> status updated
  - Создать монитор через POST /api/v1/monitors с interval_seconds=10
  - Запустить checker
  - Подождать выполнения проверки (до 15 секунд)
  - GET /api/v1/monitors/:id — current_status == "up"
  - GET /api/v1/monitors/:id/checks — список содержит хотя бы 1 проверку
  - Проверить Redis: ключ monitor:status:{id} содержит актуальный статус

- Incident detection: mock server returns 500
  - Создать монитор с url=mock_server, consecutive_failures_threshold=3
  - Mock server возвращает 500
  - Подождать 3 * interval_seconds + буфер
  - GET /api/v1/monitors/:id/incidents — список содержит 1 инцидент с resolved_at = null
  - Проверить Kafka: событие monitor.down опубликовано

- Recovery: mock server recovers
  - Продолжение предыдущего теста: mock server начинает возвращать 200
  - Подождать 1 * interval_seconds + буфер
  - GET /api/v1/monitors/:id/incidents — инцидент закрыт (resolved_at != null)
  - Проверить Kafka: событие monitor.up опубликовано

- Uptime endpoint
  - Создать монитор, вставить в БД 100 записей checks (90 up, 10 down)
  - GET /api/v1/monitors/:id/uptime?period=24h
  - Проверить uptime_percentage == 90.0000
  - Проверить total_checks == 100, successful_checks == 90, failed_checks == 10

- SSL monitoring
  - Поднять mock HTTPS-сервер с сертификатом, истекающим через 5 дней
  - Создать монитор с url=mock_https_server
  - Подождать выполнения проверки
  - Проверить: в checks записан tls_expires_at
  - Проверить Kafka: событие monitor.ssl_expiring опубликовано

- Concurrent checks
  - Создать 50 мониторов с interval_seconds=10
  - Запустить checker с worker_pool_size=20
  - Подождать 15 секунд
  - Проверить: все 50 мониторов имеют хотя бы 1 проверку
  - Проверить: не более 20 проверок выполнялось одновременно (через метрики или логи)

- Alert delivery
  - Создать webhook alert channel с url=mock_webhook_server
  - Создать монитор, связать с каналом
  - Mock target server возвращает 500
  - Подождать обнаружения инцидента + обработки Kafka + отправки
  - Проверить: mock webhook server получил POST с телом алерта
  - Проверить: alert_log содержит запись с success=true

- Pause/Resume
  - Создать монитор, дождаться первой проверки
  - POST /api/v1/monitors/:id/pause
  - Подождать 2 * interval_seconds
  - Проверить: новых проверок не появилось
  - POST /api/v1/monitors/:id/resume
  - Подождать interval_seconds + буфер
  - Проверить: новая проверка появилась

- Testcontainers: PostgreSQL + Redis + Kafka + mock HTTP server
  - Все интеграционные тесты используют testcontainers
  - Каждый тест получает чистое окружение (truncate tables)
  - Mock HTTP-сервер через httptest.NewServer или httptest.NewTLSServer

### Нагрузочные тесты

- 500 мониторов с interval_seconds=30
  - Все мониторы направлены на mock-сервер с response_time ~100ms
  - Метрики: checks/sec (ожидание ~17), scheduler lag (< 1 секунда), alert latency (< 10 секунд)
  - Потребление памяти: < 200 МБ при 500 мониторах
  - CPU: < 50% одного ядра при стабильной нагрузке

## Чекпоинты реализации

1. Структура проекта — каталоги (cmd/api-server/, cmd/checker/, cmd/alert-worker/, internal/, migrations/, configs/, scripts/), go.mod, Makefile с командами (build, run, test, lint, migrate), Docker Compose с PostgreSQL, Redis, Kafka (Kraft mode)
2. Схема БД — миграции через goose: таблицы monitors, checks (с партиционированием), incidents, alert_channels, monitor_alert_channels, alert_log, индексы, создание первых партиций
3. Domain layer — структуры Monitor, Check, Incident, AlertChannel, AlertLog, доменные ошибки (ErrNotFound, ErrAlreadyPaused, ErrAlreadyActive, ErrInvalidURL), интерфейсы репозиториев
4. Repository layer — PostgreSQL-репозитории (pgx): CRUD monitors, insert checks, incidents, alert_channels, alert_log, uptime queries
5. REST API — chi-роутер, HTTP-обработчики для CRUD monitors и alert_channels, middleware (logging, request_id, recover)
6. Checker — scheduler (ticker + fan-out), HTTP-проверка (net/http client), worker pool (семафор), запись результатов в PostgreSQL
7. Статус в Redis — обновление latest status после каждой проверки (monitor:status:{id}), чтение для дашборда
8. Incident detection — подсчёт consecutive failures (Redis INCR/DEL), создание/закрытие инцидентов в PostgreSQL
9. Kafka events — продюсер в checker: публикация monitor.down, monitor.up при смене статуса
10. Alert channels CRUD — REST API для каналов, связь monitor-channel через monitor_alert_channels
11. Alert worker — Kafka consumer, определение каналов для монитора, отправка уведомлений (Telegram HTTP API, webhook HTTP POST, email через SMTP)
12. Alert cooldown — Redis SET NX EX для per-monitor cooldown, логирование в alert_log
13. SSL certificate monitoring — извлечение TLS peer certificates при HTTPS-проверке, запись tls_expires_at, детекция приближающегося истечения, событие monitor.ssl_expiring
14. Uptime calculation — SQL-запрос с агрегацией по checks за период, эндпоинт GET /api/v1/monitors/:id/uptime
15. Dashboard и status page — GET /api/v1/dashboard (из Redis-кэша), GET /api/v1/status (публичные мониторы), overall_status
16. Unit-тесты — валидация, uptime calculation, incident detection, alert cooldown, SSL expiration, scheduler, check evaluation, message formatting
17. Интеграционные тесты — testcontainers (PostgreSQL, Redis, Kafka, mock HTTP), full flow, incident flow, recovery, concurrent checks, alert delivery
18. Dockerfile — multi-stage build для каждого компонента (api-server, checker, alert-worker), финальный образ на scratch/distroless, docker-compose.yml для полного запуска
19. Prometheus метрики — checks_total (counter, labels: monitor_id, is_up), check_duration_seconds (histogram), alerts_sent_total (counter, labels: channel_type, alert_type), monitors_status (gauge, labels: status), scheduler_lag_seconds (histogram), active_checks (gauge)

## Что практикуется

- Модуль 03 (основы Go) — структуры, интерфейсы, обработка ошибок, работа с пакетами net/http и crypto/tls
- Модуль 04 (продвинутые типы) — указатели, интерфейсы репозиториев и alert senders, полиморфизм
- Модуль 05 (обработка ошибок) — доменные ошибки, wrapping, sentinel errors, обработка HTTP/network ошибок
- Модуль 06 (конкурентность) — горутины (scheduler, workers, alert consumer), каналы (task queue), sync.WaitGroup, семафор
- Модуль 07 (контекст) — context.WithTimeout для каждой HTTP-проверки, context для graceful shutdown, передача через слои
- Модуль 08 (runtime) — управление пулом горутин, контроль потребления памяти при большом числе мониторов
- Модуль 09 (пакеты и модули) — структура multi-binary проекта (3 cmd/), internal/, разделение пакетов
- Модуль 10 (практики кодирования) — линтер, naming conventions, code organization
- Модуль 11 (PostgreSQL основы) — SQL-запросы, INSERT, SELECT с агрегацией, JOIN для связей monitor-channel
- Модуль 12 (индексы) — составные индексы, partial indexes (WHERE is_active = true), EXPLAIN ANALYZE для uptime-запросов
- Модуль 13 (транзакции) — транзакция при создании/закрытии инцидента, атомарное обновление статуса
- Модуль 14 (Docker) — Docker Compose с 5+ сервисами, multi-stage build, healthcheck, depends_on
- Модуль 15 (REST API) — полный CRUD, пагинация, фильтрация, публичный API (status page)
- Модуль 17 (Redis) — кэширование статусов, rate limiting алертов, дедупликация SSL-алертов, atomic operations (SET NX EX)
- Модуль 18 (Kafka) — продюсер (checker), консюмер (alert worker), consumer groups, партиционирование
- Модуль 19 (тестирование) — unit-тесты (table-driven), интеграционные тесты с testcontainers, mock HTTP-серверы
- Модуль 20 (принципы проектирования) — SOLID, SRP (scheduler/worker/alerter разделены), OCP (новые типы каналов)
- Модуль 21 (паттерны) — Strategy (alert channel implementations: Telegram/email/webhook), Worker Pool, Fan-out
- Модуль 22 (архитектура) — Clean Architecture, Dependency Injection, разделение на компоненты
- Модуль 23 (микросервисы) — 3 компонента (API, checker, alert worker), health checks, мониторинг
- Модуль 24 (мониторинг) — Prometheus метрики, структурированное логирование через slog
- Модуль 25 (профилирование) — оптимизация checker при большом числе мониторов, pprof для анализа горутин и памяти
