# Модуль 16: gRPC и Protocol Buffers

---

## 16.1. Основы RPC

### Что нужно изучить

- **Что такое RPC** — Remote Procedure Call, технология вызова процедур (функций) на удалённом сервере так, как если бы они были локальными. Клиент вызывает метод, аргументы сериализуются, отправляются по сети, сервер выполняет процедуру и возвращает результат. Для клиента вызов выглядит как обычный вызов функции
- **Отличие RPC от REST**:
  - REST ориентирован на ресурсы (nouns): `/users/123`. RPC — на действия (verbs): `GetUser(123)`
  - REST использует HTTP-методы для семантики (GET, POST, PUT, DELETE). RPC — имена методов
  - REST обычно использует JSON поверх HTTP/1.1. gRPC — Protocol Buffers поверх HTTP/2
  - REST — текстовый протокол (JSON), легко отлаживать в браузере. gRPC — бинарный, требует специальных инструментов
  - REST — широко поддерживается браузерами и любыми HTTP-клиентами. gRPC — требует генерации клиентского кода
- **Когда использовать RPC, когда REST**:
  - REST — публичные API, взаимодействие с фронтендом (браузер), простые CRUD-операции, когда важна универсальность
  - RPC (gRPC) — межсервисное взаимодействие в микросервисах, высокопроизводительные внутренние API, стриминг данных, когда важна строгая типизация и скорость
- **Преимущества и недостатки каждого подхода**:
  - REST: + универсальность, + простота, + человекочитаемость, + кэширование HTTP. − нет строгого контракта, − overhead JSON, − нет стриминга из коробки
  - gRPC: + производительность (бинарный протокол), + строгий контракт (proto), + стриминг, + кодогенерация, + HTTP/2. − сложнее отладка, − не работает в браузере без прокси, − требует инфраструктуру для proto-файлов

### Ресурсы для подготовки

- gRPC Documentation — Introduction to gRPC (grpc.io/docs/what-is-grpc/introduction)
- Kasun Indrasiri, Danesh Kuruppu — «gRPC: Up and Running», глава 1

### Практические задания

1. Составить сравнительный список: для каждой характеристики (формат данных, транспорт, контракт, кодогенерация, стриминг, поддержка браузерами, производительность) указать, как это реализовано в REST и в gRPC
2. Для следующих сценариев определить, что лучше подходит — REST или gRPC, и обосновать:
   - Публичный API для мобильного приложения
   - Взаимодействие между микросервисами внутри кластера
   - Стриминг логов в реальном времени
   - API для третьих сторон (партнёрские интеграции)
   - Высоконагруженное взаимодействие между сервисами с миллионами запросов
3. Реализовать простой RPC-сервер на чистом Go (без gRPC): net/rpc или JSON-RPC. Создать клиент. Сравнить с REST-подходом по удобству и объёму кода

---

## 16.2. Protocol Buffers (protobuf)

### Что нужно изучить

- **Что такое Protocol Buffers** — бинарный формат сериализации данных, разработанный Google. Позволяет описывать структуры данных в `.proto` файлах, а затем генерировать код сериализации/десериализации для любого языка. Компактнее JSON в 3-10 раз, быстрее в 20-100 раз
- **Proto3 синтаксис**:
  - `message` — определение структуры данных (аналог struct в Go). Каждое поле имеет тип, имя и номер
  - Field types — скалярные типы, другие message, enum
  - `repeated` — массив/список элементов
  - `map` — ассоциативный массив: `map<string, int32> metadata = 1;`
  - `oneof` — только одно из указанных полей может быть установлено
  - `enum` — перечисление. Первое значение обязательно 0 (значение по умолчанию)
- **Нумерация полей** — каждое поле имеет уникальный номер (1, 2, 3...). Номера 1-15 занимают 1 байт в кодировке, 16-2047 — 2 байта (часто используемые поля — номера 1-15). Номера нельзя менять после релиза (breaking change). `reserved` — резервирование удалённых номеров и имён для предотвращения повторного использования
- **Скалярные типы** — `int32`, `int64` (знаковые целые), `uint32`, `uint64` (беззнаковые), `sint32`, `sint64` (эффективная кодировка отрицательных), `float`, `double` (с плавающей точкой), `bool`, `string` (UTF-8), `bytes` (произвольные байты)
- **Well-known types** — стандартные типы из `google/protobuf/`:
  - `Timestamp` — момент времени (секунды + наносекунды от epoch)
  - `Duration` — длительность
  - `Empty` — пустое сообщение (для RPC без аргументов/результата)
  - `Any` — произвольное сообщение (аналог interface{})
  - `Struct` — JSON-подобная структура
