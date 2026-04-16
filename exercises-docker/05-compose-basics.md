# 05. Docker Compose: основы

## Цель
Описывать мультиконтейнерное приложение в `docker-compose.yml`, использовать переменные окружения и зависимости.

---

## Задания

### Задание 1. Запуск из репозитория
1. `cd exercises-docker && docker compose up -d`.
2. `docker compose ps`, `docker compose logs redis --tail 20`.

```sh
cd exercises-docker
docker compose up -d
# [+] Running 3/3
#  ✔ Network exercises-docker_default  Created
#  ✔ Container docker-lab-redis        Started
#  ✔ Container docker-lab-whoami       Started

docker compose ps
# NAME                  IMAGE           COMMAND                  STATUS          PORTS
# docker-lab-redis      redis:7-alpine  "docker-entrypoint.s…"  Up 10 seconds   6379/tcp
# docker-lab-whoami     traefik/whoami  "/whoami"                Up 10 seconds   0.0.0.0:8080->80/tcp

docker compose logs redis --tail 20
# docker-lab-redis | Ready to accept connections tcp
```

> 💡 Подсказка: `docker compose up -d` запускает сервисы в фоне. Без `-d` логи всех сервисов стримятся в терминал, и Ctrl+C останавливает стек.

### Задание 2. Полный пример: Go-приложение + PostgreSQL + Redis

Полный минимальный `docker-compose.yml` для стека Go-приложения:

```yaml
services:
  app:
    build: .                          # Dockerfile в текущей директории
    ports:
      - "8080:8080"
    environment:
      - DATABASE_URL=postgres://user:pass@db:5432/mydb?sslmode=disable
      - REDIS_URL=redis://redis:6379
    depends_on:
      db:
        condition: service_healthy    # ждём healthy-статус БД
      redis:
        condition: service_started

  db:
    image: postgres:16-alpine
    environment:
      POSTGRES_USER: user
      POSTGRES_PASSWORD: pass
      POSTGRES_DB: mydb
    volumes:
      - pgdata:/var/lib/postgresql/data
    healthcheck:
      test: ["CMD-SHELL", "pg_isready -U user -d mydb"]
      interval: 5s
      timeout: 5s
      retries: 5
      start_period: 10s

  redis:
    image: redis:7-alpine
    volumes:
      - redisdata:/data
    command: redis-server --appendonly yes

volumes:
  pgdata:
  redisdata:
```

> 💡 Подсказка: в compose все сервисы находятся в одной сети по умолчанию. `app` может обращаться к `db` как `db:5432` и к `redis` как `redis:6379` — Docker DNS резолвит имена сервисов автоматически.

### Задание 3. Переменные и .env файл
1. Создай `.env` с `REDIS_PORT=6379` и подставь в compose через `${REDIS_PORT}:6379`.

Формат `.env` файла:
```
# .env — автоматически загружается docker compose
REDIS_PORT=6379
POSTGRES_PASSWORD=mysecretpassword
APP_VERSION=1.2.3
DEBUG=false
```

Использование в `docker-compose.yml`:
```yaml
services:
  redis:
    image: redis:7-alpine
    ports:
      - "${REDIS_PORT:-6379}:6379"  # :-6379 = значение по умолчанию

  db:
    image: postgres:16
    environment:
      POSTGRES_PASSWORD: ${POSTGRES_PASSWORD}
```

```sh
# Проверить итоговую конфигурацию с подставленными переменными:
docker compose config

# Запуск с другим .env:
docker compose --env-file .env.staging up -d
```

> 💡 Подсказка: `.env` загружается автоматически. Для разных окружений используй `.env.dev`, `.env.staging`, `.env.prod` и передавай через `--env-file`. **Никогда** не коммить `.env` с секретами в git — добавь в `.gitignore`.

### Задание 4. depends_on — порядок запуска

`depends_on` без condition гарантирует только **порядок запуска** контейнеров, но не готовность сервиса.

```yaml
# Базовый depends_on — просто порядок старта:
services:
  app:
    depends_on:
      - db     # контейнер db запустится раньше app, но DB может ещё не принимать соединения!

# Надёжный depends_on с health check:
services:
  app:
    depends_on:
      db:
        condition: service_healthy    # ждать пока db не станет healthy
      redis:
        condition: service_started    # просто дождаться старта
      migration:
        condition: service_completed_successfully  # дождаться завершения job

  db:
    image: postgres:16-alpine
    healthcheck:
      test: ["CMD-SHELL", "pg_isready -U ${POSTGRES_USER}"]
      interval: 5s
      retries: 5
      start_period: 10s   # время на инициализацию БД перед первой проверкой
```

> 💡 Подсказка: даже с `condition: service_healthy` приложение должно иметь логику retry при потере соединения с БД. В Kubernetes это особенно важно — контейнеры могут перезапускаться независимо.

