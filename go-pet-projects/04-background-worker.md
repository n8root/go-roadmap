# Пет-проект 4: Сервис обработки фоновых задач (Background Worker)

## Описание проекта

Сервис для обработки фоновых задач: отправка email, генерация отчётов, обработка изображений, импорт/экспорт данных. Построен на паттерне Worker Pool с использованием Apache Kafka для очередей задач.

Бизнес-ценность:

- Разгрузка основных сервисов от тяжёлых операций
- Асинхронная обработка задач (email, PDF-отчёты, уведомления)
- Масштабируемость: больше воркеров — больше пропускная способность
- Надёжность: ретраи, dead letter queue, гарантия обработки
- Мониторинг: статус каждой задачи, метрики обработки
- Универсальный инструмент для любого микросервиса

## Технологический стек

- Go 1.22+
- kafka-go (segmentio) — очередь задач
- pgx — драйвер PostgreSQL (хранение задач и истории)
- go-redis — Redis (дедупликация, distributed locking)
- chi — HTTP-роутер для REST API управления задачами
- slog — структурированное логирование
- Docker и Docker Compose — контейнеризация
- testcontainers-go — интеграционные тесты
- golangci-lint — линтер
- Makefile — автоматизация команд
- Prometheus client — метрики обработки

## Функциональные требования

### Типы задач

#### email — отправка email (smtp-заглушка для dev)

- Параметры: to (строка, email получателя), subject (строка, тема), body (строка, текст), template_id (строка, опционально, идентификатор шаблона)
- Валидация: to обязательно, валидный email; subject обязательно, 1-255 символов; body обязательно, до 50000 символов
- Результат: message_id (строка, идентификатор отправленного письма)
- Приоритет по умолчанию: high
- Типичное время выполнения: < 1 секунды (заглушка)

#### report — генерация PDF/CSV отчёта

- Параметры: report_type (строка, тип отчёта: "sales", "users", "activity"), filters (объект, фильтры для выборки данных), format (строка, "pdf" или "csv")
- Валидация: report_type обязательно, должен быть из допустимых; format обязательно, "pdf" или "csv"
- Результат: file_url (строка, ссылка на сгенерированный файл), file_size (число, размер в байтах), rows_count (число, количество строк в отчёте)
- Приоритет по умолчанию: medium
- Типичное время выполнения: 5-30 секунд в зависимости от объёма данных

#### image_resize — обработка изображения

- Параметры: source_url (строка, URL исходного изображения), target_sizes (список объектов Size: width, height), quality (число, 1-100, по умолчанию 85)
- Валидация: source_url обязательно, валидный URL; target_sizes обязательно, минимум 1 элемент; quality — число от 1 до 100
- Результат: images (список объектов: size (width, height), url (строка, URL обработанного изображения), file_size (число))
- Приоритет по умолчанию: low
- Типичное время выполнения: 2-10 секунд в зависимости от размера

#### data_import — импорт данных из CSV

- Параметры: file_url (строка, URL CSV-файла), target_table (строка, целевая таблица), mapping (объект, маппинг колонок CSV -> полей таблицы)
- Валидация: file_url обязательно, валидный URL; target_table обязательно; mapping обязательно, не пустой объект
- Результат: total_rows (число, всего строк в файле), imported_rows (число, успешно импортировано), skipped_rows (число, пропущено из-за ошибок), errors (список строк, описания ошибок по строкам)
- Прогресс: обновляется в процентах по ходу обработки (0-100%)
- Приоритет по умолчанию: medium
- Типичное время выполнения: зависит от размера файла

### REST API (управление задачами)

#### POST /api/v1/jobs — создать задачу

Тело запроса (JSON):

- type — строка, обязательное, тип задачи ("email", "report", "image_resize", "data_import")
- payload — объект, обязательное, параметры задачи (JSON, валидируется в зависимости от type)
- priority — строка, опциональное, приоритет ("low", "medium", "high", "critical"), по умолчанию зависит от типа задачи
- scheduled_at — строка RFC3339, опциональное, время отложенного запуска
- idempotency_key — строка, опциональное, ключ идемпотентности (UUID)