- **Импорт и пакеты** — `import "other.proto"` для использования типов из других файлов. `package myservice.v1;` — пакет для организации. `option go_package = "github.com/user/project/pkg/pb";` — путь для генерируемого Go-кода
- **Преимущества protobuf перед JSON** — бинарный формат (в 3-10 раз компактнее), быстрая сериализация (в 20-100 раз), строгая типизация (ошибки на этапе компиляции), обратная и прямая совместимость (добавление полей не ломает старые клиенты), кодогенерация для любого языка
- **protoc** — компилятор Protocol Buffers. Принимает `.proto` файлы, генерирует код на целевом языке. Установка: через пакетный менеджер или скачать с github.com/protocolbuffers/protobuf
- **protoc-gen-go** — плагин для protoc, генерирующий Go-код из `.proto` файлов: структуры Go, методы сериализации. `go install google.golang.org/protobuf/cmd/protoc-gen-go@latest`
- **protoc-gen-go-grpc** — плагин для генерации gRPC-кода: серверные интерфейсы, клиентские стабы. `go install google.golang.org/grpc/cmd/protoc-gen-go-grpc@latest`
- **buf** — современная альтернатива protoc. Преимущества: линтинг proto-файлов, обнаружение breaking changes, управление зависимостями, конфигурация через `buf.yaml`. `buf lint` — проверка стиля. `buf breaking` — обнаружение несовместимых изменений. `buf generate` — генерация кода

### Ресурсы для подготовки

- Protocol Buffers Documentation (protobuf.dev)
- Protocol Buffers Language Guide (proto3)
- buf Documentation (buf.build/docs)
- protoc-gen-go documentation

### Практические задания

1. Установить protoc, protoc-gen-go, protoc-gen-go-grpc. Проверить: `protoc --version`, `which protoc-gen-go`
2. Написать первый `.proto` файл: определить message `User` с полями: id (int64), name (string), email (string), created_at (google.protobuf.Timestamp), roles (repeated string), metadata (map<string, string>). Определить enum `UserStatus` (UNKNOWN, ACTIVE, INACTIVE, BANNED)
3. Сгенерировать Go-код: `protoc --go_out=. --go_opt=paths=source_relative user.proto`. Изучить сгенерированный код: структуры, getters, методы сериализации
4. Написать Go-программу, которая создаёт объект User, сериализует в protobuf-байты (`proto.Marshal`), затем десериализует обратно (`proto.Unmarshal`). Сравнить размер с JSON-представлением (`encoding/json`)
5. Установить buf: `go install github.com/bufbuild/buf/cmd/buf@latest`. Создать `buf.yaml` и `buf.gen.yaml`. Использовать `buf lint` для проверки proto-файла. Исправить найденные нарушения стиля
6. Добавить `reserved` номера и имена в proto-файл. Попробовать использовать зарезервированный номер — увидеть ошибку при компиляции

---

## 16.3. gRPC — основы

### Что нужно изучить

- **Что такое gRPC** — фреймворк удалённого вызова процедур, разработанный Google. Использует Protocol Buffers для сериализации и HTTP/2 для транспорта. Обеспечивает строго типизированный контракт между клиентом и сервером через `.proto` файлы. Поддерживает множество языков (Go, Java, Python, C++, и др.)
- **Архитектура** — клиент и сервер генерируют код из одного `.proto` файла. Сервер реализует интерфейс, определённый в proto. Клиент использует сгенерированный стаб (stub) для вызова методов. Вызов выглядит как обычный вызов функции, а сериализация, передача по сети и десериализация происходят прозрачно
- **HTTP/2 как транспорт** — gRPC использует HTTP/2, что даёт:
  - Мультиплексирование — несколько RPC-вызовов по одному TCP-соединению параллельно
  - Сжатие заголовков (HPACK) — уменьшение overhead
  - Бинарный фрейминг — эффективная передача данных
  - Server push — сервер может отправлять данные без запроса (используется для стриминга)
