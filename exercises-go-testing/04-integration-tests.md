# 04. Интеграционные тесты

## Цель
Поднимать реальные зависимости (Postgres, Redis) в тестах, использовать build tags, `docker compose` для CI.

---

## Задания

### Задание 1. Build tags

Пометь интеграционные тесты build tag-ом, чтобы они не запускались при обычном `go test ./...`.

```go
//go:build integration

// integration_test.go
package repo_test

import (
    "context"
    "testing"
    "mymodule/repo"
)

func TestUserRepo_SaveAndFind_Integration(t *testing.T) {
    db := connectTestDB(t)
    r := repo.NewUserRepo(db)

    user := repo.User{Name: "alice", Email: "alice@example.com"}
    id, err := r.Save(context.Background(), user)
    if err != nil {
        t.Fatalf("Save: %v", err)
    }

    found, err := r.FindByID(context.Background(), id)
    if err != nil {
        t.Fatalf("FindByID: %v", err)
    }
    if found.Name != user.Name {
        t.Errorf("Name = %q, want %q", found.Name, user.Name)
    }
}
```

Запуск:
```bash
go test ./...                          # только unit тесты
go test -tags=integration ./...        # unit + integration
go test -tags=integration -run Integration ./...  # только integration
```

> 💡 Подсказка: build tag `//go:build integration` должен быть **первой строкой файла** (до `package`), с пустой строкой после него. До Go 1.17 использовался синтаксис `// +build integration` — теперь он устарел.

### Задание 2. Проверка окружения

Если переменная окружения не задана — пропусти тест. Это позволяет запускать CI без отдельных контейнеров в быстрых ветках.

```go
//go:build integration

package repo_test

import (
    "database/sql"
    "os"
    "testing"
    _ "github.com/lib/pq"
)

func connectTestDB(t *testing.T) *sql.DB {
    t.Helper()

    dsn := os.Getenv("DATABASE_URL")
    if dsn == "" {
        t.Skip("DATABASE_URL не задан, пропускаем интеграционный тест")
    }

    db, err := sql.Open("postgres", dsn)
    if err != nil {
        t.Fatalf("sql.Open: %v", err)
    }

    if err := db.Ping(); err != nil {
        t.Fatalf("db.Ping: %v", err)
    }

    t.Cleanup(func() { db.Close() })
    return db
}
```

Запуск локально:
```bash
DATABASE_URL="postgres://user:pass@localhost:5432/testdb?sslmode=disable" \
  go test -tags=integration ./...
```

### Задание 3. Docker testcontainers (опционально)

`testcontainers-go` автоматически поднимает Docker-контейнер на время теста — не нужен внешний docker-compose.

```go
//go:build integration

package repo_test

import (
    "context"
    "database/sql"
    "fmt"
    "testing"

    "github.com/testcontainers/testcontainers-go"
    "github.com/testcontainers/testcontainers-go/wait"
    _ "github.com/lib/pq"
)

func startPostgres(t *testing.T) *sql.DB {
    t.Helper()
    ctx := context.Background()

    req := testcontainers.ContainerRequest{
        Image:        "postgres:16-alpine",
        ExposedPorts: []string{"5432/tcp"},
        Env: map[string]string{
            "POSTGRES_DB":       "testdb",
            "POSTGRES_USER":     "user",
            "POSTGRES_PASSWORD": "password",
        },
        WaitingFor: wait.ForListeningPort("5432/tcp"),
    }

    container, err := testcontainers.GenericContainer(ctx,
        testcontainers.GenericContainerRequest{
            ContainerRequest: req,
            Started:          true,
        },
    )
    if err != nil {
        t.Fatalf("GenericContainer: %v", err)
    }
    t.Cleanup(func() { container.Terminate(ctx) })

    host, _ := container.Host(ctx)
    port, _ := container.MappedPort(ctx, "5432")

    dsn := fmt.Sprintf(
        "postgres://user:password@%s:%s/testdb?sslmode=disable",
        host, port.Port(),
    )

    db, err := sql.Open("postgres", dsn)
    if err != nil {
        t.Fatalf("sql.Open: %v", err)
    }
    t.Cleanup(func() { db.Close() })

    return db
}

func TestUserRepo_WithRealPostgres(t *testing.T) {
    db := startPostgres(t)
    // Запускаем миграции...
    // Тестируем репозиторий...
}
```

> 💡 Подсказка: контейнер поднимается ~2-5 секунд. Для ускорения CI используй `TestMain` для совместного использования одного контейнера всеми тестами пакета, а не поднимай новый на каждый тест.

### Задание 4. Изоляция — транзакция с rollback

Самый надёжный способ изолировать тесты — оборачивать каждый в транзакцию и откатывать её в конце. База остаётся чистой.

```go
//go:build integration

package repo_test

import (
    "context"
    "database/sql"
    "testing"
)

// withTestTx оборачивает тест в транзакцию, которая всегда откатывается.
// Это гарантирует изоляцию без TRUNCATE между тестами.
func withTestTx(t *testing.T, db *sql.DB, fn func(tx *sql.Tx)) {
    t.Helper()
    tx, err := db.BeginTx(context.Background(), nil)
    if err != nil {
        t.Fatalf("BeginTx: %v", err)
    }
    t.Cleanup(func() {
        if err := tx.Rollback(); err != nil && err != sql.ErrTxDone {
            t.Errorf("Rollback: %v", err)
        }
    })
    fn(tx)
}

func TestUserRepo_CreateUser(t *testing.T) {
    db := connectTestDB(t)

    withTestTx(t, db, func(tx *sql.Tx) {
        repo := NewUserRepoTx(tx) // репозиторий работает через tx
        _, err := repo.Create(context.Background(), "alice@example.com")
        if err != nil {
            t.Fatalf("Create: %v", err)
        }
        // Транзакция автоматически откатится через t.Cleanup
    })
}
```