### Задание 5. Масштаб (Swarm vs compose)
1. `docker compose up -d --scale whoami=3` — актуально для stateless сервисов.

```sh
docker compose up -d --scale whoami=3
# [+] Running 3/3
#  ✔ Container exercises-docker-whoami-1  Started
#  ✔ Container exercises-docker-whoami-2  Started
#  ✔ Container exercises-docker-whoami-3  Started

# Запросы идут к разным контейнерам (если нет фиксированного порта):
curl http://localhost:8080
# Hostname: exercises-docker-whoami-2

curl http://localhost:8080
# Hostname: exercises-docker-whoami-1
```

**Ограничение**: если у сервиса задан конкретный host-port (`ports: - "8080:80"`), scale больше 1 реплики вызовет конфликт портов. Для масштабирования убери фиксированный порт или используй диапазон.

### Задание 6. Override файл
1. Создай `docker-compose.override.yml`, добавь публикацию порта или env.

`docker-compose.override.yml` автоматически объединяется с `docker-compose.yml`:

```yaml
# docker-compose.override.yml — локальные переопределения для разработки
services:
  app:
    build:
      context: .
      target: development        # другой stage Dockerfile
    volumes:
      - .:/app                   # hot reload исходников
    environment:
      - DEBUG=true
      - LOG_LEVEL=debug
    ports:
      - "2345:2345"              # delve debugger

  db:
    ports:
      - "5432:5432"              # открываем порт БД для локальных инструментов
```

```sh
# docker compose config покажет объединённую конфигурацию:
docker compose config | grep -A5 "ports:"
```

> 💡 Подсказка: `docker-compose.override.yml` — паттерн для разделения конфигурации: `docker-compose.yml` содержит общее (для всех окружений), override — специфичное для разработки. В CI используй `-f docker-compose.yml -f docker-compose.ci.yml`.

### Задание 7. Остановка и удаление

```sh
# Остановить сервисы (контейнеры), сохранить данные:
docker compose stop

# Запустить остановленные:
docker compose start

# Остановить и удалить контейнеры и сети (volumes остаются!):
docker compose down

# Удалить контейнеры, сети И volumes:
docker compose down -v

# Удалить также скачанные образы:
docker compose down --rmi all -v
```

| Команда              | Контейнеры | Сети | Volumes | Образы |
|----------------------|------------|------|---------|--------|
| `stop`               | остановлены| ✓    | ✓       | ✓      |
| `down`               | удалены    | удалены| ✓     | ✓      |
| `down -v`            | удалены    | удалены| удалены| ✓     |
| `down --rmi all -v`  | удалены    | удалены| удалены| удалены|

### Задание 8. Сборка из compose
1. Добавь сервис с `build: .` — `docker compose build`.

```yaml
services:
  app:
    build:
      context: .
      dockerfile: Dockerfile
      args:
        VERSION: ${APP_VERSION:-dev}
    image: myapp:latest    # тег для собранного образа
```

```sh
# Пересборка только app:
docker compose build app

# Пересборка без кэша:
docker compose build --no-cache app

# Build + запуск:
docker compose up -d --build
```

### Задание 9. Проброс переменных в приложение

```yaml
services:
  app:
    # Вариант 1: env_file — загружает все переменные из файла
    env_file:
      - .env
      - .env.local        # переопределяет .env (приоритет выше)

    # Вариант 2: environment — явное перечисление
    environment:
      - DATABASE_URL=${DATABASE_URL}   # из .env хоста
      - APP_ENV=production              # явное значение

    # Можно комбинировать: env_file грузится первым, затем environment переопределяет
```

**Когда что использовать**:
- `env_file`: много переменных, разные окружения, удобно передавать всё из файла
- `environment`: маленький набор, переменные специфичны для сервиса, нужна явность в yml

### Задание 10. Документация: минимальная инструкция

```markdown
## Запуск стека

**Требования**: Docker Desktop или Docker + Docker Compose v2

```sh
# 1. Скопируй переменные окружения
cp .env.example .env

# 2. Запусти все сервисы
docker compose up -d

# 3. Проверь статус
docker compose ps

# 4. Логи приложения
docker compose logs app -f

# 5. Остановка (данные сохраняются)
docker compose down
```
```

---

## Полезные ссылки

- [Docker Compose file reference](https://docs.docker.com/compose/compose-file/)
- [Docker Compose CLI reference](https://docs.docker.com/compose/reference/)
- [Use Compose in production](https://docs.docker.com/compose/production/)
- [Environment variables in Compose](https://docs.docker.com/compose/environment-variables/)
- [Control startup and shutdown order](https://docs.docker.com/compose/startup-order/)

---

## Чекпоинты готовности

- [ ] Пишу compose с сервисами, портами, volumes
- [ ] Использую `.env` и `docker compose config`
- [ ] Понимаю depends_on и ограничения порядка старта
- [ ] Различаю stop/down и удаление volumes
- [ ] Подключаю build-сервисы