Тело ответа (JSON), статус 201 Created:

- id — строка (UUID)
- type — строка
- status — строка ("pending")
- priority — строка
- payload — объект
- scheduled_at — строка или null
- created_at — строка RFC3339

Ошибки:

- 400 Bad Request — невалидный type, невалидный payload для данного type, невалидный priority
- 409 Conflict — задача с таким idempotency_key уже существует (возвращает существующую задачу)

#### GET /api/v1/jobs/:id — статус задачи

Тело ответа (JSON), статус 200 OK:

- id — строка (UUID)
- type — строка
- status — строка
- priority — строка
- payload — объект
- result — объект или null (результат выполнения)
- error — строка или null (описание ошибки)
- progress — число (0-100, процент выполнения)
- attempts — число (количество попыток)
- max_attempts — число
- scheduled_at — строка или null
- created_at — строка RFC3339
- started_at — строка или null
- finished_at — строка или null

Ошибки:

- 404 Not Found — задача не найдена

#### GET /api/v1/jobs — список задач

Параметры запроса:

- type — фильтр по типу задачи
- status — фильтр по статусу
- priority — фильтр по приоритету
- offset — смещение для пагинации (по умолчанию 0)
- limit — количество записей (по умолчанию 20, максимум 100)

Тело ответа (JSON), статус 200 OK:

- items — список задач (id, type, status, priority, progress, attempts, created_at, started_at, finished_at)
- total — число, общее количество задач по фильтру
- offset — число
- limit — число

#### DELETE /api/v1/jobs/:id — отмена задачи

- Отмена возможна только для задач в статусе pending
- Статус меняется на cancelled
- Если задача уже в статусе processing — 409 Conflict

Ответ, статус 204 No Content — тело отсутствует

Ошибки:

- 404 Not Found — задача не найдена
- 409 Conflict — задача не в статусе pending (нельзя отменить)

#### POST /api/v1/jobs/:id/retry — повторить failed задачу

- Повтор возможен только для задач в статусе failed или dead
- Сбрасывает счётчик попыток, статус меняется на pending
- Задача повторно отправляется в Kafka

Тело ответа (JSON), статус 200 OK:

- id — строка
- status — строка ("pending")
- attempts — число (0)

Ошибки:

- 404 Not Found — задача не найдена
- 409 Conflict — задача не в статусе failed или dead

#### GET /api/v1/health — проверка здоровья сервиса

Тело ответа (JSON), статус 200 OK:

- status — строка: "ok", "degraded" или "down"
- checks — список объектов:
  - name — строка ("postgresql", "redis", "kafka")
  - status — строка ("ok", "down")
  - response_time_ms — число

### Формат ошибок (единый для всех эндпоинтов)

Тело ответа (JSON):

- error — строка, код ошибки (например "job_not_found", "invalid_payload", "invalid_status_transition")
- message — строка, человекочитаемое описание ошибки

### Kafka

#### Топики

- jobs.pending — новые задачи, готовые к обработке
  - Партиции: 6
  - Ключ сообщения: job_id (гарантия порядка для одной задачи)
  - Формат значения: JSON (id, type, payload, priority, attempts, max_attempts, idempotency_key)

- jobs.retry — задачи для повторной обработки после ошибки
  - Партиции: 3
  - Ключ сообщения: job_id
  - Формат значения: JSON (id, type, payload, priority, attempts, max_attempts, retry_at)

- jobs.dead-letter — задачи, которые не удалось обработать после всех попыток
  - Партиции: 1
  - Ключ сообщения: job_id
  - Формат значения: JSON (id, type, payload, error, attempts, failed_at)

#### Consumer Group

- Имя группы: workers
- Автокоммит отключён — ручной коммит после успешной обработки
- Обработка ребалансировки: при присоединении/отсоединении воркеров

### Worker Pool

