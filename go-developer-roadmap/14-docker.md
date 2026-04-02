# Модуль 14: Docker и контейнеризация

---

## 14.1. Основы контейнеризации

### Что нужно изучить

- **Что такое контейнеризация** — технология упаковки приложения вместе со всеми его зависимостями (библиотеки, runtime, конфигурации) в изолированный контейнер. Контейнер работает одинаково на любой машине, где установлен Docker, независимо от окружения хоста
- **Отличие контейнера от виртуальной машины** — виртуальная машина эмулирует полностью отдельную ОС с собственным ядром, что требует значительных ресурсов (гигабайты RAM, десятки секунд на запуск). Контейнер использует ядро хостовой ОС, изолируя только пространства имён (namespaces) и ресурсы (cgroups). Результат: контейнеры запускаются за секунды, потребляют мегабайты, а не гигабайты, и могут работать сотнями на одной машине
- **Преимущества контейнеров**:
  - Изоляция — каждый контейнер имеет собственную файловую систему, сеть, процессы. Приложения не конфликтуют друг с другом
  - Воспроизводимость — «работает на моей машине» перестаёт быть проблемой. Контейнер содержит всё необходимое для запуска
  - Портативность — один и тот же образ запускается на dev-машине, CI/CD, staging, production
- **Docker Engine: архитектура** — три основных компонента:
  - Docker Client (CLI) — команды `docker run`, `docker build` и др. Отправляет запросы к Docker Daemon
  - Docker Daemon (dockerd) — фоновый процесс, управляющий контейнерами, образами, сетями, томами
  - Docker Registry — хранилище образов. Docker Hub — публичный registry по умолчанию. Можно использовать приватные registry

### Ресурсы для подготовки

- Docker Documentation — Get Started (docs.docker.com/get-started)
- Nigel Poulton — «Docker Deep Dive», главы 1-3
- Docker Overview (docs.docker.com/get-started/overview)

### Практические задания

1. Объяснить своими словами (в текстовом файле или README): чем контейнер отличается от виртуальной машины. Нарисовать схему архитектуры Docker Engine (client, daemon, registry) — можно в ASCII art
2. Установить Docker на Linux (если ещё не установлен). Проверить установку: `docker version`, `docker info`. Записать версию Docker Engine, ОС, storage driver
3. Запустить контейнер `hello-world`: `docker run hello-world`. Прочитать вывод и объяснить каждый шаг, который Docker выполнил (скачал образ, создал контейнер, запустил, вывел текст)
4. Запустить контейнер с Ubuntu: `docker run -it ubuntu bash`. Внутри контейнера выполнить `cat /etc/os-release`, `ps aux`, `ls /`. Сравнить с хостовой ОС. Выйти из контейнера (`exit`)

---

## 14.2. Работа с Docker

### Что нужно изучить

- **Установка Docker (Linux)** — установка через официальный репозиторий Docker. Добавление пользователя в группу docker для запуска без sudo. Запуск и включение systemd-сервиса dockerd
- **docker run** — основная команда для запуска контейнера. Если образ отсутствует локально, Docker скачивает его из registry. Флаги: `-d` (detached, в фоне), `-it` (интерактивный + TTY), `--rm` (удалить контейнер после остановки)
- **docker ps** — список запущенных контейнеров. Показывает: CONTAINER ID, IMAGE, COMMAND, CREATED, STATUS, PORTS, NAMES. `docker ps -a` — включая остановленные контейнеры
- **docker stop, start, restart** — управление жизненным циклом контейнера. `docker stop` посылает SIGTERM, ждёт 10 секунд, затем SIGKILL. `docker start` — запускает остановленный контейнер. `docker restart` — перезапуск
- **docker rm** — удаление остановленного контейнера. `docker rm -f` — принудительное удаление (включая запущенный). `docker container prune` — удаление всех остановленных контейнеров
- **docker logs** — просмотр stdout/stderr контейнера. `docker logs -f` — следить в реальном времени (аналог tail -f). `docker logs --tail 100` — последние 100 строк
- **docker exec** — выполнение команды внутри работающего контейнера. `docker exec -it container_name bash` — открыть интерактивную оболочку. Полезно для отладки
- **docker inspect** — детальная информация о контейнере в JSON: сети, тома, переменные окружения, настройки, состояние. Фильтрация: `docker inspect --format '{{.NetworkSettings.IPAddress}}' container_name`
- **Порты: -p host:container** — проброс портов из контейнера на хост. `-p 8080:80` — порт 80 контейнера доступен на порту 8080 хоста. `-p 127.0.0.1:8080:80` — только localhost. Без `-p` порты контейнера недоступны снаружи
- **Переменные окружения: -e KEY=VALUE** — передача переменных окружения в контейнер. Используется для конфигурации: пароли БД, адреса сервисов, режим работы
- **Именование контейнеров: --name** — присвоение имени контейнеру для удобства. Без `--name` Docker генерирует случайное имя. Имя можно использовать вместо CONTAINER ID во всех командах

