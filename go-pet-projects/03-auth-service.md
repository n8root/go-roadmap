# Пет-проект 3: Сервис аутентификации и авторизации

## Описание проекта

Централизованный сервис аутентификации и авторизации для микросервисной архитектуры. Управление пользователями, ролями и правами доступа. JWT-токены с ротацией refresh-токенов. OAuth2-интеграция с внешними провайдерами (Google, GitHub). gRPC API для верификации токенов другими внутренними сервисами.

Бизнес-ценность:

- Единая точка аутентификации для всех внутренних сервисов — любой микросервис верифицирует токены через gRPC без собственной логики
- RBAC (Role-Based Access Control) — гибкое управление доступом через роли и permissions
- Безопасное хранение паролей (bcrypt, cost 12) — защита от утечек
- Аудит-лог входов и действий — отслеживание подозрительной активности, IP, user-agent
- Интеграция с внешними OAuth2-провайдерами (Google, GitHub) — удобный вход для пользователей
- Замена платных Identity Provider решений (Auth0, Okta) собственным сервисом с полным контролем над данными
- Rate limiting и account lockout — защита от brute-force атак

## Технологический стек

- Go 1.22+
- chi — HTTP-роутер для REST API
- gRPC + protobuf — межсервисная верификация токенов и проверка прав
- pgx — драйвер PostgreSQL
- goose — миграции базы данных
- go-redis — клиент Redis (хранение сессий, blacklist токенов, rate limiting)
- golang-jwt/jwt — генерация и верификация JWT-токенов
- golang.org/x/crypto/bcrypt — хэширование паролей
- golang.org/x/oauth2 — OAuth2-клиент для внешних провайдеров
- slog — структурированное логирование
- Docker и Docker Compose — контейнеризация
- testcontainers-go — интеграционные тесты с PostgreSQL и Redis
- golangci-lint — линтер
- Makefile — автоматизация команд
- buf — управление protobuf-файлами
- prometheus/client_golang — метрики
- swaggo/swag — генерация Swagger-документации

## Функциональные требования

### REST API (внешний, для клиентов)

- POST /api/v1/auth/register — регистрация нового пользователя
  - Принимает JSON: email, password, name
  - Валидация email: формат RFC 5322, уникальность в базе
  - Валидация пароля: минимум 8 символов, минимум 1 заглавная буква, минимум 1 цифра, минимум 1 спецсимвол
  - Валидация name: 1-255 символов, непустое
  - Хэширование пароля через bcrypt с cost 12
  - Создание пользователя в PostgreSQL с is_active=true, is_email_verified=false
  - Назначение роли по умолчанию "user"
  - Генерация verification token (crypto/rand, 32 байта, hex-encoded, TTL 24 часа)
  - Публикация события user.registered (для отправки confirmation email внешним сервисом)
  - Ответ: user object без пароля (id, email, name, created_at)

- POST /api/v1/auth/login — вход по email и паролю
  - Принимает JSON: email, password
  - Проверка is_active (деактивированный аккаунт — ошибка)
  - Проверка account lockout (5 неудачных попыток за 15 минут — блокировка)
  - Проверка пароля через bcrypt.CompareHashAndPassword
  - При неудачной попытке — инкремент счётчика в Redis (login_attempts:{email}, TTL 15 минут)
  - При успехе — сброс счётчика попыток
  - Генерация access token (JWT, HS256, 15 минут, payload: user_id, email, roles, jti, token_version)
  - Генерация refresh token (JWT, HS256, 7 дней, payload: user_id, token_id)
  - Сохранение хэша refresh token в PostgreSQL и token_id в Redis (TTL 7 дней)
  - Запись в аудит-лог: action=login, IP, user-agent, успех/неудача
  - Ответ: access_token, refresh_token, token_type ("Bearer"), expires_in (900)

- POST /api/v1/auth/refresh — обновление пары токенов
  - Принимает JSON: refresh_token
  - Парсинг и валидация JWT refresh token (подпись, срок действия)
  - Проверка наличия token_id в Redis
  - Если token_id не найден — возможная replay-атака, отзыв всех refresh-токенов пользователя
  - Ротация: удаление старого token_id из Redis, пометка как revoked в PostgreSQL
  - Генерация новой пары access + refresh токенов
  - Ответ: access_token, refresh_token, token_type, expires_in

