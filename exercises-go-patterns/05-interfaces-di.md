# 05. Интерфейсы и внедрение зависимостей

## Цель
Проектировать интерфейсы на стороне потребителя, внедрять зависимости через конструкторы, избегать service locator.

---

## Задания

### Задание 1. Интерфейсы на границе

1. Объяви интерфейс `UserStore` в пакете `app`, а не в `postgres` — зачем?

В Go интерфейс принадлежит потребителю, а не поставщику. Это ключевое отличие от Java/C#.

```go
// ПРАВИЛЬНО: интерфейс объявлен в пакете, который его использует
// app/user_service.go
package app

// UserStore определяется здесь — в пакете потребителя
type UserStore interface {
    FindByID(ctx context.Context, id uuid.UUID) (*User, error)
    Save(ctx context.Context, u *User) error
}

type UserService struct {
    store UserStore
}

// НЕПРАВИЛЬНО: интерфейс объявлен в пакете-поставщике
// postgres/user_repo.go
package postgres

// Плохо: потребитель вынужден импортировать postgres только ради интерфейса
type UserStoreInterface interface {
    FindByID(ctx context.Context, id uuid.UUID) (*User, error)
    Save(ctx context.Context, u *User) error
}

type UserRepo struct { db *sql.DB }
func (r *UserRepo) FindByID(...) { ... }
```

**Почему интерфейс у потребителя**:
- Пакет `app` не импортирует `postgres` — нет зависимости на инфраструктуру.
- Можно иметь несколько разных интерфейсов для одного типа `postgres.UserRepo`.
- При смене БД меняется только адаптер, `app` остаётся нетронутым.

> 💡 Подсказка: в Go нет ключевого слова `implements` — любой тип автоматически реализует интерфейс если у него есть нужные методы. Это называется «структурная типизация» (duck typing).

---

### Задание 2. Маленькие интерфейсы

1. Сравни `interface { DoEverything() }` vs два интерфейса по одному методу — влияние на тесты.

```go
// Антипаттерн: «толстый» интерфейс
type UserRepository interface {
    FindByID(ctx context.Context, id uuid.UUID) (*User, error)
    FindAll(ctx context.Context, filter Filter) ([]*User, error)
    Save(ctx context.Context, u *User) error
    Delete(ctx context.Context, id uuid.UUID) error
    CountByRole(ctx context.Context, role string) (int, error)
}
// Мок обязан реализовать ВСЕ 5 методов, даже если тест проверяет только FindByID

// Лучше: интерфейсы по 1-2 метода
type UserFinder interface {
    FindByID(ctx context.Context, id uuid.UUID) (*User, error)
}

type UserSaver interface {
    Save(ctx context.Context, u *User) error
}

// Сервис использует только то, что нужно
type PasswordResetService struct {
    users UserFinder // не нужны Save/Delete/Count
}

// Мок для теста тривиален:
type stubFinder struct{ user *User }
func (s *stubFinder) FindByID(_ context.Context, _ uuid.UUID) (*User, error) {
    return s.user, nil
}
```

> 💡 Подсказка: цель — «интерфейс на один метод». `io.Reader`, `io.Writer`, `fmt.Stringer` — образцы из стандартной библиотеки. Если интерфейс больше 3-4 методов — скорее всего можно разбить.

---

### Задание 3. Конструктор `NewService(deps Deps)`

1. Структура `Deps` с полями-интерфейсами или явные параметры — критерии выбора.

```go
// Вариант A: явные параметры — понятно, что нужно сервису
func NewOrderService(
    orders OrderRepository,
    payments PaymentProcessor,
    events EventPublisher,
) *OrderService {
    return &OrderService{orders: orders, payments: payments, events: events}
}

// Вариант B: структура Deps — удобно когда зависимостей много (> 4-5)
type OrderServiceDeps struct {
    Orders   OrderRepository
    Payments PaymentProcessor
    Events   EventPublisher
    Logger   *slog.Logger
    Metrics  MetricsRecorder
}

func NewOrderService(deps OrderServiceDeps) *OrderService {
    return &OrderService{deps: deps}
}

// Критерии выбора:
// - < 4 зависимостей → явные параметры (читабельнее)
// - >= 5 зависимостей → структура Deps (удобнее добавлять новые)
// - публичная библиотека → явные параметры (лучше API)
// - internal сервис → Deps (проще рефакторинг)
```

