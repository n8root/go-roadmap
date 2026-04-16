# 06. Compose: профили, масштаб, расширенные сценарии

## Цель
Использовать `profiles` для опциональных сервисов, понимать ограничения `scale` в Compose, готовить окружения dev/prod.

---

## Задания

### Задание 1. profiles — опциональные сервисы
1. Добавь в `docker-compose.yml` сервис `redis-commander` с `profiles: [tools]`.
2. `docker compose --profile tools up -d` — сервис поднялся; без профиля — нет.

Полный пример с профилем `tools` для redis-commander:

```yaml
services:
  redis:
    image: redis:7-alpine
    ports:
      - "6379:6379"
    volumes:
      - redisdata:/data
    # Сервис без профиля — запускается всегда

  redis-commander:
    image: rediscommander/redis-commander:latest
    profiles:
      - tools                   # запускается только с --profile tools
    environment:
      REDIS_HOSTS: local:redis:6379
    ports:
      - "8081:8081"
    depends_on:
      - redis

volumes:
  redisdata:
```

```sh
# Запуск только основных сервисов (без tools):
docker compose up -d
# [+] Running 1/1
#  ✔ Container project-redis-1  Started

# Запуск с GUI-инструментами:
docker compose --profile tools up -d
# [+] Running 2/2
#  ✔ Container project-redis-1            Started (already running)
#  ✔ Container project-redis-commander-1  Started

# Открыть в браузере: http://localhost:8081
```

> 💡 Подсказка: профили — это способ группировать необязательные сервисы (инструменты разработки, отладчики, тестовые утилиты), не удаляя их из compose-файла. Производственный деплой запускается без профилей.

### Задание 2. Несколько профилей

```sh
# Объединение нескольких профилей:
docker compose --profile tools --profile debug up -d

# Или через переменную окружения:
COMPOSE_PROFILES=tools,debug docker compose up -d
```

Сервис может принадлежать нескольким профилям:

```yaml
services:
  adminer:
    image: adminer
    profiles:
      - tools
      - debug           # запустится при любом из этих профилей
    ports:
      - "8082:8080"
```

### Задание 3. scale stateless
1. Для сервиса `whoami` попробуй `docker compose up -d --scale whoami=3`.

```yaml
# docker-compose.yml — сервис БЕЗ фиксированного host-порта для масштабирования:
services:
  whoami:
    image: traefik/whoami
    # НЕ указываем ports: - "8080:80"  ← нельзя масштабировать с фиксированным портом!
```

```sh
docker compose up -d --scale whoami=3
# [+] Running 3/3
#  ✔ Container project-whoami-1  Started
#  ✔ Container project-whoami-2  Started
#  ✔ Container project-whoami-3  Started

docker compose ps
# NAME               IMAGE             STATUS    PORTS
# project-whoami-1   traefik/whoami    Up        80/tcp
# project-whoami-2   traefik/whoami    Up        80/tcp
# project-whoami-3   traefik/whoami    Up        80/tcp
```

### Задание 4. Конфликт портов при scale

При попытке запустить 3 реплики с фиксированным host-портом:

```yaml
services:
  whoami:
    image: traefik/whoami
    ports:
      - "8080:80"   # ← проблема при scale > 1
```

```sh
docker compose up -d --scale whoami=3
# Error response from daemon: driver failed programming external connectivity
# on endpoint project-whoami-2:
# Bind for 0.0.0.0:8080 failed: port is already allocated.
```

**Решения**:

```yaml
# Вариант 1: диапазон портов (каждая реплика получает свой порт):
ports:
  - "8080-8082:80"   # реплика 1 → 8080, реплика 2 → 8081, реплика 3 → 8082

# Вариант 2: динамический порт (Docker назначает сам):
ports:
  - "80"             # host-порт выбирается случайно из эфемерного диапазона

# Вариант 3: использовать reverse proxy (Traefik, nginx) перед репликами
# Тогда только proxy имеет опубликованный порт, реплики — нет
```

> 💡 Подсказка: в Kubernetes нет этой проблемы — у каждого пода свой IP-адрес, а Service/LoadBalancer балансирует трафик. В Compose для аналогичного поведения нужен Traefik или nginx как точка входа.

### Задание 5. deploy в Compose spec vs Swarm

```yaml
services:
  app:
    image: myapp
    deploy:
      replicas: 3                    # работает в Docker Swarm
      resources:
        limits:
          cpus: "0.5"
          memory: 256M
        reservations:
          cpus: "0.1"
          memory: 64M
      restart_policy:
        condition: on-failure
        delay: 5s
        max_attempts: 3
```

**Ключевое различие**:
- `deploy.replicas` — в Compose v2 (без Swarm) игнорируется или используется только как документация
- `docker compose up --scale app=3` — рабочий способ масштабирования в Compose
- `docker stack deploy` + `deploy.replicas` — работает в Docker Swarm

### Задание 6. Несколько compose-файлов — паттерн prod/dev

```sh
# Базовая конфигурация + продакшн-оверрайд:
docker compose -f docker-compose.yml -f docker-compose.prod.yml up -d

# Базовая + CI-конфигурация:
docker compose -f docker-compose.yml -f docker-compose.ci.yml up -d
```