- POST /api/v1/auth/logout — выход из системы
  - Удаление refresh token из Redis, пометка как revoked в PostgreSQL
  - Добавление access token в blacklist Redis (TTL = оставшееся время жизни)
  - Запись в аудит-лог: action=logout
  - Ответ: 204 No Content

- GET /api/v1/auth/me — получение текущего пользователя (protected)
  - Ответ: id, email, name, is_email_verified, roles, created_at, updated_at

- PUT /api/v1/auth/me — обновление профиля (protected)
  - Принимает JSON: name (опционально), email (опционально)
  - При смене email: is_email_verified=false, генерация нового verification token
  - Валидация уникальности нового email
  - Запись в аудит-лог: action=profile_updated

- PUT /api/v1/auth/password — смена пароля (protected)
  - Принимает JSON: old_password, new_password
  - Проверка old_password через bcrypt, валидация new_password
  - Отзыв всех refresh-токенов пользователя (принудительный re-login)
  - Запись в аудит-лог: action=password_changed
  - Ответ: 204 No Content

- POST /api/v1/auth/forgot-password — запрос сброса пароля
  - Принимает JSON: email
  - Генерация reset token (crypto/rand, 32 байта, hex, TTL 1 час)
  - Публикация события password.reset_requested
  - Ответ всегда 200 OK (не раскрывать, существует ли email)

- POST /api/v1/auth/reset-password — сброс пароля по токену
  - Принимает JSON: token, new_password
  - Поиск валидного (неиспользованного, не истёкшего) reset token
  - Хэширование нового пароля, отзыв всех refresh-токенов
  - Запись в аудит-лог: action=password_reset
  - Ответ: 204 No Content

- POST /api/v1/auth/verify-email — подтверждение email
  - Принимает JSON: token
  - Установка is_email_verified=true, пометка токена как использованного

### OAuth2 (внешние провайдеры)

- GET /api/v1/auth/oauth/:provider — инициация OAuth2-флоу (google, github)
  - Генерация state parameter (crypto/rand), сохранение в Redis (TTL 10 минут)
  - Редирект на Authorization URL провайдера

- GET /api/v1/auth/oauth/:provider/callback — callback от провайдера
  - Проверка state parameter (одноразовое использование)
  - Обмен authorization code на access token у провайдера
  - Получение профиля пользователя (email, name)
  - Если пользователь существует — привязка OAuth-аккаунта, вход
  - Если не существует — создание пользователя (is_email_verified=true), назначение роли "user"
  - Генерация access + refresh токенов
  - Запись в аудит-лог: action=oauth_login, provider

### Управление пользователями (admin)

- GET /api/v1/users — список пользователей (только роль admin)
  - Query параметры: search (по email и name), is_active, role, page, per_page (по умолчанию 20, максимум 100)
  - Ответ: items, total, page, per_page

- GET /api/v1/users/:id — детали пользователя (только admin)
- PUT /api/v1/users/:id — обновление пользователя (только admin)
  - Деактивация: is_active=false, отзыв всех refresh-токенов
  - Запись в аудит-лог: action=user_updated

- DELETE /api/v1/users/:id — деактивация (только admin, soft delete)
  - Установка is_active=false, deleted_at=now(), отзыв refresh-токенов
  - Ответ: 204 No Content

- PUT /api/v1/users/:id/roles — назначение ролей пользователю (только admin)
  - Принимает JSON: role_ids (список ID ролей)
  - Замена текущих ролей на указанные
  - Запись в аудит-лог: action=roles_assigned, old_roles, new_roles

### Роли и права (admin)

- GET /api/v1/roles — список всех ролей
- POST /api/v1/roles — создание роли (name, description)
- PUT /api/v1/roles/:id — обновление роли (нельзя изменять системные роли admin, user)
- DELETE /api/v1/roles/:id — удаление роли (нельзя удалять системные)
- GET /api/v1/permissions — список всех permissions
- PUT /api/v1/roles/:id/permissions — назначение permissions роли (принимает permission_ids)