- **Определение сервиса в proto** — ключевое слово `service` описывает набор RPC-методов. Каждый метод определяется через `rpc MethodName(RequestMessage) returns (ResponseMessage)`. Пример:
  ```
  service UserService {
    rpc GetUser(GetUserRequest) returns (User);
    rpc CreateUser(CreateUserRequest) returns (User);
    rpc ListUsers(ListUsersRequest) returns (ListUsersResponse);
  }
  ```
- **Генерация кода** — из proto-файла генерируются:
  - Server interface — интерфейс Go, который нужно реализовать (`UserServiceServer`)
  - Client stub — готовый клиент (`UserServiceClient`), который можно использовать сразу
  - Request/Response structs — Go-структуры для всех message

### Ресурсы для подготовки

- gRPC Documentation — Core concepts (grpc.io/docs/what-is-grpc/core-concepts)
- gRPC Go Quick Start (grpc.io/docs/languages/go/quickstart)
- Kasun Indrasiri — «gRPC: Up and Running», главы 2-3

### Практические задания

1. Создать `.proto` файл с определением сервиса UserService: методы GetUser, CreateUser, UpdateUser, DeleteUser. Определить все message (запросы и ответы)
2. Сгенерировать Go-код для gRPC: `protoc --go_out=. --go-grpc_out=. --go_opt=paths=source_relative --go-grpc_opt=paths=source_relative service.proto`. Изучить сгенерированные файлы: `*_grpc.pb.go` (сервис) и `*.pb.go` (сообщения)
3. Реализовать gRPC-сервер: создать структуру, реализующую интерфейс `UserServiceServer`. Реализовать метод `GetUser` (вернуть захардкоженного пользователя). Запустить сервер на порту 50051
4. Реализовать gRPC-клиент: подключиться к серверу (`grpc.Dial`), создать клиент (`NewUserServiceClient`), вызвать `GetUser`. Вывести результат
5. Проверить работу через grpcurl: `grpcurl -plaintext localhost:50051 list` (список сервисов), `grpcurl -plaintext -d '{"id": 1}' localhost:50051 userservice.v1.UserService/GetUser`

---

## 16.4. Режимы передачи данных

### Что нужно изучить

- **Unary RPC** — классический режим запрос-ответ. Клиент отправляет один запрос, сервер возвращает один ответ. Аналогичен обычному HTTP-запросу. Определение: `rpc GetUser(GetUserRequest) returns (User);`
- **Server streaming** — клиент отправляет один запрос, сервер возвращает поток (stream) ответов. Клиент читает поток до его завершения. Определение: `rpc ListUsers(ListUsersRequest) returns (stream User);`. Используется для: получение большого списка данных порциями, real-time обновления, push-уведомления
- **Client streaming** — клиент отправляет поток запросов, сервер возвращает один ответ после получения всех данных. Определение: `rpc UploadUsers(stream User) returns (UploadResponse);`. Используется для: загрузка файлов, batch-операции, отправка метрик/логов
- **Bidirectional streaming** — клиент и сервер одновременно обмениваются потоками сообщений. Определение: `rpc Chat(stream ChatMessage) returns (stream ChatMessage);`. Используется для: чаты, real-time приложения, интерактивные сессии
- **Когда использовать каждый режим**:
  - Unary — простые CRUD-операции, запрос одного ресурса
  - Server streaming — подписка на обновления, получение больших наборов данных
  - Client streaming — загрузка данных, агрегация на сервере
  - Bidirectional — чат, gaming, collaborative editing

### Ресурсы для подготовки

- gRPC Documentation — Core concepts: RPC life cycle
- Kasun Indrasiri — «gRPC: Up and Running», глава 3

### Практические задания

1. Реализовать Unary RPC: метод `GetUser` — клиент отправляет ID, сервер возвращает пользователя. Полностью рабочий клиент и сервер
2. Реализовать Server streaming: метод `ListUsers` — клиент отправляет фильтр, сервер возвращает поток пользователей (отправляет по одному с задержкой). Клиент читает поток в цикле: `for { user, err := stream.Recv(); ... }`
3. Реализовать Client streaming: метод `UploadUsers` — клиент отправляет поток пользователей, сервер считает их и возвращает количество принятых. Клиент: `stream.Send(user)`, в конце `stream.CloseAndRecv()`
4. Реализовать Bidirectional streaming: метод `Chat` — клиент и сервер обмениваются сообщениями. Сервер эхо-ответом возвращает сообщение с модификацией. Клиент отправляет и принимает в отдельных горутинах
5. Написать интеграционные тесты для каждого типа RPC, используя `bufconn` (in-memory соединение без реального сетевого взаимодействия)