### Ресурсы для подготовки

- Docker Documentation — Docker CLI reference (docs.docker.com/engine/reference/commandline)
- Nigel Poulton — «Docker Deep Dive», главы 4-6

### Практические задания

1. Запустить контейнер с Nginx: `docker run -d --name my-nginx -p 8080:80 nginx`. Открыть в браузере `http://localhost:8080`. Просмотреть логи: `docker logs my-nginx`. Остановить: `docker stop my-nginx`
2. Запустить контейнер с PostgreSQL: `docker run -d --name my-postgres -e POSTGRES_PASSWORD=secret -e POSTGRES_DB=testdb -p 5432:5432 postgres:16`. Подключиться через psql или pgAdmin. Создать таблицу, вставить данные. Остановить контейнер и запустить снова — убедиться, что данные пропали (без volumes)
3. Попрактиковаться с `docker exec`: войти в контейнер PostgreSQL (`docker exec -it my-postgres bash`), внутри выполнить `psql -U postgres -d testdb`, выполнить SQL-запрос
4. Использовать `docker inspect` для получения IP-адреса контейнера, его переменных окружения, состояния (running/stopped)
5. Запустить несколько контейнеров одновременно (Nginx, PostgreSQL, Redis). Просмотреть все запущенные контейнеры (`docker ps`). Остановить все, удалить все, проверить `docker ps -a`
6. Попрактиковаться с `docker container prune`, `docker image prune` — очистка неиспользуемых ресурсов

---

## 14.3. Docker Images

### Что нужно изучить

- **Что такое Docker-образ** — шаблон (template) для создания контейнеров. Образ — это read-only набор слоёв файловой системы, содержащий ОС, зависимости и приложение. Из одного образа можно создать множество контейнеров
- **docker pull** — загрузка образа из registry. `docker pull nginx` — скачивает `nginx:latest` из Docker Hub. `docker pull postgres:16-alpine` — конкретная версия и вариант
- **docker images** — список локально доступных образов. Показывает: REPOSITORY, TAG, IMAGE ID, SIZE
- **docker rmi** — удаление образа. Невозможно удалить образ, если есть контейнеры (даже остановленные), использующие его. `docker image prune` — удаление «висячих» образов (без тега)
- **Docker Hub** — публичный registry по умолчанию. Официальные образы (nginx, postgres, golang, redis) проверены и поддерживаются. Пользовательские образы: `username/image:tag`
- **Теги образов** — версионирование образов:
  - `latest` — последняя версия (не рекомендуется для production, т.к. может измениться)
  - Version tags: `postgres:16`, `golang:1.22`
  - Variant tags: `alpine` (минимальный образ на Alpine Linux, в разы меньше), `slim` (уменьшенный Debian)
  - Полный тег: `postgres:16.2-alpine3.19`
- **Слои (layers)** — образ состоит из слоёв. Каждая инструкция в Dockerfile (FROM, RUN, COPY) создаёт новый слой. Слои кэшируются и переиспользуются между образами. Это ускоряет сборку и уменьшает размер хранения. `docker history image_name` — просмотр слоёв

### Ресурсы для подготовки

- Docker Documentation — Images and layers
- Docker Hub (hub.docker.com)
- Nigel Poulton — «Docker Deep Dive», глава об образах

### Практические задания

1. Скачать несколько версий образа PostgreSQL: `docker pull postgres:16`, `docker pull postgres:16-alpine`, `docker pull postgres:15`. Сравнить размеры через `docker images`. Оценить разницу между обычным образом и alpine-вариантом
2. Просмотреть слои образа: `docker history postgres:16`. Определить, какие слои занимают больше всего места
3. Удалить все скачанные образы. Попробовать удалить образ, который используется контейнером — увидеть ошибку. Остановить и удалить контейнер, затем удалить образ
4. Найти на Docker Hub образ Go (`golang`). Сравнить варианты: `golang:1.22`, `golang:1.22-alpine`, `golang:1.22-bookworm`. Изучить описание каждого варианта