Типичная структура файлов:
```
docker-compose.yml          # общая конфигурация
docker-compose.override.yml # dev-оверрайд (загружается автоматически)
docker-compose.prod.yml     # продакшн-специфичное
docker-compose.ci.yml       # для CI/CD
```

```yaml
# docker-compose.prod.yml — продакшн-оверрайды:
services:
  app:
    image: registry.example.com/myapp:${VERSION}  # конкретный тег, не latest
    restart: always
    deploy:
      resources:
        limits:
          memory: 512M
    environment:
      - LOG_LEVEL=warn
      - DEBUG=false

  db:
    environment:
      POSTGRES_PASSWORD_FILE: /run/secrets/db_password  # Docker secrets
    secrets:
      - db_password

secrets:
  db_password:
    external: true    # управляется через Docker Swarm secrets
```

> 💡 Подсказка: `docker compose config -f docker-compose.yml -f docker-compose.prod.yml` покажет итоговый merged YAML — удобно для отладки конфигурации перед деплоем.

### Задание 7. YAML-якоря для DRY-конфигурации

```yaml
# Переиспользование блоков через YAML anchors:
x-common-env: &common-env
  LOG_LEVEL: ${LOG_LEVEL:-info}
  TZ: Europe/Moscow
  OTEL_ENDPOINT: http://otel-collector:4317

x-healthcheck: &default-healthcheck
  interval: 10s
  timeout: 5s
  retries: 3
  start_period: 15s

services:
  api:
    image: myapp/api
    environment:
      <<: *common-env          # ← импортируем общие env
      SERVICE_NAME: api

  worker:
    image: myapp/worker
    environment:
      <<: *common-env          # ← те же env для воркера
      SERVICE_NAME: worker
    healthcheck:
      test: ["CMD", "/app", "--health"]
      <<: *default-healthcheck  # ← общие параметры healthcheck
```

### Задание 8. Лимиты ресурсов

```yaml
services:
  app:
    image: myapp
    deploy:
      resources:
        limits:
          cpus: "0.5"      # максимум 50% одного CPU
          memory: 256M     # максимум 256 МБ RAM
        reservations:
          cpus: "0.1"      # гарантированный минимум CPU
          memory: 64M      # гарантированный минимум RAM
```

```sh
# Запуск с лимитами и проверка через stats:
docker compose up -d

docker stats --no-stream
# NAME           CPU %   MEM USAGE / LIMIT    MEM %   NET I/O
# project-app-1  0.12%   45.2MiB / 256MiB     17.7%   1.2kB / 800B

# Симуляция превышения памяти (OOM Kill):
docker run --rm -m 64m polinux/stress stress --vm 1 --vm-bytes 128M
# Killed   ← процесс убит OOM killer при превышении лимита
```

> 💡 Подсказка: без лимитов один «шальной» контейнер может съесть всю память хоста. В продакшне всегда задавай `limits`. `reservations` помогают планировщику (Swarm, k8s) размещать контейнеры на нодах с достаточными ресурсами.

### Задание 9. Три профиля: default, tools, stress

```yaml
services:
  app:
    image: myapp
    # Без профиля — запускается всегда

  db:
    image: postgres:16-alpine
    # Без профиля — запускается всегда

  redis-commander:
    image: rediscommander/redis-commander
    profiles: [tools]
    ports:
      - "8081:8081"

  pgadmin:
    image: dpage/pgadmin4
    profiles: [tools]
    ports:
      - "5050:80"

  k6:
    image: grafana/k6
    profiles: [stress]
    volumes:
      - ./k6:/scripts
    command: run /scripts/load-test.js
    environment:
      - TARGET_URL=http://app:8080
```

```sh
# Только основной стек:
docker compose up -d

# С инструментами разработки:
docker compose --profile tools up -d

# Нагрузочное тестирование:
docker compose --profile stress up k6
```

### Задание 10. Когда профили лучше отдельных compose-файлов

**Используй профили, когда**:
- Опциональные сервисы жёстко связаны с основным стеком (используют те же сети/volumes)
- Сервисы нужны только на локальной машине (redis-commander, adminer)
- Хочешь переключать режимы одной командой без `-f` флагов

**Используй несколько `-f` файлов, когда**:
- Конфигурации окружений (dev/staging/prod) существенно различаются
- Разные команды управляют разными файлами
- Нужна явная иерархия переопределений

---

## Полезные ссылки

- [Compose profiles](https://docs.docker.com/compose/profiles/)
- [Compose file — deploy section](https://docs.docker.com/compose/compose-file/deploy/)
- [Multiple Compose files](https://docs.docker.com/compose/multiple-compose-files/)
- [YAML anchors in Compose](https://docs.docker.com/compose/compose-file/13-merge/)
- [Traefik with Docker Compose](https://doc.traefik.io/traefik/providers/docker/)

---

## Чекпоинты готовности

- [ ] Использую `profiles` для опциональных сервисов
- [ ] Понимаю ограничения `scale` и портов
- [ ] Знаю про несколько `-f` файлов
- [ ] Могу задать лимиты CPU/RAM в compose
- [ ] Различаю compose scale и Swarm replicas