- Настраиваемое количество воркеров через переменную окружения WORKER_COUNT (по умолчанию 5)
- Каждый воркер — отдельная горутина, слушающая Kafka через общий consumer group
- Приоритизация обработки: critical > high > medium > low
- Ретраи с экспоненциальным backoff: 1s, 2s, 4s, 8s, 16s (base = 1s, factor = 2)
- Максимум попыток: 5 (настраиваемо через MAX_ATTEMPTS env)
- Dead Letter Queue: после исчерпания всех попыток задача перемещается в топик jobs.dead-letter
- Таймаут на выполнение одной задачи: настраиваемый через JOB_TIMEOUT env (по умолчанию 5 минут)
- Graceful shutdown: при получении SIGINT/SIGTERM воркеры дожидаются завершения текущих задач
- Дедупликация через Redis SETNX: при взятии задачи воркер устанавливает ключ job:{id}:lock с TTL; повторная обработка той же задачи предотвращается

### Статусы задач (State Machine)

- pending — задача создана, ожидает обработки
  - Допустимые переходы: processing, cancelled
- processing — задача взята воркером, выполняется
  - Допустимые переходы: completed, failed
- completed — задача успешно завершена
  - Финальный статус, переходов нет
- failed — ошибка при обработке, будет ретрай
  - Допустимые переходы: pending (ретрай), dead (исчерпаны попытки)
- dead — все попытки исчерпаны, задача не обработана
  - Допустимые переходы: pending (ручной ретрай через API)
- cancelled — задача отменена пользователем
  - Финальный статус, переходов нет

### Scheduled Jobs (отложенные задачи)

- Задачи с полем scheduled_at обрабатываются не раньше указанного времени
- При создании задачи с scheduled_at в будущем — задача сохраняется в PostgreSQL со статусом pending, но не отправляется в Kafka
- Планировщик (отдельная горутина) каждые 10 секунд проверяет pending-задачи с наступившим scheduled_at
- Найденные задачи отправляются в Kafka-топик jobs.pending
- Distributed lock через Redis для планировщика: только один инстанс сервиса выполняет роль планировщика

## Нефункциональные требования (метрики)

- Создание задачи (POST /api/v1/jobs): < 50 мс (p95)
- Начало обработки задачи после создания: < 1 секунда для high/critical приоритета
- Пропускная способность: 100 задач/сек при 10 воркерах
- Успешность ретраев: > 70% задач проходят после повторной попытки
- Гарантия обработки: 100% задач либо обработаны, либо попадают в dead letter queue
- Graceful shutdown: < 30 секунд (ожидание завершения текущих задач)
- Время старта сервиса: < 5 секунд
- Потребление памяти в idle: < 80 МБ

## Архитектура

### Компоненты

- API Server (chi) — REST API для создания и управления задачами, отправка сообщений в Kafka
- Worker Service (Kafka consumer) — пул горутин-воркеров, обработка задач, запись результатов

### Clean Architecture (для каждого компонента)

- transport — HTTP-обработчики (chi), маршрутизация, валидация запросов, формирование ответов
- service — бизнес-логика: создание задач, валидация payload, управление статусами
- repository — доступ к данным: PostgreSQL для хранения задач и логов
- domain — структуры данных: Job, JobLog, статусы, приоритеты, доменные ошибки
- worker — пул воркеров, Kafka consumer, диспетчеризация задач по типам
- handler — обработчики конкретных типов задач (email, report, image_resize, data_import)

### PostgreSQL

- Таблица jobs — полная история задач с результатами
- Таблица job_logs — подробные логи выполнения каждой задачи
- Миграции через goose

### Kafka

- Очереди задач: jobs.pending, jobs.retry, jobs.dead-letter
- Асинхронная передача задач между API Server и Worker Service

### Redis

- Дедупликация задач (idempotency key)
- Distributed lock для воркеров (предотвращение двойной обработки)
- Distributed lock для планировщика (один активный инстанс)

### Конфигурация

- Через переменные окружения
- Структура конфигурации: server (port, read_timeout, write_timeout), database (dsn, max_conns, min_conns), redis (addr, password, db), kafka (brokers, group_id), worker (count, job_timeout, max_attempts, backoff_base)