---

## 14.4. Dockerfile

### Что нужно изучить

- **FROM** — базовый образ, от которого строится новый. Каждый Dockerfile начинается с FROM. Примеры: `FROM golang:1.22-alpine`, `FROM ubuntu:22.04`, `FROM scratch` (пустой образ)
- **WORKDIR** — устанавливает рабочую директорию для последующих инструкций (RUN, CMD, COPY). Если директория не существует, она создаётся. Аналог `cd` в shell
- **COPY / ADD** — копирование файлов из контекста сборки в образ. `COPY go.mod go.sum ./` — копирует файлы в WORKDIR. `COPY . .` — копирует всё. ADD дополнительно умеет распаковывать архивы и скачивать URL, но COPY предпочтительнее для простого копирования
- **RUN** — выполнение команды при сборке образа. Каждый RUN создаёт новый слой. Рекомендуется объединять связанные команды через `&&` в один RUN для уменьшения числа слоёв
- **ENV** — установка переменных окружения, которые будут доступны как при сборке, так и при запуске контейнера
- **EXPOSE** — декларация портов, которые контейнер слушает. Не публикует порты — это документация. Реальный проброс делается через `-p` при запуске
- **CMD vs ENTRYPOINT** — CMD задаёт команду по умолчанию, которую можно переопределить при `docker run`. ENTRYPOINT задаёт основную команду, которую нельзя легко переопределить. Обычно ENTRYPOINT — исполняемый файл, CMD — аргументы по умолчанию
- **ARG** — аргументы сборки, доступные только во время `docker build`. Передаются через `--build-arg`. В отличие от ENV, не сохраняются в итоговом образе
- **Multi-stage build** — многоэтапная сборка, ключевая техника для Go:
  - Первый этап (builder): используется полный образ Go (`golang:1.22-alpine`), компилируется бинарник
  - Второй этап (runtime): используется минимальный образ (`scratch`, `distroless`, `alpine`), в него копируется только скомпилированный бинарник
  - Результат: образ размером 10-20 МБ вместо 800+ МБ
- **.dockerignore** — файл, аналогичный .gitignore. Исключает файлы из контекста сборки: `.git`, `vendor`, `*.test`, `docker-compose.yml`. Ускоряет сборку и уменьшает контекст
- **Оптимизация размера образа** — использовать alpine-варианты базовых образов, multi-stage build, объединять RUN-команды, удалять кэши пакетных менеджеров (`rm -rf /var/cache/apk/*`)
- **Порядок слоёв для кэширования** — слои кэшируются. Если слой изменился, все последующие слои пересобираются. Правило: сначала копировать файлы, которые меняются редко (go.mod, go.sum), потом выполнять `go mod download`, и только затем копировать исходный код. Это позволяет кэшировать скачанные зависимости

### Ресурсы для подготовки

- Docker Documentation — Dockerfile reference (docs.docker.com/engine/reference/builder)
- Docker Documentation — Best practices for writing Dockerfiles
- Nigel Poulton — «Docker Deep Dive», глава о Dockerfile

### Практические задания

1. Написать простой Dockerfile для Go-приложения (Hello World HTTP-сервер) без multi-stage build: FROM golang, COPY, RUN go build, CMD. Собрать образ, запустить контейнер, проверить работу. Посмотреть размер образа
2. Переписать Dockerfile с использованием multi-stage build: первый этап — сборка на `golang:1.22-alpine`, второй этап — `alpine:3.19` (или `scratch`). Сравнить размер образа с предыдущим вариантом
3. Создать .dockerignore файл. Включить: `.git`, `*.md`, `docker-compose.yml`, `tmp/`. Проверить, что эти файлы не попадают в контекст сборки
4. Оптимизировать порядок слоёв для кэширования: сначала `COPY go.mod go.sum`, потом `RUN go mod download`, потом `COPY . .`, потом `RUN go build`. Изменить исходный код и пересобрать — убедиться, что зависимости берутся из кэша
5. Использовать ARG для передачи версии при сборке: `ARG APP_VERSION=dev`, `RUN go build -ldflags "-X main.version=${APP_VERSION}"`. Собрать с `--build-arg APP_VERSION=1.0.0`
6. Собрать образ на `scratch` (пустой базовый образ). Разобраться, почему нужно добавить `CGO_ENABLED=0` при компиляции Go. Запустить контейнер и убедиться, что он работает

