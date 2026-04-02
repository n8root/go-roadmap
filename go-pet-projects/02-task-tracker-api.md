# Пет-проект 2: API трекера задач с уведомлениями

## Описание проекта

REST и gRPC API для управления проектами, досками и задачами в команде. Включает систему уведомлений через Apache Kafka — при назначении задачи, смене статуса, новых комментариях и приближении дедлайна.

Бизнес-ценность:

- Внутренний инструмент для управления задачами команды (замена Jira/Trello для небольших команд)
- Полный контроль над данными и процессами
- Интеграция с внутренними системами через gRPC
- Гибкая система уведомлений через Kafka (легко подключить email, Telegram, Slack)
- Полнотекстовый поиск по задачам без внешних зависимостей (PostgreSQL tsvector)

## Технологический стек

- Go 1.22+
- chi — HTTP-роутер для REST API
- gRPC + protobuf — внутреннее межсервисное взаимодействие
- pgx — драйвер PostgreSQL
- goose — миграции базы данных
- go-redis — клиент Redis
- kafka-go (segmentio) — клиент Apache Kafka
- golang-jwt/jwt — JWT-аутентификация
- bcrypt — хэширование паролей
- slog — структурированное логирование
- Docker и Docker Compose — контейнеризация всего окружения
- testcontainers-go — интеграционные тесты
- golangci-lint — линтер
- Makefile — автоматизация команд
- buf — управление protobuf-файлами

## Функциональные требования

### REST API (внешние клиенты)

- Аутентификация
  - POST /api/v1/auth/register — регистрация пользователя (email, password, name)
  - POST /api/v1/auth/login — вход, возвращает access_token (JWT, 15 мин) и refresh_token (JWT, 7 дней)
  - POST /api/v1/auth/refresh — обновление access_token по refresh_token
  - Все остальные эндпоинты требуют заголовок Authorization: Bearer <access_token>

- Проекты
  - POST /api/v1/projects — создать проект (name, description)
  - GET /api/v1/projects — список проектов текущего пользователя
  - GET /api/v1/projects/:id — детали проекта
  - PUT /api/v1/projects/:id — обновить проект
  - DELETE /api/v1/projects/:id — удалить проект (только владелец)
  - POST /api/v1/projects/:id/members — добавить участника (user_id, role: admin/member/viewer)
  - DELETE /api/v1/projects/:id/members/:user_id — удалить участника

- Доски
  - POST /api/v1/projects/:project_id/boards — создать доску (name, position)
  - GET /api/v1/projects/:project_id/boards — список досок проекта
  - PUT /api/v1/boards/:id — обновить доску (name, position)
  - DELETE /api/v1/boards/:id — удалить доску

- Задачи
  - POST /api/v1/boards/:board_id/tasks — создать задачу
  - GET /api/v1/tasks/:id — детали задачи
  - PUT /api/v1/tasks/:id — обновить задачу
  - DELETE /api/v1/tasks/:id — удалить задачу
  - PUT /api/v1/tasks/:id/move — переместить задачу на другую доску (board_id, position)
  - PUT /api/v1/tasks/:id/assign — назначить исполнителя (user_id)
  - GET /api/v1/projects/:project_id/tasks — список задач проекта с фильтрацией и сортировкой

- Комментарии
  - POST /api/v1/tasks/:task_id/comments — добавить комментарий (body)
  - GET /api/v1/tasks/:task_id/comments — список комментариев задачи
  - PUT /api/v1/comments/:id — обновить комментарий (только автор)
  - DELETE /api/v1/comments/:id — удалить комментарий (только автор)

- Поиск
  - GET /api/v1/projects/:project_id/tasks/search?q=текст — полнотекстовый поиск задач

- Health check
  - GET /api/v1/health — проверка PostgreSQL, Redis, Kafka

### gRPC API (внутреннее взаимодействие)

- TaskService
  - GetTask(GetTaskRequest) returns (Task) — получение задачи по ID
  - ListTasks(ListTasksRequest) returns (ListTasksResponse) — список задач с фильтрацией
  - CreateTask(CreateTaskRequest) returns (Task) — создание задачи
  - UpdateTaskStatus(UpdateTaskStatusRequest) returns (Task) — смена статуса задачи