### Graceful Shutdown

- Перехват сигналов SIGINT и SIGTERM
- Остановка приёма новых сообщений из Kafka
- Ожидание завершения всех текущих задач (WaitGroup)
- Закрытие Kafka consumer и producer
- Закрытие соединений с PostgreSQL и Redis
- Таймаут на graceful shutdown: 30 секунд

## Схема базы данных

### Таблица jobs

- id — UUID PRIMARY KEY DEFAULT gen_random_uuid()
- type — VARCHAR(50) NOT NULL
- payload — JSONB NOT NULL
- result — JSONB (nullable, заполняется после успешного выполнения)
- error — TEXT (nullable, описание последней ошибки)
- status — VARCHAR(20) NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'processing', 'completed', 'failed', 'dead', 'cancelled'))
- priority — VARCHAR(20) NOT NULL DEFAULT 'medium' CHECK (priority IN ('low', 'medium', 'high', 'critical'))
- attempts — INTEGER NOT NULL DEFAULT 0
- max_attempts — INTEGER NOT NULL DEFAULT 5
- progress — INTEGER NOT NULL DEFAULT 0 CHECK (progress >= 0 AND progress <= 100)
- idempotency_key — VARCHAR(255) (nullable, уникальный ключ идемпотентности)
- scheduled_at — TIMESTAMPTZ (nullable, время отложенного запуска)
- created_at — TIMESTAMPTZ NOT NULL DEFAULT now()
- started_at — TIMESTAMPTZ (nullable, время начала обработки)
- finished_at — TIMESTAMPTZ (nullable, время завершения обработки)

Индексы:

- jobs_status_priority_idx — составной индекс по (status, priority) для выборки задач по статусу с учётом приоритета
- jobs_type_idx — индекс по type для фильтрации по типу задачи
- jobs_scheduled_at_idx — индекс по scheduled_at WHERE scheduled_at IS NOT NULL AND status = 'pending' (partial index для планировщика)
- jobs_idempotency_key_idx — уникальный индекс по idempotency_key WHERE idempotency_key IS NOT NULL (partial unique index)
- jobs_created_at_idx — индекс по created_at для сортировки и пагинации

### Таблица job_logs

- id — BIGSERIAL PRIMARY KEY
- job_id — UUID NOT NULL REFERENCES jobs(id) ON DELETE CASCADE
- level — VARCHAR(10) NOT NULL CHECK (level IN ('info', 'warn', 'error'))
- message — TEXT NOT NULL
- details — JSONB (nullable, дополнительные данные)
- created_at — TIMESTAMPTZ NOT NULL DEFAULT now()

Индексы:

- job_logs_job_id_created_at_idx — составной индекс по (job_id, created_at) для получения логов конкретной задачи в хронологическом порядке

## API спецификация

### POST /api/v1/jobs

Пример запроса (email):

- type — "email"
- payload — объект: to ("user@example.com"), subject ("Ваш заказ подтверждён"), body ("Здравствуйте! Ваш заказ #12345 подтверждён."), template_id ("order_confirmation")
- priority — "high"
- idempotency_key — "email-order-12345"

Пример запроса (report):

- type — "report"
- payload — объект: report_type ("sales"), filters (date_from, date_to, region), format ("csv")
- priority — "medium"

Пример запроса (image_resize):

- type — "image_resize"
- payload — объект: source_url ("https://storage.example.com/uploads/photo.jpg"), target_sizes (список: 800x600, 400x300, 150x150), quality (85)
- priority — "low"

Пример запроса (data_import):

- type — "data_import"
- payload — объект: file_url ("https://storage.example.com/uploads/users.csv"), target_table ("users"), mapping ("Имя" -> "name", "Email" -> "email", "Телефон" -> "phone")
- priority — "medium"
- scheduled_at — "2024-06-15T03:00:00Z"

Пример ответа (201 Created):

- id — "a1b2c3d4-e5f6-7890-abcd-ef1234567890"
- type — "email"
- status — "pending"
- priority — "high"
- payload — объект (echo)
- scheduled_at — null
- created_at — "2024-06-14T12:00:00Z"