---

## 14.5. Docker Volumes

### Что нужно изучить

- **Что такое volumes** — механизм Docker для персистентного хранения данных. Данные внутри контейнера эфемерны: при удалении контейнера всё содержимое файловой системы теряется. Volumes сохраняют данные независимо от жизненного цикла контейнера
- **Управление volumes** — `docker volume create mydata` — создать том. `docker volume ls` — список томов. `docker volume rm mydata` — удалить. `docker volume inspect mydata` — информация (путь на хосте, драйвер)
- **Bind mounts vs named volumes**:
  - Bind mount: монтирование директории хоста в контейнер (`-v /host/path:/container/path`). Полный контроль, но зависимость от файловой системы хоста. Используется для разработки (монтирование исходного кода)
  - Named volume: управляется Docker (`-v mydata:/container/path`). Docker сам определяет место хранения. Предпочтительнее для production (БД, логи)
- **Персистентное хранение данных** — типичные сценарии:
  - Базы данных: PostgreSQL хранит данные в `/var/lib/postgresql/data` — нужен volume, чтобы данные не пропадали при пересоздании контейнера
  - Логи: вынос логов на volume для доступа с хоста
  - Конфигурации: монтирование файлов конфигурации

### Ресурсы для подготовки

- Docker Documentation — Manage data in Docker (docs.docker.com/storage)
- Docker Documentation — Volumes, Bind mounts

### Практические задания

1. Запустить PostgreSQL без volume: `docker run -d --name pg-no-vol -e POSTGRES_PASSWORD=secret postgres:16`. Создать таблицу и вставить данные. Остановить и удалить контейнер. Запустить новый — убедиться, что данные пропали
2. Запустить PostgreSQL с named volume: `docker run -d --name pg-vol -e POSTGRES_PASSWORD=secret -v pgdata:/var/lib/postgresql/data postgres:16`. Создать таблицу, вставить данные. Удалить контейнер. Запустить новый с тем же volume — данные на месте
3. Использовать bind mount для разработки: `docker run -v $(pwd):/app -w /app golang:1.22 go run main.go`. Изменить исходный код на хосте — перезапустить контейнер — увидеть изменения
4. Просмотреть информацию о volume: `docker volume inspect pgdata`. Найти физическое расположение данных на хосте. Посмотреть содержимое через `ls`
5. Очистить неиспользуемые volumes: `docker volume prune`. Убедиться, что активные volumes не удалены

---

## 14.6. Docker Network

### Что нужно изучить

- **Типы сетей**:
  - **bridge** — сеть по умолчанию. Контейнеры в bridge-сети могут общаться друг с другом по IP-адресам. В пользовательских bridge-сетях (созданных через `docker network create`) контейнеры могут обращаться друг к другу по имени (DNS-разрешение)
  - **host** — контейнер использует сетевой стек хоста напрямую. Нет изоляции сети, нет проброса портов — контейнер слушает порты хоста. Максимальная производительность сети
  - **none** — контейнер без сети. Полная сетевая изоляция
- **Управление сетями** — `docker network create mynet` — создать. `docker network ls` — список. `docker network rm mynet` — удалить. `docker network inspect mynet` — информация о сети и подключённых контейнерах
- **Связь контейнеров через сеть по имени** — в пользовательской bridge-сети контейнеры могут обращаться друг к другу по имени: `docker network create mynet && docker run -d --name db --network mynet postgres:16 && docker run --network mynet app`. Из контейнера `app` можно подключиться к `db:5432`
- **Изоляция сетей** — контейнеры в разных сетях не видят друг друга. Можно создавать отдельные сети для разных групп сервисов (frontend, backend, database)

### Ресурсы для подготовки

- Docker Documentation — Networking overview (docs.docker.com/network)
- Docker Documentation — Bridge networks

### Практические задания