### gRPC API (для внутренних сервисов)

- ValidateToken(ValidateTokenRequest) returns (ValidateTokenResponse)
  - ValidateTokenRequest: access_token (string)
  - ValidateTokenResponse: valid (bool), user_id (string), email (string), roles (repeated string)
  - Проверка подписи JWT, срока действия, отсутствия в blacklist Redis
  - Без обращения к PostgreSQL — только Redis

- GetUserPermissions(GetUserPermissionsRequest) returns (GetUserPermissionsResponse)
  - GetUserPermissionsRequest: user_id (string)
  - GetUserPermissionsResponse: permissions (repeated Permission)
  - Permission: name (string), resource (string), action (string)
  - Кэширование в Redis (TTL 5 минут), инвалидация при смене ролей

- HasPermission(HasPermissionRequest) returns (HasPermissionResponse)
  - HasPermissionRequest: user_id (string), resource (string), action (string)
  - HasPermissionResponse: allowed (bool)

- GetUser(GetUserRequest) returns (GetUserResponse)
  - GetUserRequest: user_id (string)
  - GetUserResponse: id, email, name, is_active, roles

### Дополнительно

- Rate limiting: login — 5 попыток/мин на email, register — 3 запроса/мин на IP, forgot-password — 3/мин на email, общий — 100/мин на IP
- Account lockout: 5 неудачных попыток — блокировка на 15 минут, счётчик в Redis, запись в аудит-лог
- Token blacklist: access token в Redis при logout, проверка в auth middleware, token_version при смене пароля
- Аудит-лог: все auth-действия (register, login, login_failed, logout, password_changed, password_reset, oauth_login, account_locked, roles_assigned), GET /api/v1/audit-log (admin, фильтры: user_id, action, date_from, date_to)
- Health check: GET /api/v1/health — проверка PostgreSQL, Redis

## Нефункциональные требования (метрики)

- Login response time: < 200 мс (p95) — включая bcrypt
- Token refresh response time: < 50 мс (p95)
- Token validation через gRPC: < 5 мс (p99)
- HasPermission через gRPC: < 5 мс (p99)
- Пропускная способность login: 500 RPS
- Пропускная способность token validation (gRPC): 5000 RPS
- Password hashing: bcrypt cost 12
- JWT signing: HS256
- Время старта сервиса: < 5 секунд
- Потребление памяти в idle: < 80 МБ
- Размер Docker-образа: < 30 МБ (multi-stage, scratch/distroless)

## Архитектура

### Clean Architecture

- domain — сущности (User, Role, Permission, RefreshToken, AuditEntry), доменные ошибки, интерфейсы репозиториев и сервисов
- usecase — бизнес-логика: AuthService, UserService, RoleService, TokenService, AuditService
- delivery — transport layer: REST-хендлеры (chi), gRPC-хендлеры, middleware
- infrastructure — реализации репозиториев (PostgreSQL, Redis), внешние интеграции (OAuth2)

### Middleware chain (REST)

- Recovery (паника -> 500)
- Request ID (генерация уникального ID для каждого запроса)
- Logger (slog: method, path, status, duration, request_id)
- Rate limiter (Redis sliding window)
- CORS (настраиваемые origins)
- Auth (парсинг JWT, проверка blacklist, установка user в контекст)
- RBAC (проверка ролей/permissions для конкретного хендлера)
- Handler

### JWT

- Access token: короткоживущий (15 минут), содержит user_id, email, roles, jti, token_version
- Refresh token: долгоживущий (7 дней), содержит user_id, token_id
- Подпись: HS256 с секретным ключом из конфигурации
- JTI (JWT ID) — уникальный идентификатор каждого access token для blacklist

### Password policy

- Минимум 8 символов
- Минимум 1 заглавная буква (A-Z), 1 строчная (a-z), 1 цифра (0-9), 1 спецсимвол
- Проверка выполняется в domain layer (Password value object)

### Конфигурация