---

### Задание 4. Wire / fx (обзор)

1. Прочитай документацию `google/wire` — когда codegen DI оправдан для среднего сервиса?

`wire` генерирует код инициализации зависимостей на этапе компиляции. Пример аннотации:

```go
// wire.go (только для генерации, не выполняется в runtime)
//go:build wireinject

package main

import "github.com/google/wire"

func InitializeOrderService(dsn string) (*app.OrderService, error) {
    wire.Build(
        postgres.NewOrderRepo,    // конструктор репозитория
        stripe.NewProcessor,      // конструктор процессора платежей
        kafka.NewEventPublisher,  // конструктор паблишера
        app.NewOrderService,      // конструктор сервиса
    )
    return nil, nil // заглушка, wire заменит тело
}

// wire генерирует wire_gen.go с реальным кодом инициализации
```

**Когда `wire` оправдан**:
- Более 10-15 зависимостей, граф инициализации становится сложным.
- Нужна компиляция-время проверка корректности графа.
- Команда уже знакома с `wire`.

**Когда достаточно ручного DI**:
- Небольшой сервис с 3-7 зависимостями.
- `main.go` на 50 строк — читабельнее любого генератора.

> 💡 Подсказка: начни с ручного DI в `main.go`. Переходи на `wire`/`fx` только когда граф зависимостей реально становится сложным, а не из-за моды.

---

### Задание 5. Антипаттерн: глобалы

1. Рефакторинг: замени пакет `var db` на явную передачу `DB` в `NewHTTPHandler(db)`.

```go
// Антипаттерн: глобальная переменная
package database

var DB *sql.DB // все пакеты зависят на database.DB — скрытая связность

// Использование в handlers:
func GetUser(w http.ResponseWriter, r *http.Request) {
    row := database.DB.QueryRow(...) // тест не может подменить DB!
}

// После рефакторинга: явная передача через конструктор
type HTTPHandler struct {
    db *sql.DB
}

func NewHTTPHandler(db *sql.DB) *HTTPHandler {
    return &HTTPHandler{db: db}
}

func (h *HTTPHandler) GetUser(w http.ResponseWriter, r *http.Request) {
    row := h.db.QueryRow(...)
}

// В тесте: создаём handler с тестовой БД
func TestGetUser(t *testing.T) {
    db := setupTestDB(t) // testcontainers или sqlmock
    handler := NewHTTPHandler(db)
    // ...
}
```

---

### Задание 6. Моки

1. Сгенерируй мок интерфейса `go generate` + `mockgen` или напиши ручной fake.

```go
// Директива для генерации:
//go:generate mockgen -source=user_store.go -destination=mocks/user_store_mock.go -package=mocks

// Ручной fake (предпочтительно для простых интерфейсов):
type fakeUserStore struct {
    users  map[uuid.UUID]*User
    saveErr error
}

func newFakeUserStore() *fakeUserStore {
    return &fakeUserStore{users: make(map[uuid.UUID]*User)}
}

func (s *fakeUserStore) FindByID(_ context.Context, id uuid.UUID) (*User, error) {
    u, ok := s.users[id]
    if !ok {
        return nil, ErrNotFound
    }
    return u, nil
}

func (s *fakeUserStore) Save(_ context.Context, u *User) error {
    if s.saveErr != nil {
        return s.saveErr
    }
    s.users[u.ID] = u
    return nil
}

// Использование в тесте:
func TestUserService_Create_Success(t *testing.T) {
    store := newFakeUserStore()
    svc := NewUserService(store)

    user, err := svc.Create(context.Background(), "test@example.com")
    require.NoError(t, err)
    assert.NotEmpty(t, user.ID)
}
```

> 💡 Подсказка: ручной fake проще дебажить, чем mock-фреймворк — нет магии, нет рефлексии. Используй `mockgen` когда интерфейс большой или часто меняется.

---

### Задание 7. Тестирование

