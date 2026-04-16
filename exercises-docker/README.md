# Упражнения по Docker и Docker Compose

От образов и контейнеров до multi-service compose, профилей, healthcheck и отладки в production-подобных сценариях.

## Требования

- Docker Engine и Docker Compose v2 (`docker compose`).
- Linux предпочтительнее (native cgroups). На macOS/Windows — Docker Desktop.

```bash
docker --version
docker compose version
```

## Запуск примеров из репозитория

```bash
cd exercises-docker
docker compose up -d
docker compose ps
curl -s http://localhost:8080/ | head
docker exec -it docker-lab-redis redis-cli ping
docker compose logs -f
docker compose down
```

## Структура

| #  | Тема | Фокус |
|----|------|-------|
| 01 | Образы и контейнеры | `run`, слои, `commit` vs Dockerfile |
| 02 | Dockerfile | инструкции, кэш, ARG vs ENV |
| 03 | Тома и bind-mount | персистентность, права UID/GID |
| 04 | Сеть Docker | bridge, DNS имён сервисов, порты |
| 05 | Compose: сервисы и зависимости | `depends_on`, переменные, override |
| 06 | Compose: профили и масштаб | `profiles`, `deploy` (обзор), replicas |
| 07 | Multi-stage, healthcheck, user | уменьшение образа, проверки готовности |
| 08 | Отладка, логи, ресурсы | `exec`, лимиты CPU/RAM, типичные ошибки |

В каталоге — пример `docker-compose.yml` для экспериментов.

## Связь с модулями

- Сети на хосте: `../exercises-networking/`
- Паттерны в Go: `../exercises-go-patterns/`