- NotificationService
  - SendNotification(SendNotificationRequest) returns (SendNotificationResponse) — отправка уведомления
  - ListNotifications(ListNotificationsRequest) returns (ListNotificationsResponse) — список уведомлений пользователя
  - MarkAsRead(MarkAsReadRequest) returns (Empty) — пометить уведомление прочитанным

### Модель задачи

- title — заголовок (обязательно, 1-255 символов)
- description — описание (опционально, до 10000 символов)
- priority — приоритет: low, medium, high, critical
- assignee_id — назначенный пользователь (опционально)
- board_id — доска, на которой находится задача
- position — позиция на доске (для сортировки drag-and-drop)
- labels — список меток/тегов (массив строк)
- deadline — срок выполнения (опционально)
- created_by — автор задачи
- created_at — время создания
- updated_at — время последнего обновления

### Фильтрация задач

- По статусу (доске) — board_id
- По исполнителю — assignee_id
- По приоритету — priority
- По меткам — label (любая из указанных)
- По диапазону дат создания — created_from, created_to
- По наличию дедлайна — has_deadline (true/false)
- По просроченности — overdue (true/false)

### Сортировка задач

- По приоритету (critical -> low или low -> critical)
- По дедлайну (ближайший первый)
- По дате создания (новые первые или старые первые)
- По позиции на доске

### Пагинация

- Cursor-based пагинация (не offset)
- Параметры: cursor (строка, опционально), limit (число, по умолчанию 20, максимум 100)
- Ответ включает: items, next_cursor, has_more

### Уведомления через Kafka

- Топик: task-events
- Формат сообщений: JSON с полями event_type, task_id, project_id, actor_id, target_user_id, payload, timestamp
- Типы событий:
  - task.assigned — задача назначена на пользователя
  - task.status_changed — задача перемещена на другую доску
  - task.commented — добавлен комментарий к задаче
  - task.deadline_approaching — до дедлайна менее 24 часов
- Notification Service читает из Kafka и сохраняет уведомления в PostgreSQL
- Фоновый воркер проверяет приближающиеся дедлайны каждые 15 минут

### Redis

- Кэширование JWT-сессий (для быстрой проверки валидности токена)
- Кэш задач (часто запрашиваемые задачи, TTL 5 минут)
- Инвалидация кэша при обновлении задачи
- Blacklist для отозванных refresh_token

### Полнотекстовый поиск

- PostgreSQL tsvector/tsquery по полям title и description
- Поддержка русского и английского языков
- GIN-индекс для быстрого поиска
- Ранжирование результатов по релевантности (ts_rank)

## Нефункциональные требования (метрики)

- Время отклика API (CRUD операции): < 100 мс (p95)
- Время отклика поиска: < 200 мс (p95)
- Время доставки уведомления (от события до записи в БД): < 5 секунд
- Пропускная способность: 500 RPS для чтения, 100 RPS для записи
- Консистентность данных: ни одна задача или комментарий не теряется
- Время генерации JWT: < 5 мс
- Время валидации JWT: < 1 мс (из Redis-кэша)
- Время старта каждого сервиса: < 5 секунд
- Потребление памяти: < 100 МБ на сервис в idle

## Архитектура

### Микросервисы

- Task Service (основной)
  - REST API для внешних клиентов
  - gRPC сервер для внутренних запросов
  - Публикует события в Kafka при изменениях задач
  - Управляет всеми CRUD-операциями
  - Порты: 8080 (REST), 50051 (gRPC)

- Notification Service
  - Kafka consumer — читает из топика task-events
  - Сохраняет уведомления в PostgreSQL
  - gRPC клиент к Task Service для получения деталей задач
  - Фоновый воркер для проверки дедлайнов
  - Порт: 50052 (gRPC)

### Clean Architecture (для каждого сервиса)

- transport — REST-хендлеры (chi), gRPC-хендлеры, middleware
- service — бизнес-логика
- repository — доступ к данным (PostgreSQL, Redis)
- domain — структуры данных, интерфейсы, доменные ошибки
- kafka — продюсер (Task Service), консюмер (Notification Service)

### PostgreSQL

- Общая база данных с разделением по схемам
- Таблицы: users, projects, project_members, boards, tasks, task_labels, comments, notifications