---

## 16.5. Реализация gRPC в Go

### Что нужно изучить

- **Создание .proto файла** — организация: директория `proto/` или `api/proto/`, файлы по сервисам. Импорт well-known types. Версионирование пакетов: `package userservice.v1;`
- **Генерация Go-кода** — команда protoc или buf generate. Makefile-цель для генерации. Сгенерированный код не редактируется вручную. Добавление сгенерированных файлов в git (или генерация в CI)
- **Реализация серверной части** — создание структуры, вложение `Unimplemented*Server` (для forward compatibility). Реализация методов интерфейса. Создание `grpc.NewServer()`, регистрация сервиса (`RegisterUserServiceServer`), прослушивание TCP-порта (`net.Listen`), запуск (`server.Serve`)
- **Создание клиента** — подключение: `grpc.NewClient("localhost:50051", grpc.WithTransportCredentials(insecure.NewCredentials()))`. Создание клиента сервиса: `NewUserServiceClient(conn)`. Вызов методов с контекстом и таймаутом. Закрытие соединения: `defer conn.Close()`
- **Interceptors** — аналог middleware в REST. Два типа:
  - Unary interceptor — для обычных RPC: `func(ctx, req, info, handler) (resp, error)`
  - Stream interceptor — для стриминговых RPC
  - Цепочка interceptors: `grpc.ChainUnaryInterceptor(interceptor1, interceptor2, ...)`
- **Типичные interceptors**:
  - Logging — логирование метода, длительности, ошибок
  - Auth — извлечение токена из metadata, верификация, добавление пользователя в контекст
  - Recovery — перехват panic, возврат Internal error
- **Metadata** — пары ключ-значение, передаваемые с RPC-вызовом (аналог HTTP headers). На клиенте: `metadata.NewOutgoingContext(ctx, md)`. На сервере: `metadata.FromIncomingContext(ctx)`. Используются для передачи auth-токенов, request ID, трассировки
- **Error handling** — gRPC использует собственные коды ошибок (не HTTP): OK, NotFound, InvalidArgument, PermissionDenied, Internal, Unauthenticated, и др. Создание ошибки: `status.Error(codes.NotFound, "user not found")`. Извлечение кода: `status.Code(err)`. Детали ошибок: `status.WithDetails(errInfo)`
- **Deadlines и timeouts** — gRPC использует контекст Go для таймаутов: `ctx, cancel := context.WithTimeout(ctx, 5*time.Second)`. Deadline пробрасывается от клиента к серверу. Если deadline истекает, сервер получает `context.DeadlineExceeded`. Всегда устанавливать timeout на клиенте

### Ресурсы для подготовки

- gRPC Go Tutorial (grpc.io/docs/languages/go)
- google.golang.org/grpc documentation
- gRPC Go examples (github.com/grpc/grpc-go/tree/master/examples)

### Практические задания

1. Создать полноценный gRPC-сервис с CRUD-операциями для пользователей. Proto-файл, генерация кода, реализация сервера с хранением в памяти (map + mutex). Клиент вызывает все методы
2. Добавить interceptor для логирования: логировать имя метода, длительность, код ответа. Подключить через `grpc.ChainUnaryInterceptor`
3. Реализовать auth interceptor: клиент передаёт JWT-токен через metadata, сервер верифицирует и извлекает user_id. При отсутствии или невалидности токена — `codes.Unauthenticated`
4. Реализовать обработку ошибок: разные ситуации — разные gRPC-коды. User not found → NotFound. Invalid input → InvalidArgument. DB error → Internal. Клиент обрабатывает каждый код по-своему
5. Реализовать deadlines: клиент устанавливает timeout 2 секунды. Сервер при обработке проверяет `ctx.Err()`. Добавить искусственную задержку в сервер — убедиться, что клиент получает DeadlineExceeded
6. Подключить gRPC-сервис к PostgreSQL: реализовать repository для CRUD. Использовать pgxpool. Транзакции для сложных операций

---

## 16.6. Продвинутые темы

### Что нужно изучить