1. Запустить два контейнера в дефолтной bridge-сети. Попробовать обратиться из одного к другому по имени — убедиться, что DNS-разрешение не работает в дефолтной сети
2. Создать пользовательскую сеть: `docker network create mynet`. Запустить PostgreSQL и Alpine в этой сети. Из Alpine выполнить: `docker exec -it alpine ping db` — убедиться, что DNS-разрешение по имени работает
3. Запустить Go-приложение и PostgreSQL в одной пользовательской сети. Подключиться из Go к PostgreSQL по имени контейнера (`host=db port=5432`)
4. Создать две изолированные сети. Запустить контейнеры в разных сетях. Убедиться, что контейнеры из разных сетей не могут общаться
5. Использовать `docker network inspect` для просмотра подключённых контейнеров, их IP-адресов, настроек сети

---

## 14.7. Docker Compose

### Что нужно изучить

- **Что такое Docker Compose** — инструмент для определения и запуска многоконтейнерных приложений. Вся конфигурация описывается в файле `docker-compose.yml` (или `compose.yml`). Одной командой можно запустить все сервисы, сети и тома
- **Синтаксис docker-compose.yml** — YAML-файл с описанием сервисов, сетей и томов. Версия спецификации (version: "3.8" — устарело в новых версиях Compose). Основные секции: services, volumes, networks
- **services** — каждый сервис описывает один контейнер. Параметры: `image` (образ), `build` (путь к Dockerfile), `ports` (проброс портов), `environment` (переменные), `volumes` (тома), `command` (переопределение CMD), `restart` (политика перезапуска: no, always, on-failure, unless-stopped)
- **volumes** — описание именованных томов, используемых сервисами. Создаются автоматически при `docker compose up`
- **networks** — описание пользовательских сетей. По умолчанию Docker Compose создаёт одну сеть для всех сервисов
- **depends_on** — задаёт порядок запуска сервисов. `depends_on: [db]` — сервис запустится после db. Но depends_on не ждёт готовности сервиса, только его запуска. Для ожидания готовности нужен healthcheck
- **environment / env_file** — переменные окружения: можно указать напрямую (`environment: POSTGRES_PASSWORD: secret`) или через файл (`env_file: .env`). Файл .env в директории compose-файла загружается автоматически
- **Команды Docker Compose**:
  - `docker compose up` — создать и запустить все сервисы. `-d` — в фоне. `--build` — пересобрать образы
  - `docker compose down` — остановить и удалить контейнеры, сети. `-v` — также удалить тома
  - `docker compose build` — собрать образы
  - `docker compose logs` — просмотр логов. `-f` — в реальном времени. `docker compose logs app` — логи конкретного сервиса
  - `docker compose ps` — список запущенных сервисов
  - `docker compose exec service_name command` — выполнить команду в контейнере
- **profiles** — группировка сервисов по профилям. `profiles: [debug]` — сервис запускается только при `docker compose --profile debug up`. Полезно для опциональных сервисов (мониторинг, отладочные инструменты)
- **healthcheck** — проверка готовности сервиса. Параметры: `test` (команда проверки), `interval`, `timeout`, `retries`, `start_period`. Пример для PostgreSQL: `test: ["CMD-SHELL", "pg_isready -U postgres"]`

### Ресурсы для подготовки

- Docker Compose Documentation (docs.docker.com/compose)
- Compose file reference (docs.docker.com/compose/compose-file)
- Nigel Poulton — «Docker Deep Dive», глава о Compose

### Практические задания

1. Написать `docker-compose.yml` для PostgreSQL + pgAdmin: два сервиса, общая сеть, volume для данных PostgreSQL, переменные окружения для обоих сервисов, проброс портов. Запустить `docker compose up -d`, подключиться к pgAdmin через браузер
2. Добавить healthcheck для PostgreSQL: `pg_isready -U postgres`. Настроить depends_on с условием `condition: service_healthy` для сервиса приложения. Убедиться, что приложение запускается только после готовности БД
3. Создать `.env` файл с переменными (POSTGRES_PASSWORD, POSTGRES_DB, POSTGRES_USER). Использовать `env_file` в compose. Убедиться, что переменные подставляются
4. Использовать profiles: добавить сервис pgAdmin с профилем `tools`. Запустить без профиля (pgAdmin не запустится) и с профилем `docker compose --profile tools up`
5. Попрактиковаться с командами: `docker compose logs -f`, `docker compose exec db psql -U postgres`, `docker compose down -v`, `docker compose up --build`