### Redis

- JWT-сессии и blacklist
- Кэш задач
- Общий инстанс для обоих сервисов

### Kafka

- Топик task-events: 3 партиции, replication factor 1 (для разработки)
- Ключ партиционирования: project_id (задачи одного проекта попадают в одну партицию)
- Consumer group: notification-service

## Схема базы данных

### Таблица users

- id — BIGSERIAL PRIMARY KEY
- email — VARCHAR(255) NOT NULL UNIQUE
- password_hash — VARCHAR(255) NOT NULL
- name — VARCHAR(255) NOT NULL
- created_at — TIMESTAMPTZ NOT NULL DEFAULT now()
- updated_at — TIMESTAMPTZ NOT NULL DEFAULT now()

Индексы:

- users_email_idx — уникальный индекс по email

### Таблица projects

- id — BIGSERIAL PRIMARY KEY
- name — VARCHAR(255) NOT NULL
- description — TEXT NOT NULL DEFAULT ''
- owner_id — BIGINT NOT NULL REFERENCES users(id)
- created_at — TIMESTAMPTZ NOT NULL DEFAULT now()
- updated_at — TIMESTAMPTZ NOT NULL DEFAULT now()

Индексы:

- projects_owner_id_idx — индекс по owner_id

### Таблица project_members

- id — BIGSERIAL PRIMARY KEY
- project_id — BIGINT NOT NULL REFERENCES projects(id) ON DELETE CASCADE
- user_id — BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE
- role — VARCHAR(20) NOT NULL DEFAULT 'member' CHECK (role IN ('admin', 'member', 'viewer'))
- joined_at — TIMESTAMPTZ NOT NULL DEFAULT now()

Индексы:

- project_members_project_user_idx — уникальный составной индекс по (project_id, user_id)
- project_members_user_id_idx — индекс по user_id (для поиска проектов пользователя)

### Таблица boards

- id — BIGSERIAL PRIMARY KEY
- project_id — BIGINT NOT NULL REFERENCES projects(id) ON DELETE CASCADE
- name — VARCHAR(255) NOT NULL
- position — INTEGER NOT NULL DEFAULT 0
- created_at — TIMESTAMPTZ NOT NULL DEFAULT now()

Индексы:

- boards_project_id_position_idx — составной индекс по (project_id, position)

### Таблица tasks

- id — BIGSERIAL PRIMARY KEY
- board_id — BIGINT NOT NULL REFERENCES boards(id) ON DELETE CASCADE
- title — VARCHAR(255) NOT NULL
- description — TEXT NOT NULL DEFAULT ''
- priority — VARCHAR(20) NOT NULL DEFAULT 'medium' CHECK (priority IN ('low', 'medium', 'high', 'critical'))
- position — INTEGER NOT NULL DEFAULT 0
- assignee_id — BIGINT REFERENCES users(id) ON DELETE SET NULL
- created_by — BIGINT NOT NULL REFERENCES users(id)
- deadline — TIMESTAMPTZ
- search_vector — tsvector
- created_at — TIMESTAMPTZ NOT NULL DEFAULT now()
- updated_at — TIMESTAMPTZ NOT NULL DEFAULT now()

Индексы:

- tasks_board_id_position_idx — составной индекс по (board_id, position)
- tasks_assignee_id_idx — индекс по assignee_id
- tasks_priority_idx — индекс по priority
- tasks_deadline_idx — индекс по deadline WHERE deadline IS NOT NULL
- tasks_search_vector_idx — GIN-индекс по search_vector

Триггер:

- Автоматическое обновление search_vector при INSERT/UPDATE на полях title и description
- search_vector = setweight(to_tsvector('russian', title), 'A') || setweight(to_tsvector('russian', description), 'B')

### Таблица task_labels

- id — BIGSERIAL PRIMARY KEY
- task_id — BIGINT NOT NULL REFERENCES tasks(id) ON DELETE CASCADE
- label — VARCHAR(100) NOT NULL

Индексы:

- task_labels_task_id_idx — индекс по task_id
- task_labels_label_idx — индекс по label (для фильтрации по метке)
- task_labels_task_label_idx — уникальный составной индекс по (task_id, label)

### Таблица comments