- Через переменные окружения
- Структура: server (http_port, grpc_port, read_timeout, write_timeout), database (dsn, max_conns, min_conns), redis (addr, password, db), jwt (secret, access_ttl, refresh_ttl), oauth (google_client_id, google_client_secret, github_client_id, github_client_secret, redirect_base_url), bcrypt (cost), rate_limit (login_rpm, register_rpm)

### Graceful shutdown

- Перехват SIGINT и SIGTERM
- Завершение HTTP-запросов (http.Server.Shutdown), gRPC (GracefulStop)
- Закрытие соединений с PostgreSQL и Redis
- Таймаут на shutdown: 15 секунд

## Схема базы данных

### Таблица users

- id — UUID PRIMARY KEY DEFAULT gen_random_uuid()
- email — VARCHAR(255) NOT NULL UNIQUE
- password_hash — VARCHAR(255) (nullable — для OAuth2-пользователей без пароля)
- name — VARCHAR(255) NOT NULL
- is_active — BOOLEAN NOT NULL DEFAULT true
- is_email_verified — BOOLEAN NOT NULL DEFAULT false
- token_version — INTEGER NOT NULL DEFAULT 0 (инкрементируется при смене пароля для инвалидации токенов)
- created_at — TIMESTAMPTZ NOT NULL DEFAULT now()
- updated_at — TIMESTAMPTZ NOT NULL DEFAULT now()
- deleted_at — TIMESTAMPTZ (nullable, soft delete)

Индексы:

- users_email_idx — уникальный индекс по email WHERE deleted_at IS NULL
- users_is_active_idx — индекс по is_active (для фильтрации в admin-панели)

### Таблица roles

- id — SERIAL PRIMARY KEY
- name — VARCHAR(100) NOT NULL UNIQUE
- description — TEXT NOT NULL DEFAULT ''
- is_system — BOOLEAN NOT NULL DEFAULT false (системные роли нельзя удалять/изменять)
- created_at — TIMESTAMPTZ NOT NULL DEFAULT now()

Начальные данные (seed): admin (системная, полный доступ), user (системная, базовый доступ)

### Таблица permissions

- id — SERIAL PRIMARY KEY
- name — VARCHAR(100) NOT NULL UNIQUE
- description — TEXT NOT NULL DEFAULT ''
- resource — VARCHAR(100) NOT NULL (например: users, roles, audit_log)
- action — VARCHAR(50) NOT NULL (например: read, create, update, delete)

Индексы:

- permissions_resource_action_idx — уникальный составной индекс по (resource, action)

Начальные данные (seed): users.read, users.create, users.update, users.delete, roles.read, roles.create, roles.update, roles.delete, permissions.read, permissions.assign, audit_log.read

### Таблица user_roles

- user_id — UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE
- role_id — INTEGER NOT NULL REFERENCES roles(id) ON DELETE CASCADE
- assigned_at — TIMESTAMPTZ NOT NULL DEFAULT now()
- PRIMARY KEY (user_id, role_id)

Индексы: user_roles_user_id_idx, user_roles_role_id_idx

### Таблица role_permissions

- role_id — INTEGER NOT NULL REFERENCES roles(id) ON DELETE CASCADE
- permission_id — INTEGER NOT NULL REFERENCES permissions(id) ON DELETE CASCADE
- PRIMARY KEY (role_id, permission_id)

Индексы: role_permissions_role_id_idx, role_permissions_permission_id_idx

### Таблица refresh_tokens

- id — UUID PRIMARY KEY DEFAULT gen_random_uuid()
- user_id — UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE
- token_hash — VARCHAR(255) NOT NULL
- expires_at — TIMESTAMPTZ NOT NULL
- created_at — TIMESTAMPTZ NOT NULL DEFAULT now()
- revoked_at — TIMESTAMPTZ (nullable, заполняется при отзыве)

Индексы:

- refresh_tokens_user_id_idx — индекс по user_id (для массового отзыва)
- refresh_tokens_token_hash_idx — уникальный индекс по token_hash
- refresh_tokens_expires_at_idx — индекс по expires_at (для очистки истёкших)

### Таблица oauth_accounts