> 💡 Подсказка: паттерн rollback работает только если репозиторий принимает `*sql.Tx` (или `db.BeginTx`). Если репозиторий работает напрямую с `*sql.DB`, используй TRUNCATE в `t.Cleanup` или уникальные схемы на тест.

### Задание 5. Изоляция через уникальную схему

Альтернатива rollback — создавать отдельную схему PostgreSQL на каждый тест:

```go
func createTestSchema(t *testing.T, db *sql.DB) string {
    t.Helper()
    schema := fmt.Sprintf("test_%d", time.Now().UnixNano())
    if _, err := db.Exec("CREATE SCHEMA " + schema); err != nil {
        t.Fatalf("CREATE SCHEMA: %v", err)
    }
    t.Cleanup(func() {
        db.Exec("DROP SCHEMA " + schema + " CASCADE")
    })
    // Применяем миграции в эту схему
    runMigrations(t, db, schema)
    return schema
}
```

### Задание 6. CI — GitHub Actions с сервисами

```yaml
# .github/workflows/integration.yml
name: Integration Tests

on: [push, pull_request]

jobs:
  integration:
    runs-on: ubuntu-latest

    services:
      postgres:
        image: postgres:16-alpine
        env:
          POSTGRES_DB: testdb
          POSTGRES_USER: user
          POSTGRES_PASSWORD: password
        ports:
          - 5432:5432
        options: >-
          --health-cmd pg_isready
          --health-interval 10s
          --health-timeout 5s
          --health-retries 5

      redis:
        image: redis:7-alpine
        ports:
          - 6379:6379
        options: >-
          --health-cmd "redis-cli ping"
          --health-interval 10s
          --health-timeout 5s
          --health-retries 5

    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-go@v5
        with:
          go-version: '1.22'

      - name: Run integration tests
        env:
          DATABASE_URL: postgres://user:password@localhost:5432/testdb?sslmode=disable
          REDIS_URL: redis://localhost:6379
        run: go test -tags=integration -race -timeout=120s ./...
```

### Задание 7. Кэширование контейнера

Компромисс скорость vs изоляция:

| Стратегия | Скорость | Изоляция | Когда использовать |
|---|---|---|---|
| Новый контейнер на каждый тест | Медленно | Полная | Редко — слишком дорого |
| Один контейнер на пакет (TestMain) | Быстро | Хорошая (с rollback) | Рекомендуется |
| Один контейнер на все тесты | Очень быстро | Требует ручной очистки | Только при большом числе тестов |

```go
// TestMain — один контейнер на весь пакет
var testDBOnce sync.Once
var sharedDB *sql.DB

func TestMain(m *testing.M) {
    // Контейнер поднимается один раз
    ctx := context.Background()
    // ... setup ...
    code := m.Run()
    // ... teardown ...
    os.Exit(code)
}
```

### Задание 8. Локальный запуск

`Makefile` для удобного запуска:

```makefile
.PHONY: test test-unit test-integration

test-unit:
	go test -race ./...

test-integration:
	docker compose -f docker-compose.test.yml up -d
	sleep 3
	DATABASE_URL="postgres://user:pass@localhost:5432/testdb?sslmode=disable" \
		go test -tags=integration -race -timeout=120s ./...
	docker compose -f docker-compose.test.yml down

test: test-unit test-integration
```

```yaml
# docker-compose.test.yml
services:
  postgres:
    image: postgres:16-alpine
    environment:
      POSTGRES_DB: testdb
      POSTGRES_USER: user
      POSTGRES_PASSWORD: pass
    ports:
      - "5432:5432"
    healthcheck:
      test: ["CMD", "pg_isready", "-U", "user"]
      interval: 5s
      retries: 5
```

### Задание 9. Граница unit/integration

| Критерий | Unit тест | Integration тест |
|---|---|---|
| Сеть | Нет | Да |
| Диск (реальный) | Нет | Иногда |
| База данных | Fake/in-memory | Реальная |
| Скорость | < 1ms | Секунды |
| Надёжность | Всегда детерминирован | Может флапать |
| Build tag | — | `integration` |

### Задание 10. Лучшие практики

- Не полагаться на порядок выполнения тестов — каждый должен подготавливать своё состояние
- Не шарить глобальное состояние — используй `t.Cleanup` для сброса
- Тесты должны быть идемпотентны — повторный запуск даёт тот же результат
- Используй таймауты: `go test -timeout=120s` — зависший тест не должен блокировать CI вечно

---

## Полезные ссылки

- [testcontainers-go — официальная документация](https://golang.testcontainers.org/)
- [GitHub Actions: services для баз данных](https://docs.github.com/en/actions/using-containerized-services/about-service-containers)
- [Go build constraints (tags)](https://pkg.go.dev/cmd/go#hdr-Build_constraints)
- [database/sql — работа с транзакциями](https://pkg.go.dev/database/sql#DB.BeginTx)
- [Go Blog: Integration testing patterns](https://peter.bourgon.org/go-in-production/#testing-and-validation)

---

## Чекпоинты готовности

- [ ] Использую build tags для медленных тестов
- [ ] Умею testcontainers или compose в CI
- [ ] Изолирую данные между тестами
- [ ] Настраиваю CI с сервисами
- [ ] Чётко разделяю unit и integration