- id — BIGSERIAL PRIMARY KEY
- task_id — BIGINT NOT NULL REFERENCES tasks(id) ON DELETE CASCADE
- author_id — BIGINT NOT NULL REFERENCES users(id)
- body — TEXT NOT NULL
- created_at — TIMESTAMPTZ NOT NULL DEFAULT now()
- updated_at — TIMESTAMPTZ NOT NULL DEFAULT now()

Индексы:

- comments_task_id_created_at_idx — составной индекс по (task_id, created_at)

### Таблица notifications

- id — BIGSERIAL PRIMARY KEY
- user_id — BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE
- event_type — VARCHAR(50) NOT NULL
- task_id — BIGINT REFERENCES tasks(id) ON DELETE SET NULL
- project_id — BIGINT REFERENCES projects(id) ON DELETE SET NULL
- actor_id — BIGINT REFERENCES users(id) ON DELETE SET NULL
- message — TEXT NOT NULL
- is_read — BOOLEAN NOT NULL DEFAULT false
- created_at — TIMESTAMPTZ NOT NULL DEFAULT now()

Индексы:

- notifications_user_id_is_read_idx — составной индекс по (user_id, is_read) для быстрого получения непрочитанных
- notifications_user_id_created_at_idx — составной индекс по (user_id, created_at) для пагинации

## API спецификация

### Аутентификация

#### POST /api/v1/auth/register

Тело запроса (JSON):

- email — строка, обязательное, валидный email
- password — строка, обязательное, минимум 8 символов, минимум 1 цифра и 1 буква
- name — строка, обязательное, 1-255 символов

Тело ответа (JSON), статус 201 Created:

- id — число
- email — строка
- name — строка
- created_at — строка RFC3339

Ошибки:

- 400 Bad Request — невалидные данные
- 409 Conflict — email уже зарегистрирован

#### POST /api/v1/auth/login

Тело запроса (JSON):

- email — строка
- password — строка

Тело ответа (JSON), статус 200 OK:

- access_token — строка (JWT, 15 минут)
- refresh_token — строка (JWT, 7 дней)
- token_type — строка ("Bearer")
- expires_in — число (900 секунд)

Ошибки:

- 401 Unauthorized — неверный email или пароль

#### POST /api/v1/auth/refresh

Тело запроса (JSON):

- refresh_token — строка

Тело ответа (JSON), статус 200 OK:

- access_token — строка
- refresh_token — строка (ротация)
- token_type — строка
- expires_in — число

Ошибки:

- 401 Unauthorized — невалидный или истёкший refresh_token

### Проекты

#### POST /api/v1/projects

Тело запроса (JSON):

- name — строка, обязательное
- description — строка, опциональное

Тело ответа (JSON), статус 201 Created:

- id — число
- name — строка
- description — строка
- owner_id — число
- created_at — строка RFC3339

При создании проекта автоматически создаются 4 доски: Backlog, In Progress, Review, Done.

#### GET /api/v1/projects

Тело ответа (JSON), статус 200 OK:

- items — список проектов (id, name, description, role, created_at)

#### GET /api/v1/projects/:id

Тело ответа (JSON), статус 200 OK:

- id, name, description, owner_id, created_at, updated_at
- boards — список досок (id, name, position)
- members — список участников (user_id, name, email, role)

Ошибки:

- 403 Forbidden — нет доступа к проекту
- 404 Not Found — проект не найден

### Задачи

#### POST /api/v1/boards/:board_id/tasks

Тело запроса (JSON):

- title — строка, обязательное
- description — строка, опциональное
- priority — строка, опциональное (по умолчанию "medium")
- assignee_id — число, опциональное
- deadline — строка RFC3339, опциональное
- labels — список строк, опциональное

Тело ответа (JSON), статус 201 Created:

- id, title, description, priority, board_id, position, assignee_id, created_by, deadline, labels, created_at, updated_at

При назначении assignee_id публикуется событие task.assigned в Kafka.

#### GET /api/v1/projects/:project_id/tasks

Параметры запроса:

- board_id — фильтр по доске
- assignee_id — фильтр по исполнителю
- priority — фильтр по приоритету
- label — фильтр по метке
- created_from — фильтр по дате создания (от)
- created_to — фильтр по дате создания (до)
- has_deadline — фильтр по наличию дедлайна
- overdue — фильтр по просроченности
- sort — поле сортировки (priority, deadline, created_at, position)
- order — направление (asc, desc)
- cursor — курсор для пагинации
- limit — количество записей (по умолчанию 20, максимум 100)

Тело ответа (JSON), статус 200 OK:

- items — список задач
- next_cursor — строка или null
- has_more — boolean

#### PUT /api/v1/tasks/:id/move

Тело запроса (JSON):

- board_id — число, целевая доска
- position — число, позиция на доске

Публикуется событие task.status_changed в Kafka.

#### PUT /api/v1/tasks/:id/assign

Тело запроса (JSON):

- user_id — число или null (для снятия назначения)

Публикуется событие task.assigned в Kafka.

### Комментарии

#### POST /api/v1/tasks/:task_id/comments

Тело запроса (JSON):

- body — строка, обязательное, 1-5000 символов

Тело ответа (JSON), статус 201 Created:

- id, task_id, author_id, author_name, body, created_at

Публикуется событие task.commented в Kafka (уведомление исполнителю и автору задачи).

#### GET /api/v1/tasks/:task_id/comments

Тело ответа (JSON), статус 200 OK:

- items — список комментариев (id, author_id, author_name, body, created_at, updated_at)

### Поиск

#### GET /api/v1/projects/:project_id/tasks/search

Параметры запроса:

- q — строка поиска, обязательное, минимум 2 символа
- limit — количество результатов (по умолчанию 20)

Тело ответа (JSON), статус 200 OK:

- items — список задач с полем relevance (число, ранг релевантности)
- total — общее количество найденных задач

### gRPC API

#### TaskService (proto)

- rpc GetTask(GetTaskRequest) returns (Task)
  - GetTaskRequest: task_id (int64)
  - Task: id, title, description, priority, board_id, assignee_id, deadline, labels, created_at, updated_at

- rpc ListTasks(ListTasksRequest) returns (ListTasksResponse)
  - ListTasksRequest: project_id (int64), board_id (int64, optional), assignee_id (int64, optional), limit (int32), cursor (string)
  - ListTasksResponse: tasks (repeated Task), next_cursor (string), has_more (bool)

- rpc CreateTask(CreateTaskRequest) returns (Task)
  - CreateTaskRequest: board_id (int64), title (string), description (string), priority (string), assignee_id (int64)

- rpc UpdateTaskStatus(UpdateTaskStatusRequest) returns (Task)
  - UpdateTaskStatusRequest: task_id (int64), board_id (int64), position (int32)

#### NotificationService (proto)

- rpc ListNotifications(ListNotificationsRequest) returns (ListNotificationsResponse)
  - ListNotificationsRequest: user_id (int64), unread_only (bool), limit (int32), cursor (string)
  - ListNotificationsResponse: notifications (repeated Notification), next_cursor (string), has_more (bool)
  - Notification: id, event_type, task_id, project_id, actor_name, message, is_read, created_at

- rpc MarkAsRead(MarkAsReadRequest) returns (google.protobuf.Empty)
  - MarkAsReadRequest: notification_ids (repeated int64)

### Формат ошибок (единый для REST)

Тело ответа (JSON):

- error — строка, код ошибки (например "task_not_found", "access_denied", "invalid_input")
- message — строка, человекочитаемое описание
- details — список строк, детали по каждому полю (для ошибок валидации)

## Требования к тестам

### Unit-тесты

- Task service layer (с замоканным репозиторием)
  - Создание задачи: успешный сценарий
  - Создание задачи: невалидный title (пустой, слишком длинный)
  - Создание задачи: невалидный priority
  - Создание задачи: assignee не является участником проекта — ошибка
  - Обновление задачи: успешный сценарий
  - Обновление задачи: задача не найдена — ошибка
  - Перемещение задачи: на другую доску — событие в Kafka
  - Перемещение задачи: на несуществующую доску — ошибка
  - Назначение исполнителя: успешный сценарий — событие в Kafka
  - Удаление задачи: успешный сценарий
  - Получение списка задач: с фильтрами
  - Получение списка задач: пустой результат