- id — UUID PRIMARY KEY DEFAULT gen_random_uuid()
- user_id — UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE
- provider — VARCHAR(50) NOT NULL (google, github)
- provider_user_id — VARCHAR(255) NOT NULL
- email — VARCHAR(255) NOT NULL
- created_at — TIMESTAMPTZ NOT NULL DEFAULT now()

Индексы:

- oauth_accounts_provider_user_idx — уникальный составной индекс по (provider, provider_user_id)
- oauth_accounts_user_id_idx — индекс по user_id

### Таблица password_reset_tokens

- id — UUID PRIMARY KEY DEFAULT gen_random_uuid()
- user_id — UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE
- token_hash — VARCHAR(255) NOT NULL
- expires_at — TIMESTAMPTZ NOT NULL
- used_at — TIMESTAMPTZ (nullable)
- created_at — TIMESTAMPTZ NOT NULL DEFAULT now()

Индексы: password_reset_tokens_token_hash_idx (уникальный), password_reset_tokens_user_id_idx

### Таблица audit_log

- id — BIGSERIAL PRIMARY KEY
- user_id — UUID REFERENCES users(id) ON DELETE SET NULL
- action — VARCHAR(50) NOT NULL
- ip — INET
- user_agent — TEXT NOT NULL DEFAULT ''
- details — JSONB NOT NULL DEFAULT '{}'
- created_at — TIMESTAMPTZ NOT NULL DEFAULT now()

Индексы:

- audit_log_user_id_idx — индекс по user_id
- audit_log_action_idx — индекс по action
- audit_log_created_at_idx — индекс по created_at (для пагинации)
- audit_log_user_action_idx — составной индекс по (user_id, action)

## API спецификация

### POST /api/v1/auth/register

Тело запроса (JSON):

- email — строка, обязательное, валидный email
- password — строка, обязательное, минимум 8 символов
- name — строка, обязательное, 1-255 символов

Тело ответа (JSON), статус 201 Created:

- id — строка (UUID)
- email — строка
- name — строка
- created_at — строка RFC3339

Ошибки:

- 400 Bad Request — невалидные данные, слабый пароль
- 409 Conflict — email уже зарегистрирован

### POST /api/v1/auth/login

Тело запроса (JSON):

- email — строка
- password — строка

Тело ответа (JSON), статус 200 OK:

- access_token — строка (JWT, 15 минут)
- refresh_token — строка (JWT, 7 дней)
- token_type — строка ("Bearer")
- expires_in — число (900)

Ошибки:

- 401 Unauthorized — неверный email или пароль
- 423 Locked — аккаунт заблокирован
- 429 Too Many Requests — превышен rate limit

### POST /api/v1/auth/refresh

Тело запроса (JSON):

- refresh_token — строка

Тело ответа (JSON), статус 200 OK:

- access_token — строка
- refresh_token — строка (новый, ротация)
- token_type — строка ("Bearer")
- expires_in — число (900)

Ошибки:

- 401 Unauthorized — невалидный, истёкший или отозванный refresh token

### POST /api/v1/auth/logout

Заголовки: Authorization: Bearer <access_token>

Ответ: 204 No Content

### GET /api/v1/auth/me

Заголовки: Authorization: Bearer <access_token>

Тело ответа (JSON), статус 200 OK:

- id — строка (UUID)
- email — строка
- name — строка
- is_email_verified — boolean
- roles — список строк
- created_at — строка RFC3339
- updated_at — строка RFC3339

### PUT /api/v1/auth/password

Тело запроса (JSON):

- old_password — строка
- new_password — строка

Ответ: 204 No Content

Ошибки:

- 400 Bad Request — слабый пароль
- 401 Unauthorized — неверный old_password

### POST /api/v1/auth/forgot-password

Тело запроса (JSON):

- email — строка

Ответ: всегда 200 OK с message (не раскрывать существование email)

### POST /api/v1/auth/reset-password

Тело запроса (JSON):

- token — строка
- new_password — строка

Ответ: 204 No Content

Ошибки:

- 400 Bad Request — невалидный/истёкший токен, слабый пароль

### GET /api/v1/users (admin)

Параметры запроса: search, is_active, role, page, per_page

Тело ответа (JSON), статус 200 OK:

- items — список пользователей (id, email, name, is_active, is_email_verified, roles, created_at)
- total — число
- page — число
- per_page — число

### PUT /api/v1/users/:id/roles (admin)

Тело запроса (JSON):

- role_ids — список чисел

Тело ответа (JSON), статус 200 OK:

- id, email, name, roles (обновлённый список)

### gRPC API (proto)

- rpc ValidateToken(ValidateTokenRequest) returns (ValidateTokenResponse)
  - Request: access_token (string)
  - Response: valid (bool), user_id (string), email (string), roles (repeated string)

- rpc GetUserPermissions(GetUserPermissionsRequest) returns (GetUserPermissionsResponse)
  - Request: user_id (string)
  - Response: permissions (repeated Permission — name, resource, action)

- rpc HasPermission(HasPermissionRequest) returns (HasPermissionResponse)
  - Request: user_id (string), resource (string), action (string)
  - Response: allowed (bool)

- rpc GetUser(GetUserRequest) returns (GetUserResponse)
  - Request: user_id (string)
  - Response: id, email, name, is_active, roles

### Формат ошибок (единый для REST)

Тело ответа (JSON):

- error — строка, код ошибки (например "invalid_credentials", "account_locked", "email_taken", "weak_password")
- message — строка, человекочитаемое описание
- details — список строк (для ошибок валидации)

## Требования к тестам

### Unit-тесты

- Password validation (strength checker)
  - Пароль из 8+ символов со всеми категориями — проходит
  - Пароль без заглавной буквы — отклоняется
  - Пароль без цифры — отклоняется
  - Пароль без спецсимвола — отклоняется
  - Пароль короче 8 символов — отклоняется
  - Пустой пароль — отклоняется

- JWT generation and verification
  - Генерация access token с корректными claims (user_id, email, roles, jti, exp)
  - Генерация refresh token с корректными claims (user_id, token_id, exp)
  - Верификация валидного token — успех, claims извлекаются
  - Верификация истёкшего token — ошибка
  - Верификация с неверной подписью — ошибка
  - Верификация некорректного формата — ошибка

- bcrypt hashing
  - Хэширование и успешное сравнение
  - Сравнение с неверным паролем — ошибка
  - Хэш не равен оригинальному паролю
  - Два хэша одного пароля различаются (salt)

- Token rotation logic
  - Refresh: старый token_id удаляется, новый создаётся
  - Повторное использование отозванного refresh token — отзыв всех токенов пользователя
  - Refresh с истёкшим token — ошибка

- Permission checking (RBAC)
  - Пользователь с ролью admin имеет все permissions
  - Пользователь с ролью user имеет только базовые permissions
  - Пользователь с несколькими ролями получает объединение permissions
  - Пользователь без ролей не имеет permissions
  - Проверка конкретного permission: resource=users, action=delete — admin=true, user=false

- Rate limiter logic
  - Первый запрос — проходит
  - Запросы в пределах лимита — проходят
  - Запрос сверх лимита — блокируется, возвращает время ожидания
  - После истечения окна — счётчик сбрасывается
  - Разные ключи (email/IP) имеют независимые счётчики

- Account lockout
  - 4 неудачных попытки — аккаунт не заблокирован
  - 5 неудачных попыток — аккаунт заблокирован
  - Успешный логин после 3 неудачных — счётчик сбрасывается
  - Попытка логина заблокированного аккаунта — ошибка с временем разблокировки

- Auth service (с замоканным репозиторием и Redis)
  - Register: успешный сценарий — пользователь создан, роль назначена
  - Register: дубликат email — ошибка 409
  - Register: слабый пароль — ошибка 400
  - Login: успешный сценарий — токены сгенерированы, аудит записан
  - Login: неверный пароль — ошибка, счётчик инкрементирован
  - Login: деактивированный пользователь — ошибка
  - Logout: refresh token отозван, access token в blacklist
  - Change password: старые токены инвалидированы

- User service (с замоканным репозиторием)
  - Получение списка пользователей с фильтрами
  - Деактивация пользователя — soft delete, токены отозваны
  - Назначение ролей — старые роли заменяются