### GET /api/v1/jobs/:id

Пример ответа (200 OK, задача завершена):

- id, type ("report"), status ("completed"), priority ("medium")
- payload — объект (исходные параметры)
- result — объект: file_url, file_size (1048576), rows_count (15000)
- error — null, progress — 100, attempts — 1, max_attempts — 5
- created_at, started_at, finished_at — строки RFC3339

Пример ответа (200 OK, задача в процессе):

- id, type ("data_import"), status ("processing"), priority ("medium")
- payload — объект (исходные параметры)
- result — null, error — null, progress — 42, attempts — 1
- started_at — строка RFC3339, finished_at — null

### GET /api/v1/jobs

Пример ответа (200 OK):

- items — список объектов: id, type, status, priority, progress, attempts, created_at, started_at, finished_at
- total — 150, offset — 0, limit — 20

## Конкурентные паттерны

### Worker Pool

- Фиксированное количество горутин-обработчиков (WORKER_COUNT)
- Каждая горутина читает сообщения из Kafka consumer group
- WaitGroup для отслеживания активных воркеров при shutdown

### Fan-Out

- Одна горутина Kafka consumer читает сообщения из топика
- Сообщения распределяются между множеством горутин-воркеров через буферизованный канал

### Pipeline

- Kafka message -> десериализация JSON -> валидация payload -> выбор обработчика по типу -> выполнение -> сохранение результата в PostgreSQL
- Ошибка на любом этапе прерывает pipeline; логирование через job_logs

### Semaphore

- Ограничение concurrent-задач одного типа через буферизованный канал (chan struct{})
- Лимиты: email — 20, report — 5, image_resize — 10, data_import — 3

### Context Timeout

- Каждая задача выполняется с context.WithTimeout (по умолчанию 5 минут)
- Обработчики проверяют ctx.Done() в длительных операциях
- Таймаут настраивается глобально и может быть переопределён для конкретного типа

### Graceful Shutdown

- context.WithCancel + WaitGroup: при SIGINT/SIGTERM отменяется корневой контекст
- Kafka consumer перестаёт читать, текущие задачи завершаются
- После завершения — закрытие ресурсов (Kafka, Redis, PostgreSQL)

## Требования к тестам

### Unit-тесты

- Валидация payload по типу задачи
  - email: валидный payload проходит проверку
  - email: пустое поле to — ошибка
  - email: невалидный email в to — ошибка
  - email: subject длиннее 255 символов — ошибка
  - report: валидный payload проходит проверку
  - report: невалидный report_type — ошибка
  - report: невалидный format (не "pdf" и не "csv") — ошибка
  - image_resize: пустой target_sizes — ошибка
  - image_resize: quality вне диапазона 1-100 — ошибка
  - data_import: пустой mapping — ошибка
  - Неизвестный тип задачи — ошибка

- Логика приоритизации
  - Сортировка задач по приоритету: critical первый, low последний
  - Задачи одного приоритета обрабатываются в порядке создания (FIFO)

- Логика ретраев (экспоненциальный backoff)
  - Попытка 1: задержка 1 секунда
  - Попытка 2: задержка 2 секунды
  - Попытка 3: задержка 4 секунды
  - Попытка 4: задержка 8 секунд
  - Попытка 5: задержка 16 секунд
  - Jitter добавляется к задержке (±20%)

- State machine (переходы статусов)
  - pending -> processing: допустимо
  - pending -> cancelled: допустимо
  - processing -> completed: допустимо
  - processing -> failed: допустимо
  - failed -> pending (ретрай): допустимо
  - failed -> dead: допустимо
  - dead -> pending (ручной ретрай): допустимо
  - completed -> любой: ошибка
  - cancelled -> любой: ошибка
  - processing -> pending: ошибка
  - pending -> completed: ошибка (без processing)

- Worker Pool
  - Запуск пула: N воркеров создаются и готовы к работе
  - Обработка задачи: воркер берёт задачу, вызывает обработчик, записывает результат
  - Shutdown: все воркеры завершаются, WaitGroup достигает нуля
  - Контекст отменён: воркеры прекращают приём новых задач