- **gRPC-Gateway** — плагин, который генерирует reverse proxy, транслирующий RESTful HTTP API в gRPC. Позволяет иметь один gRPC-сервис и автоматически получить REST API для браузеров и внешних клиентов. Аннотации в proto-файле: `option (google.api.http) = { get: "/v1/users/{id}" }`. Генерация: protoc-gen-grpc-gateway
- **Reflection** — gRPC Server Reflection позволяет клиентам запрашивать информацию о сервисах в runtime (без proto-файлов). Включение: `reflection.Register(server)`. Инструменты:
  - grpcurl — CLI для gRPC (аналог curl): `grpcurl -plaintext localhost:50051 list`
  - grpcui — веб-интерфейс для gRPC (аналог Swagger UI)
- **Health checking** — стандартный протокол gRPC для проверки здоровья сервиса. Proto: `grpc.health.v1.Health`. Методы: `Check` (unary), `Watch` (streaming). Используется Kubernetes для liveness/readiness probes, балансировщиками для проверки доступности
- **Load balancing** — распределение нагрузки между экземплярами gRPC-сервиса:
  - Client-side: клиент сам выбирает сервер (round-robin, weighted). gRPC Go поддерживает встроенный resolver + balancer
  - Proxy-based: внешний балансировщик (Envoy, Nginx с gRPC-поддержкой, Kubernetes Service)
  - Service discovery: клиент получает список серверов из DNS, etcd, Consul

### Ресурсы для подготовки

- gRPC-Gateway documentation (grpc-ecosystem.github.io/grpc-gateway)
- gRPC Health Checking Protocol
- grpcurl documentation (github.com/fullstorydev/grpcurl)

### Практические задания

1. Добавить gRPC-Gateway к сервису UserService: аннотировать proto-файл HTTP-маршрутами, сгенерировать gateway-код, запустить HTTP-прокси. Протестировать: вызов через curl (`GET http://localhost:8080/v1/users/1`) проксируется в gRPC
2. Включить Server Reflection. Установить grpcurl и grpcui. Использовать grpcurl для вызова методов: `grpcurl -plaintext -d '{"id": 1}' localhost:50051 userservice.v1.UserService/GetUser`. Открыть grpcui в браузере
3. Реализовать Health checking: зарегистрировать `grpc_health_v1.HealthServer`, возвращать статус SERVING. Проверить через grpcurl: `grpcurl -plaintext localhost:50051 grpc.health.v1.Health/Check`
4. Написать docker-compose.yml: gRPC-сервер + gRPC-Gateway + PostgreSQL. Gateway проксирует REST в gRPC. Проверить оба способа доступа: REST (curl) и gRPC (grpcurl)
5. Написать интеграционный тест, который запускает gRPC-сервер и gRPC-Gateway, делает HTTP-запрос к Gateway, проверяет ответ

---

## Проект модуля: «gRPC сервис управления пользователями»

### Описание

Полноценный gRPC-сервис для управления пользователями с генерацией кода из proto-файлов, поддержкой стриминга и REST-доступом через gRPC-Gateway.

### Функциональность

- CRUD-операции для пользователей через gRPC
- Server streaming для получения списка пользователей
- REST API через gRPC-Gateway для внешних клиентов
- Аутентификация и авторизация через interceptors
- CLI-клиент для вызова gRPC-методов

### Технические требования

- Proto-файлы с определением сервисов и сообщений, организованные по пакетам
- Генерация кода через buf (buf.yaml, buf.gen.yaml)
- gRPC-сервер с реализацией всех методов
- PostgreSQL для хранения данных (pgxpool)
- Unary interceptors: logging, auth (JWT через metadata), recovery
- Server streaming: метод ListUsers с фильтрацией
- gRPC-Gateway: HTTP API для всех методов
- Health checking для мониторинга
- Reflection для отладки
- Graceful shutdown для gRPC-сервера и Gateway
- Клиентское Go-приложение для вызова всех методов
- Makefile: generate (генерация кода), build, run-server, run-client, test
- Docker Compose: gRPC-сервер + Gateway + PostgreSQL

### Бизнес-применение

Межсервисное взаимодействие в микросервисной архитектуре. gRPC обеспечивает высокопроизводительную коммуникацию между сервисами, а gRPC-Gateway позволяет предоставить REST API для внешних клиентов (мобильные приложения, фронтенд) без дублирования кода.