- Auth middleware
  - Запрос с валидным JWT — пропускает, user доступен в контексте
  - Запрос без заголовка Authorization — 401
  - Запрос с невалидным JWT — 401
  - Запрос с истёкшим JWT — 401
  - Запрос с токеном из blacklist — 401
  - Запрос с устаревшим token_version — 401

- RBAC middleware
  - Пользователь с необходимой ролью — пропускает
  - Пользователь без необходимой роли — 403
  - Пользователь с необходимым permission — пропускает
  - Пользователь без необходимого permission — 403

### Интеграционные тесты

- Полный флоу регистрации и логина
  - Зарегистрировать пользователя (POST /register)
  - Войти с теми же credentials (POST /login)
  - Запросить GET /auth/me с access token — получить профиль
  - Проверить, что пароль не возвращается в ответе

- Флоу обновления токенов
  - Залогиниться, получить токены
  - Обновить токены через POST /refresh
  - Старый refresh token невалиден (повторное использование — ошибка)
  - Новый access token работает для защищённых эндпоинтов

- Флоу логаута
  - Залогиниться, получить access и refresh токены
  - Выполнить POST /logout
  - Запрос с access token после logout — 401 (blacklist)
  - POST /refresh со старым refresh token — 401

- Флоу смены пароля
  - Залогиниться, сменить пароль через PUT /auth/password
  - Логин со старым паролем — 401
  - Логин с новым паролем — успех
  - Старые refresh-токены отозваны

- Флоу сброса пароля
  - POST /forgot-password, извлечь reset token из БД
  - POST /reset-password с токеном и новым паролем
  - Логин с новым паролем — успех
  - Повторное использование reset token — ошибка

- Account lockout
  - 5 неудачных попыток логина — 6-я с правильным паролем — 423 Locked
  - После истечения блокировки — логин успешен

- RBAC: роли и permissions
  - Создать роль "editor" с permissions [users.read, users.update]
  - Назначить роль пользователю
  - GET /users — успех (users.read)
  - DELETE /users/:id — 403 (нет users.delete)
  - Добавить permission users.delete, повторный DELETE — успех

- gRPC: верификация токена
  - Залогиниться через REST, получить access token
  - gRPC ValidateToken — valid=true, user_id и roles корректны
  - gRPC ValidateToken с невалидным token — valid=false
  - gRPC HasPermission — результат соответствует ролям

- Rate limiting
  - 5 запросов POST /login с одним email — все проходят
  - 6-й запрос — 429 Too Many Requests с заголовком Retry-After

- Конкурентные операции
  - 10 горутин POST /register с уникальным email — все успешны
  - 10 горутин POST /register с одним email — одна успешна, остальные 409
  - 10 горутин POST /refresh с одним refresh token — одна успешна

- Аудит-лог
  - register, login, change password → GET /audit-log содержит все записи
  - Фильтрация по action — корректные результаты

- Testcontainers
  - PostgreSQL: миграции, seed-данные (роли, permissions)
  - Redis: сессии, blacklist, rate limiting
  - Чистое состояние между тестами (truncate)

## Чекпоинты реализации