- Auth middleware
  - Запрос с валидным JWT — пропускает, user_id доступен в контексте
  - Запрос без заголовка Authorization — 401
  - Запрос с невалидным JWT — 401
  - Запрос с истёкшим JWT — 401
  - Запрос с отозванным токеном (в blacklist) — 401

- Фильтрация и сортировка задач
  - Фильтр по одному полю
  - Комбинация нескольких фильтров
  - Сортировка по priority (asc, desc)
  - Сортировка по deadline (null в конце)
  - Cursor-based пагинация: первая страница, следующая страница, последняя страница

- Kafka-сообщения
  - Сериализация события task.assigned: корректный JSON
  - Сериализация события task.status_changed: корректный JSON
  - Сериализация события task.commented: корректный JSON
  - Десериализация: корректный JSON
  - Десериализация: невалидный JSON — ошибка
  - Десериализация: неизвестный event_type — ошибка

- Notification service
  - Обработка события task.assigned: создание уведомления для назначенного
  - Обработка события task.commented: уведомление исполнителю и автору задачи
  - Обработка события task.status_changed: уведомление автору задачи
  - Проверка дедлайнов: задача с дедлайном через 12 часов — уведомление
  - Проверка дедлайнов: задача с дедлайном через 48 часов — нет уведомления
  - Проверка дедлайнов: задача без дедлайна — нет уведомления
  - Не отправлять уведомление самому себе (actor == target)

- Авторизация (проверка прав доступа)
  - Владелец проекта может удалить проект
  - Участник с ролью member не может удалить проект
  - Viewer может только просматривать задачи
  - Пользователь не в проекте не имеет доступа

### Интеграционные тесты

- Полный CRUD-флоу задач
  - Зарегистрировать пользователя
  - Создать проект (автоматически создаются 4 доски)
  - Создать задачу на доске Backlog
  - Обновить задачу (изменить title и priority)
  - Переместить задачу на доску In Progress
  - Проверить, что задача на новой доске
  - Удалить задачу
  - Проверить, что задача не найдена (404)

- Назначение задачи + Kafka-уведомление
  - Зарегистрировать двух пользователей
  - Создать проект, добавить второго пользователя
  - Создать задачу и назначить на второго пользователя
  - Подождать обработки Kafka-сообщения (до 5 секунд)
  - Проверить наличие уведомления у второго пользователя

- Полнотекстовый поиск
  - Создать 5 задач с разными title и description
  - Поиск по слову из title — задача найдена
  - Поиск по слову из description — задача найдена
  - Поиск по несуществующему слову — пустой результат
  - Проверка ранжирования: совпадение в title имеет больший вес

- Аутентификация (полный флоу)
  - Регистрация нового пользователя
  - Логин — получение токенов
  - Доступ к защищённому эндпоинту с access_token
  - Обновление access_token через refresh_token
  - Повторное использование старого refresh_token — ошибка (ротация)
  - Доступ с истёкшим access_token — 401

- Конкурентные обновления задач
  - Создать задачу
  - Запустить 10 горутин, каждая обновляет description
  - Проверить, что итоговое состояние консистентно
  - Ни одно обновление не потеряно (updated_at монотонно растёт)

- Testcontainers
  - PostgreSQL: миграции применяются, данные сохраняются между запросами в рамках теста
  - Redis: кэш работает, инвалидация при обновлении
  - Kafka: продюсер публикует, консюмер читает, сообщения доставляются

- Права доступа
  - Пользователь не в проекте не видит задачи — 403
  - Viewer не может создавать задачи — 403
  - Member может создавать и редактировать задачи
  - Admin может добавлять участников

## Чекпоинты реализации