- Дедупликация
  - Первая задача с idempotency_key — создаётся
  - Повторная задача с тем же idempotency_key — возвращает существующую
  - Задачи с разными idempotency_key — обе создаются
  - Задача без idempotency_key — всегда создаётся

- Планировщик (Scheduler)
  - Задача с scheduled_at в прошлом — отправляется в Kafka немедленно
  - Задача с scheduled_at в будущем — не отправляется
  - Задача с scheduled_at = null — отправляется в Kafka при создании
  - Проверка: планировщик находит все pending-задачи с наступившим scheduled_at

- Обработчики задач (с замоканными зависимостями)
  - EmailHandler: формирует письмо, вызывает SMTP-клиент, возвращает message_id
  - EmailHandler: ошибка SMTP — возвращает ошибку для ретрая
  - ReportHandler: генерирует CSV, сохраняет файл, возвращает URL и метаданные
  - ReportHandler: пустая выборка — генерирует пустой файл с заголовками
  - ImageResizeHandler: обрабатывает изображение, генерирует N размеров, возвращает список URL
  - ImageResizeHandler: невалидный source_url — ошибка
  - DataImportHandler: парсит CSV, импортирует данные, обновляет progress, возвращает статистику
  - DataImportHandler: некорректный CSV — возвращает ошибки по строкам

### Интеграционные тесты

- Полный флоу: создание задачи -> обработка воркером -> результат
  - Создать задачу через POST /api/v1/jobs (тип email)
  - Подождать обработки (до 5 секунд)
  - Проверить GET /api/v1/jobs/:id — status = "completed", result содержит message_id
  - Проверить наличие записей в job_logs

- Retry флоу: ошибка -> ретрай с backoff -> успех или DLQ
  - Создать задачу, которая гарантированно фейлится на первых 2 попытках
  - Подождать обработки (до 30 секунд с учётом backoff)
  - Проверить attempts = 3, status = "completed"
  - Проверить, что задержки между попытками соответствуют экспоненциальному backoff

- Dead Letter Queue
  - Создать задачу, которая всегда фейлится
  - Подождать исчерпания всех попыток
  - Проверить status = "dead", attempts = max_attempts
  - Проверить наличие сообщения в топике jobs.dead-letter

- Дедупликация (конкурентное создание задач)
  - Отправить 10 параллельных запросов POST /api/v1/jobs с одним idempotency_key
  - Проверить, что создана ровно одна задача
  - Все ответы содержат один и тот же job_id

- Отложенная задача (Scheduled Job)
  - Создать задачу с scheduled_at = now() + 15 секунд
  - Проверить, что задача не обработана в течение 10 секунд
  - Подождать ещё 10 секунд
  - Проверить status = "completed"

- Graceful Shutdown
  - Создать задачу (тип data_import с большим файлом)
  - Дождаться начала обработки (status = "processing")
  - Отправить SIGTERM сервису
  - Проверить, что задача завершается корректно (status = "completed", не "failed")
  - Проверить, что сервис остановился

- Отмена задачи
  - Создать задачу (не отправлять в Kafka сразу — scheduled_at в будущем)
  - DELETE /api/v1/jobs/:id — статус 204
  - Проверить status = "cancelled"
  - Дождаться scheduled_at — задача не обрабатывается

- Kafka consumer group rebalancing
  - Запустить 2 инстанса Worker Service, создать 20 задач
  - Проверить распределение задач между инстансами
  - Остановить один инстанс — оставшийся обрабатывает все новые задачи

- Testcontainers: PostgreSQL (миграции, CRUD), Redis (дедупликация, distributed lock), Kafka (producer/consumer, consumer group)

### Нагрузочные тесты

- Скрипт k6: создание задач
  - Сценарий: генерация уникальных задач разных типов, POST /api/v1/jobs
  - Нагрузка: ramp-up от 0 до 200 RPS за 30 секунд, удержание 200 RPS 2 минуты
  - Критерии успеха:
    - p95 response time < 50 мс
    - Error rate < 0.1%
    - Все ответы — 201