1. Инициализация проекта — структура каталогов (cmd/auth-service/, internal/domain/, internal/usecase/, internal/delivery/rest/, internal/delivery/grpc/, internal/infrastructure/postgres/, internal/infrastructure/redis/, proto/, migrations/, configs/), go.mod, Makefile, Docker Compose с PostgreSQL и Redis
2. Protobuf-файлы — определение proto для AuthService (ValidateToken, HasPermission, GetUserPermissions, GetUser), генерация Go-кода через buf
3. Схема БД — миграции через goose: users, roles, permissions, user_roles, role_permissions, refresh_tokens, oauth_accounts, password_reset_tokens, audit_log, индексы, seed-данные
4. Слой domain — сущности User, Role, Permission, RefreshToken, AuditEntry, OAuthAccount, доменные ошибки (ErrInvalidCredentials, ErrAccountLocked, ErrEmailTaken, ErrWeakPassword, ErrTokenExpired, ErrTokenRevoked), интерфейсы репозиториев
5. Password value object — валидация силы пароля, хэширование (bcrypt cost 12), сравнение
6. JWT service — генерация access/refresh токенов, парсинг и верификация, извлечение claims
7. Auth usecase — Register, Login (lockout, аудит), Refresh (ротация, replay detection), Logout (blacklist, revoke)
8. REST handlers + chi router — маршруты auth-эндпоинтов, middleware: recovery, request_id, logger, rate_limiter, cors, auth, rbac
9. User management — CRUD пользователей, назначение ролей, soft delete, admin-only
10. Roles и permissions — CRUD ролей, назначение permissions, защита системных ролей
11. Refresh token rotation + Redis — хранение token_id, ротация, массовый отзыв
12. Token blacklist — Redis blacklist для access-токенов, проверка в middleware, token_version
13. Rate limiting + account lockout — Redis sliding window, счётчик неудачных попыток, блокировка
14. OAuth2 — флоу для Google и GitHub, state parameter через Redis, создание/привязка пользователя
15. Password reset — forgot/reset-password флоу, одноразовый токен
16. Аудит-лог — запись всех действий, REST-эндпоинт (admin), фильтрация
17. gRPC API — ValidateToken, HasPermission, GetUserPermissions, GetUser, interceptors
18. Unit-тесты — domain layer (password, JWT, RBAC), usecase layer (моки), middleware (>80% coverage)
19. Интеграционные тесты — testcontainers (PostgreSQL + Redis), полные флоу auth, конкурентные сценарии
20. Dockerfile — multi-stage build (builder -> scratch), минимальный образ
21. Health check — проверка PostgreSQL и Redis
22. Swagger документация — swaggo/swag, аннотации хендлеров
23. Prometheus метрики — login_attempts_total (success/failure), active_sessions_gauge, token_validations_total, password_resets_total, account_lockouts_total, http_request_duration_seconds

## Что практикуется

- Модуль 03 (основы Go) — структуры, интерфейсы, работа со строками, слайсами, map
- Модуль 04 (продвинутые типы) — указатели, интерфейсы репозиториев, value objects (Password, Email), embedding
- Модуль 05 (обработка ошибок) — доменные ошибки, wrapping, sentinel errors, коды ошибок для API
- Модуль 06 (конкурентность) — конкурентные сценарии (регистрация, refresh), sync примитивы
- Модуль 07 (контекст) — context в хендлерах и gRPC, таймауты к PostgreSQL/Redis, передача user через контекст
- Модуль 09 (пакеты и модули) — структура проекта Clean Architecture, internal/, разделение по слоям
- Модуль 10 (практики кодирования) — линтер, naming conventions, code review, DI
- Модуль 11 (PostgreSQL основы) — SQL-запросы, JOIN для ролей/permissions, INSERT с проверкой уникальности
- Модуль 12 (индексы) — составные индексы, partial index (WHERE deleted_at IS NULL), EXPLAIN ANALYZE
- Модуль 13 (транзакции) — транзакция при регистрации (создание пользователя + назначение роли), транзакция при смене ролей
- Модуль 14 (Docker) — Dockerfile multi-stage build, Docker Compose с PostgreSQL и Redis, healthcheck
- Модуль 15 (REST API) — полноценный REST API с аутентификацией, RBAC, rate limiting, Swagger
- Модуль 16 (gRPC) — protobuf, gRPC сервер, interceptors, межсервисная верификация токенов
- Модуль 17 (Redis) — сессии (refresh tokens), blacklist, rate limiting (sliding window), кэш permissions
- Модуль 19 (тестирование) — unit-тесты, моки, testcontainers, table-driven tests, конкурентные тесты
- Модуль 20 (принципы проектирования) — SOLID, DIP через интерфейсы, SRP по слоям, ISP для репозиториев
- Модуль 21 (паттерны) — Repository, Factory (создание токенов), Strategy (OAuth2 providers), Decorator (middleware chain)
- Модуль 22 (архитектура) — Clean Architecture, Dependency Injection, разделение domain/usecase/delivery/infrastructure
- Модуль 24 (мониторинг) — Prometheus метрики, структурированное логирование через slog, health checks, аудит-лог