1. Интеграционный тест с реальной Postgres в Docker vs unit с моком — граница.

**Unit тест** (мок/fake): тестирует логику в изоляции. Подходит для:
- Бизнес-правил (валидация, расчёты, состояния).
- Поведения при ошибках (что происходит если Store вернул ErrNotFound?).

**Интеграционный тест** (реальная БД): тестирует интеграцию с инфраструктурой. Подходит для:
- Корректности SQL-запросов (индексы, транзакции, constraint).
- Миграций — схема совпадает с кодом.

```go
// Интеграционный тест с testcontainers:
func TestOrderRepo_Integration(t *testing.T) {
    if testing.Short() {
        t.Skip("skipping integration test")
    }
    ctx := context.Background()
    container, dsn := startPostgres(t, ctx) // testcontainers-go
    defer container.Terminate(ctx)

    repo := postgres.NewOrderRepo(openDB(t, dsn))
    order := NewTestOrder()

    require.NoError(t, repo.Save(ctx, order))
    found, err := repo.FindByID(ctx, order.ID)
    require.NoError(t, err)
    assert.Equal(t, order.ID, found.ID)
}
```

---

### Задание 8. Циклические зависимости

1. Как разорвать цикл пакетов через интерфейс в третьем пакете или перенос типов.

```
Проблема: пакет A импортирует B, пакет B импортирует A → цикл, Go не скомпилирует.

Решение 1: общий пакет с типами/интерфейсами
  domain/ (общие типы: User, Order, интерфейсы)
    ↑              ↑
  app/        postgres/
  (использует) (реализует)

Решение 2: интерфейс в третьем пакете
  ports/ (интерфейсы без реализации)
    ↑              ↑
  app/        infra/
```

```go
// Пример: разрыв цикла через пакет ports
// ports/user.go
package ports

type UserReader interface {
    FindByID(ctx context.Context, id uuid.UUID) (*domain.User, error)
}

// app/user_service.go — импортирует только ports и domain
import "myapp/ports"
type UserService struct { users ports.UserReader }

// infra/postgres/user_repo.go — импортирует только ports и domain
import "myapp/ports"
type UserRepo struct{ db *sql.DB }
// UserRepo реализует ports.UserReader неявно
```

---

### Задание 9. Практика

1. Спроектируй слой `http` → `application` → `domain` → `infrastructure` без импорта infra из domain.

```
Правило импортов (стрелки показывают направление зависимости):

  transport/http  →  application  →  domain
                                         ↑
                        infrastructure ──┘
                        (реализует интерфейсы domain)

Запрещено:
  domain → infrastructure  (иначе домен зависит на БД, Kafka и т.д.)
  application → transport   (иначе use case знает про HTTP)
```

> 💡 Подсказка: проверяй граф импортов командой `go list -f '{{.ImportPath}}: {{.Imports}}' ./...` или плагином `depguard` в golangci-lint.

---

### Задание 10. Чеклист

1. 5 признаков здорового DI в Go-проекте.

1. **Нет пакетных глобалов** с бизнес-логикой — все зависимости передаются явно.
2. **Интерфейсы объявлены у потребителя** — доменный пакет не импортирует infra.
3. **Конструктор принимает интерфейсы** — тест может подставить fake без рефлексии.
4. **`main.go` — единственное место сборки** — граф зависимостей собирается один раз.
5. **Нет циклических импортов** — проверяется `go build ./...` без ошибок.

---

## Полезные ссылки

- [google/wire — Compile-time DI](https://github.com/google/wire)
- [Go Dependency Injection без магии — статья](https://go.dev/blog/wire)
- [mockery — альтернатива mockgen](https://github.com/vektra/mockery)
- [testcontainers-go](https://github.com/testcontainers/testcontainers-go)
- [Interface segregation в Go — Dave Cheney](https://dave.cheney.net/2016/08/20/solid-go-design)

---

## Чекпоинты готовности

- [ ] Объявляю интерфейсы там, где используются
- [ ] Внедряю зависимости через конструкторы
- [ ] Избегаю глобального состояния для тестируемости
- [ ] Умею подставлять fakes/mocks
- [ ] Понимаю способы разрыва циклов импорта