- Метрики воркеров
  - Измерение: обработано задач/сек при разном количестве воркеров (5, 10, 20)
  - Измерение: среднее время обработки по типу задачи
  - Измерение: процент задач, прошедших с ретраем
  - Измерение: длина очереди в Kafka (consumer lag)

## Чекпоинты реализации

1. Структура проекта + Docker Compose (PostgreSQL + Redis + Kafka)
   - Каталоги: cmd/api/, cmd/worker/, internal/, migrations/, configs/, scripts/
   - go.mod, Makefile с командами build, run-api, run-worker, test, lint, migrate
   - Docker Compose: PostgreSQL 16, Redis 7, Kafka (KRaft mode, без ZooKeeper)

2. Схема БД + миграции
   - Миграции через goose: таблицы jobs и job_logs
   - Индексы: составной (status, priority), type, scheduled_at (partial), idempotency_key (partial unique), created_at

3. Domain layer: Job entity, state machine
   - Структуры Job, JobLog, Priority, Status
   - Метод ValidateTransition(from, to Status) для проверки допустимых переходов
   - Доменные ошибки: ErrJobNotFound, ErrInvalidTransition, ErrDuplicateJob, ErrInvalidPayload

4. Repository: JobRepo (pgx)
   - Методы: Create, GetByID, List (с фильтрами и пагинацией), UpdateStatus, UpdateProgress, UpdateResult, Delete
   - Метод GetPendingScheduled — выборка задач с наступившим scheduled_at
   - Метод CreateLog — запись лога выполнения

5. API Server: CRUD endpoints (chi)
   - Роутер с middleware: logging, request_id, recover
   - Обработчики: CreateJob, GetJob, ListJobs, CancelJob, RetryJob, Health
   - Валидация payload в зависимости от типа задачи

6. Kafka producer: отправка задач в топик
   - Producer: отправка сообщений в jobs.pending
   - Сериализация Job в JSON
   - Ключ партиционирования: job_id

7. Worker Pool: Kafka consumer + горутины-воркеры
   - Consumer group "workers" читает из jobs.pending и jobs.retry
   - Буферизованный канал для распределения задач воркерам
   - WaitGroup для отслеживания активных воркеров

8. Job handlers: email (заглушка), report (CSV генерация)
   - EmailHandler: логирует параметры, возвращает фиктивный message_id
   - ReportHandler: генерирует CSV из фиктивных данных, сохраняет в файл
   - Интерфейс JobHandler: Process(ctx context.Context, job Job) (Result, error)
   - Registry обработчиков: map[string]JobHandler

9. Job handlers: image_resize, data_import
   - ImageResizeHandler: заглушка, возвращает фиктивные URL обработанных изображений
   - DataImportHandler: парсит CSV (заглушка), обновляет progress в процессе

10. Retry logic: экспоненциальный backoff, DLQ
    - При ошибке: увеличить attempts, вычислить delay, отправить в jobs.retry с retry_at
    - Consumer для jobs.retry: ждёт наступления retry_at, затем обрабатывает
    - При attempts >= max_attempts: отправить в jobs.dead-letter, статус = "dead"

11. Дедупликация через Redis
    - При создании задачи с idempotency_key: Redis SETNX с TTL 24 часа
    - При взятии задачи воркером: Redis SET job:{id}:lock с TTL = job_timeout
    - Освобождение лока после обработки

12. Scheduled jobs: планировщик
    - Горутина-планировщик: ticker каждые 10 секунд
    - Distributed lock через Redis: только один инстанс выполняет роль планировщика
    - Выборка pending-задач с scheduled_at <= now(), отправка в Kafka

13. Progress tracking для long-running jobs
    - DataImportHandler обновляет progress в PostgreSQL по мере обработки строк CSV
    - GET /api/v1/jobs/:id возвращает актуальный progress
    - Обновление progress не чаще чем раз в секунду (батчинг)