---

## 14.8. Docker для Go-разработчика

### Что нужно изучить

- **Оптимальный Dockerfile для Go-приложения** — multi-stage build:
  - Этап сборки: `FROM golang:1.22-alpine AS builder`, копирование `go.mod` и `go.sum`, `go mod download`, копирование исходников, `CGO_ENABLED=0 go build -o /app`
  - Этап runtime: `FROM alpine:3.19` (или `scratch`/`distroless`), копирование бинарника из builder, установка ca-certificates (для HTTPS), CMD
  - Результат: образ 10-20 МБ вместо 800+ МБ
- **docker-compose для локальной разработки** — типичная конфигурация: Go-приложение + PostgreSQL + Redis + Kafka. Все сервисы в одной сети, volumes для данных БД, env-файлы для конфигурации. Для приложения — bind mount исходного кода + hot reload
- **Горячая перезагрузка (hot reload)** — инструменты для автоматической пересборки и перезапуска Go-приложения при изменении файлов:
  - air (github.com/cosmtrek/air) — наиболее популярный, файл конфигурации `.air.toml`
  - CompileDaemon — альтернативный вариант
  - Использование в Docker: mount исходников, запуск air вместо скомпилированного бинарника
- **Запуск тестов в контейнерах** — `docker compose run --rm app go test ./...`. Запуск интеграционных тестов с реальной БД: `docker compose -f docker-compose.test.yml up --abort-on-container-exit`. Testcontainers — библиотека для Go, автоматически поднимающая Docker-контейнеры для тестов

### Ресурсы для подготовки

- Docker Documentation — Language-specific guides: Go
- Air documentation (github.com/cosmtrek/air)
- Testcontainers for Go (golang.testcontainers.org)

### Практические задания

1. Написать оптимальный multi-stage Dockerfile для Go-приложения из предыдущих модулей. Собрать образ, проверить размер. Запустить контейнер и проверить работу
2. Написать `docker-compose.yml` для разработки: Go-app (с bind mount и air для hot reload) + PostgreSQL (с volume и healthcheck) + Redis. Запустить всё, изменить код Go — убедиться, что приложение автоматически перезапустилось
3. Добавить в docker-compose.yml Kafka + ZooKeeper (или KRaft). Настроить сети: backend-сеть для Go+PostgreSQL+Redis+Kafka, отдельный проброс портов для доступа с хоста
4. Создать `docker-compose.test.yml` для запуска интеграционных тестов. Использовать `docker compose -f docker-compose.test.yml run --rm app go test -v ./...` для прогона тестов с реальной БД
5. Написать Makefile с командами: `make up` (запуск), `make down` (остановка), `make build` (сборка), `make test` (тесты в контейнере), `make logs` (логи), `make psql` (вход в psql)

---

## Проект модуля: Контейнеризация Go-приложения

### Описание

Контейнеризировать Go-приложение из предыдущих модулей. Создать полный набор Docker-конфигураций для разработки и деплоя.

### Функциональность

- Multi-stage Dockerfile для Go-приложения (минимальный образ)
- docker-compose.yml для полного окружения разработки
- Все необходимые сервисы работают в контейнерах

### Технические требования

- Multi-stage Dockerfile: этап сборки (golang:alpine) + этап runtime (alpine или scratch)
- docker-compose.yml с сервисами:
  - Go-приложение (сборка из Dockerfile)
  - PostgreSQL 16 (с volume для данных, healthcheck)
  - Redis (с volume для персистентности)
  - Kafka + ZooKeeper (или KRaft mode)
- Health checks для всех сервисов
- Named volumes для данных PostgreSQL, Redis, Kafka
- Файл `.env` для конфигурации (не коммитится в git), `.env.example` как шаблон
- .dockerignore для исключения ненужных файлов
- Makefile с командами управления: up, down, build, test, logs, psql, redis-cli
- docker-compose.dev.yml — вариант с hot reload (air) и bind mount исходников
- docker-compose.test.yml — вариант для запуска тестов

### Бизнес-применение

Стандартизация среды разработки: новый разработчик клонирует репозиторий, выполняет `make up` — и получает полностью работающее окружение за минуту. Воспроизводимый деплой: один и тот же образ используется на dev, staging и production. Единообразие инфраструктуры для команды.