1. Инициализация проекта — структура каталогов (cmd/task-service/, cmd/notification-service/, internal/, proto/, migrations/, configs/), go.mod, Makefile, Docker Compose с PostgreSQL, Redis, Kafka (Kraft mode)
2. Protobuf-файлы — определение proto-файлов для TaskService и NotificationService, генерация Go-кода через buf
3. Схема базы данных — миграции через goose: таблицы users, projects, project_members, boards, tasks, task_labels, comments, notifications, индексы, триггер для search_vector
4. Слой domain — структуры User, Project, Board, Task, Comment, Notification, доменные ошибки, интерфейсы репозиториев
5. Аутентификация — регистрация (bcrypt), логин (JWT генерация), middleware для проверки JWT, refresh-токены с ротацией, Redis blacklist
6. Repository layer — PostgreSQL-репозитории для всех сущностей: users, projects, boards, tasks, comments, notifications
7. Task Service (service layer) — бизнес-логика CRUD задач, валидация, проверка прав доступа, фильтрация, сортировка, cursor-based пагинация
8. REST API (transport layer) — chi-роутер, обработчики для всех REST-эндпоинтов, middleware (auth, logging, request_id, recover)
9. gRPC сервер — реализация TaskService и NotificationService серверов, interceptors для логирования
10. Kafka продюсер — публикация событий при назначении задачи, смене статуса, добавлении комментария
11. Notification Service — Kafka консюмер, обработка событий, создание уведомлений в PostgreSQL
12. Полнотекстовый поиск — tsvector, триггер, GIN-индекс, эндпоинт поиска с ранжированием
13. Redis кэширование — кэш задач, инвалидация при изменениях, кэш JWT-сессий
14. Фоновый воркер дедлайнов — проверка приближающихся дедлайнов каждые 15 минут, публикация события deadline_approaching
15. Unit-тесты — тесты сервисного слоя (моки), тесты middleware, тесты фильтрации, тесты Kafka-сообщений
16. Интеграционные тесты — testcontainers (PostgreSQL, Redis, Kafka), тесты полного флоу, тесты конкурентности
17. Dockerfile — multi-stage build для обоих сервисов, docker-compose.yml для полного запуска
18. Health check — эндпоинт проверки PostgreSQL, Redis, Kafka
19. Prometheus метрики — http_requests_total, http_request_duration_seconds, grpc_requests_total, kafka_messages_produced_total, kafka_messages_consumed_total, notifications_sent_total
20. Документация — README с описанием запуска, переменных окружения, API-эндпоинтов

## Что практикуется

- Модуль 03 (основы Go) — структуры, интерфейсы, работа со строками и слайсами
- Модуль 04 (продвинутые типы) — указатели, интерфейсы репозиториев, embedding
- Модуль 05 (обработка ошибок) — доменные ошибки, wrapping, коды ошибок для API
- Модуль 06 (конкурентность) — горутины для Kafka-консюмера, фоновый воркер дедлайнов, конкурентные обновления
- Модуль 07 (контекст) — context в хендлерах, таймауты к БД/Redis/Kafka, передача user_id через контекст
- Модуль 09 (пакеты и модули) — структура multi-service проекта, internal/, shared-пакеты
- Модуль 10 (практики кодирования) — линтер, code review, naming conventions
- Модуль 11 (PostgreSQL основы) — сложные SQL-запросы, JOIN для связей, агрегации
- Модуль 12 (индексы) — составные индексы, GIN-индекс для полнотекстового поиска, EXPLAIN ANALYZE
- Модуль 13 (транзакции) — транзакции при создании проекта (проект + доски + участник), конкурентные обновления
- Модуль 14 (Docker) — Docker Compose с 5 сервисами, multi-stage build, healthcheck, depends_on
- Модуль 15 (REST API) — полноценный REST API с аутентификацией, фильтрацией, пагинацией, поиском
- Модуль 16 (gRPC) — protobuf, gRPC сервер/клиент, interceptors, межсервисное взаимодействие
- Модуль 17 (Redis) — кэширование сессий, кэш задач, инвалидация, blacklist токенов
- Модуль 18 (Kafka) — продюсер, консюмер, consumer groups, партиционирование, обработка ошибок
- Модуль 19 (тестирование) — unit-тесты, моки, testcontainers, table-driven tests, тесты конкурентности
- Модуль 20 (принципы проектирования) — SOLID, DIP через интерфейсы, SRP по слоям
- Модуль 21 (паттерны) — Repository, Factory (создание событий), Observer (Kafka notifications), Strategy (сортировка)
- Модуль 22 (архитектура) — Clean Architecture, Dependency Injection, разделение на микросервисы
- Модуль 23 (микросервисы) — два сервиса, gRPC-коммуникация, асинхронное взаимодействие через Kafka
- Модуль 24 (мониторинг) — Prometheus метрики, структурированное логирование, health checks