14. Graceful shutdown
    - Перехват SIGINT/SIGTERM
    - Отмена корневого контекста
    - Ожидание WaitGroup (активные воркеры)
    - Закрытие ресурсов в правильном порядке: Kafka consumer -> воркеры -> Kafka producer -> Redis -> PostgreSQL

15. Unit-тесты
    - Тесты валидации payload (table-driven tests)
    - Тесты state machine (все допустимые и недопустимые переходы)
    - Тесты backoff-расчёта
    - Тесты сервисного слоя (моки через testify/mock)
    - Тесты обработчиков задач (моки внешних зависимостей)

16. Интеграционные тесты (testcontainers)
    - PostgreSQL + Redis + Kafka в контейнерах
    - Полный флоу: API -> Kafka -> Worker -> PostgreSQL
    - Тесты ретраев и DLQ
    - Тесты дедупликации
    - Тесты scheduled jobs
    - Тесты graceful shutdown

17. Dockerfile + полный Docker Compose
    - Multi-stage build: builder (go build) -> scratch/distroless
    - Отдельные образы для api и worker
    - Docker Compose: api, worker, postgresql, redis, kafka
    - Healthcheck для всех сервисов

18. Prometheus метрики
    - jobs_created_total (counter, labels: type, priority) — количество созданных задач
    - jobs_processed_total (counter, labels: type, status) — количество обработанных задач
    - jobs_failed_total (counter, labels: type) — количество неудачных попыток
    - job_processing_duration_seconds (histogram, labels: type) — время обработки задачи
    - jobs_in_progress (gauge, labels: type) — количество задач в обработке прямо сейчас
    - kafka_consumer_lag (gauge) — отставание consumer от producer
    - worker_pool_active_workers (gauge) — количество активных воркеров

## Что практикуется

- Модуль 03 (основы Go) — структуры, интерфейсы, слайсы, работа с JSON
- Модуль 04 (продвинутые типы) — указатели, интерфейсы обработчиков (JobHandler), полиморфизм
- Модуль 05 (обработка ошибок) — доменные ошибки, wrapping, sentinel errors, коды ошибок для API
- Модуль 06 (конкурентность) — горутины (worker pool), каналы (fan-out), sync.WaitGroup, буферизованные каналы (semaphore)
- Модуль 07 (контекст) — context.WithTimeout для задач, context.WithCancel для shutdown, передача контекста через pipeline
- Модуль 09 (пакеты и модули) — структура проекта, internal/, разделение cmd/api и cmd/worker
- Модуль 10 (практики кодирования) — линтер, именование, форматирование, code review
- Модуль 11 (PostgreSQL основы) — CRUD-запросы, INSERT, SELECT, UPDATE, работа с JSONB
- Модуль 12 (индексы) — составные индексы, partial index, EXPLAIN ANALYZE
- Модуль 13 (транзакции) — транзакция при обновлении статуса (проверка текущего статуса + обновление)
- Модуль 14 (Docker) — Docker Compose с 5 сервисами, multi-stage build, healthcheck
- Модуль 15 (REST API) — chi роутер, JSON, статус-коды, middleware, фильтрация, пагинация
- Модуль 17 (Redis) — distributed locking (SETNX), дедупликация, TTL
- Модуль 18 (Kafka) — producer, consumer, consumer groups, партиционирование, DLQ, ручной коммит offset
- Модуль 19 (тестирование) — unit-тесты, table-driven tests, моки, testcontainers, интеграционные тесты
- Модуль 20 (принципы проектирования) — SOLID, SRP (разделение API и Worker), DIP (интерфейсы)
- Модуль 21 (паттерны) — Strategy (обработчики задач по типу), State Machine (статусы задач), Registry (реестр обработчиков)
- Модуль 22 (архитектура) — Clean Architecture, Dependency Injection, разделение на компоненты
- Модуль 23 (микросервисы) — retry с backoff, timeout, circuit breaker (опционально), dead letter queue
- Модуль 24 (мониторинг) — Prometheus метрики, структурированное логирование через slog
- Модуль 25 (профилирование) — pprof для анализа производительности воркеров под нагрузкой
