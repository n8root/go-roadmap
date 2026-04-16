# 02. Порождающие паттерны

## Цель
Реализовать Factory, Builder, а также осознанно отнестись к Singleton в конкурентном Go.

---

## Задания

### Задание 1. Factory Method

1. Интерфейс `Storage` и фабрика `NewStorage(kind string) (Storage, error)` — возвращает in-memory или файловую реализацию.

```go
// storage/storage.go
type Storage interface {
    Get(ctx context.Context, key string) ([]byte, error)
    Set(ctx context.Context, key string, val []byte) error
    Delete(ctx context.Context, key string) error
}

// storage/factory.go
func NewStorage(kind string, cfg Config) (Storage, error) {
    switch kind {
    case "memory":
        return newInMemoryStorage(), nil
    case "file":
        return newFileStorage(cfg.FilePath)
    case "redis":
        return newRedisStorage(cfg.RedisAddr)
    default:
        return nil, fmt.Errorf("unknown storage kind: %q", kind)
    }
}
```

> 💡 Подсказка: фабрика особенно полезна когда выбор реализации зависит от конфигурации (env, yaml). Тест подставляет `"memory"`, production использует `"redis"`.

**Антипаттерн**: `if strings.Contains(kind, "redis") { ... }` — конкретика вместо стратегии. Лучше `switch` + явные константы.

---

### Задание 2. Abstract Factory (упрощённо)

1. Пакет `telemetry`: фабрика `NewExporter(env string)` возвращает набор `Logger + Metrics` согласованных реализаций (no-op vs otel).

```go
// telemetry/exporter.go
type Exporter struct {
    Logger  *slog.Logger
    Metrics MetricsRecorder
}

func NewExporter(env string) Exporter {
    if env == "production" {
        return Exporter{
            Logger:  newOtelLogger(),
            Metrics: newPrometheusRecorder(),
        }
    }
    return Exporter{
        Logger:  slog.New(slog.NewTextHandler(io.Discard, nil)), // no-op
        Metrics: noopMetrics{},
    }
}
```

Абстрактная фабрика гарантирует согласованность «семейства» объектов: нельзя получить OTEL-метрики с no-op логгером.

---

### Задание 3. Builder / Functional Options

1. Конструктор HTTP-клиента с опциями: `NewClient(opts ...Option)` — functional options pattern (`WithTimeout`, `WithRetry`).

```go
// httpclient/client.go
type Client struct {
    baseURL    string
    timeout    time.Duration
    maxRetries int
    transport  http.RoundTripper
}

type Option func(*Client)

func WithTimeout(d time.Duration) Option {
    return func(c *Client) { c.timeout = d }
}

func WithRetry(n int) Option {
    return func(c *Client) { c.maxRetries = n }
}

func WithTransport(t http.RoundTripper) Option {
    return func(c *Client) { c.transport = t }
}

func NewClient(baseURL string, opts ...Option) *Client {
    c := &Client{
        baseURL:   baseURL,
        timeout:   30 * time.Second, // разумные дефолты
        transport: http.DefaultTransport,
    }
    for _, opt := range opts {
        opt(c)
    }
    return c
}

// Использование:
client := NewClient(
    "https://api.example.com",
    WithTimeout(5*time.Second),
    WithRetry(3),
)
```

> 💡 Подсказка: `functional options` лучше длинной структуры конфига, когда большинство полей опциональны. Каждый `WithXxx` самодокументируется и легко тестируется отдельно.

---

### Задание 4. Prototype (копирование)

1. Реализуй клонирование конфигурации `Config` с `map` — глубокое копирование vs поверхностное; напиши тест на независимость копий.

```go
type Config struct {
    DSN     string
    Options map[string]string
}

// Поверхностное копирование — ОПАСНО: обе конфигурации делят один map
func (c Config) ShallowClone() Config {
    return c // Options — та же ссылка!
}

// Глубокое копирование — независимые копии
func (c Config) Clone() Config {
    opts := make(map[string]string, len(c.Options))
    for k, v := range c.Options {
        opts[k] = v
    }
    return Config{DSN: c.DSN, Options: opts}
}

func TestConfig_Clone_IsIndependent(t *testing.T) {
    orig := Config{DSN: "postgres://...", Options: map[string]string{"pool": "5"}}
    copy := orig.Clone()
    copy.Options["pool"] = "10"
    assert.Equal(t, "5", orig.Options["pool"]) // оригинал не изменился
}
```

---

### Задание 5. Singleton

1. Объясни, почему глобальный `var db *sql.DB` часто допустим, а самодельный singleton на `sync.Once` для бизнес-сервиса — часто антипаттерн.
2. Реализуй безопасную ленивую инициализацию с `sync.Once` для дорогого клиента и покрой тестом с `-race`.

`sync.Once` — идиоматичный способ ленивой инициализации в Go:

```go
// infra/db/connection.go
var (
    dbOnce     sync.Once
    dbInstance *sql.DB
    dbErr      error
)

func GetDB(dsn string) (*sql.DB, error) {
    dbOnce.Do(func() {
        dbInstance, dbErr = sql.Open("pgx", dsn)
        if dbErr == nil {
            dbErr = dbInstance.Ping()
        }
    })
    return dbInstance, dbErr
}
```

**Почему singleton для бизнес-сервиса — антипаттерн**: скрытое глобальное состояние делает тесты зависимыми от порядка запуска, параллельные тесты влияют друг на друга, замена реализации невозможна без правки кода.

> 💡 Подсказка: `var db *sql.DB` на уровне `main.go` — приемлемо, там это явная точка инициализации. Singleton внутри пакета-библиотеки — почти всегда плохая идея.

---

### Задание 6. Object Pool

1. Используй `sync.Pool` для буферов `[]byte` в горячем пути — бенчмарк до/после.

```go
var bufPool = sync.Pool{
    New: func() any {
        buf := make([]byte, 0, 4096)
        return &buf
    },
}

func processRequest(data []byte) []byte {
    bufPtr := bufPool.Get().(*[]byte)
    buf := (*bufPtr)[:0] // сброс длины, сохранение ёмкости
    defer func() {
        *bufPtr = buf
        bufPool.Put(bufPtr)
    }()

    buf = append(buf, data...)
    // ... трансформации ...
    result := make([]byte, len(buf)) // копируем — buf вернётся в пул
    copy(result, buf)
    return result
}
```

> 💡 Подсказка: `sync.Pool` не гарантирует сохранность объектов между GC-циклами — не храни в нём состояние. Подходит только для временных буферов.

**Антипаттерн**: хранить объекты с мьютексами или закрытыми каналами в `sync.Pool` — GC может очистить пул в любой момент.

---

### Задание 7. Практика

1. Спроектируй Builder для SQL-запроса (без SQL-инъекций): `Query().Where().Limit().Build()`.

```go
type QueryBuilder struct {
    table      string
    conditions []string
    args       []any
    limit      int
}

func Query(table string) *QueryBuilder {
    return &QueryBuilder{table: table}
}

func (q *QueryBuilder) Where(cond string, args ...any) *QueryBuilder {
    q.conditions = append(q.conditions, cond)
    q.args = append(q.args, args...)
    return q
}

func (q *QueryBuilder) Limit(n int) *QueryBuilder {
    q.limit = n
    return q
}

func (q *QueryBuilder) Build() (string, []any) {
    sql := "SELECT * FROM " + q.table
    if len(q.conditions) > 0 {
        sql += " WHERE " + strings.Join(q.conditions, " AND ")
    }
    if q.limit > 0 {
        sql += fmt.Sprintf(" LIMIT %d", q.limit)
    }
    return sql, q.args
}

// Использование:
sql, args := Query("orders").
    Where("user_id = $1", userID).
    Where("status = $2", "paid").
    Limit(20).
    Build()
```

---

### Задание 8. Сравнение

1. Таблица: когда Factory, когда Builder, когда просто конструктор `New`.

| Ситуация | Паттерн |
|---|---|
| Выбор реализации по конфигу/типу | Factory |
| Много опциональных параметров | Builder / Functional Options |
| Простой объект, 1-3 обязательных поля | `NewXxx(a, b, c)` |
| Семейство связанных объектов | Abstract Factory |
| Дорогая инициализация, одна копия | Singleton + `sync.Once` |

---

### Задание 9. Ошибки конструкторов

1. Паттерн `Must*` vs `(T, error)` — когда уместен `Must`?

```go
// (T, error) — для использования в runtime, ошибка обрабатывается
func NewConfig(path string) (*Config, error) { ... }

// Must* — только для инициализации в init()/main(), паника при ошибке допустима
func MustNewConfig(path string) *Config {
    cfg, err := NewConfig(path)
    if err != nil {
        panic(err)
    }
    return cfg
}

// Правило: Must только если ошибка означает «программа не может запуститься»
var defaultCfg = MustNewConfig("config.yaml") // в тестах это сломает весь пакет!
```

> 💡 Подсказка: `Must` в глобальных переменных делает тест непригодным для параллельного запуска. Предпочитай передачу конфигурации явно.

---

### Задание 10. Сводка

1. Одним абзацем: как порождающие паттерны помогают тестируемости.

Порождающие паттерны изолируют логику создания объектов: фабрика позволяет подставить тестовую реализацию, functional options дают контроль над каждым параметром без перегрузки конструктора, `sync.Once` делает инициализацию предсказуемой. Главное правило: если тест не может создать объект без реальной инфраструктуры (БД, сеть) — создание объекта жёстко связано с конкретной реализацией, и паттерн фабрики или DI исправит это.

---

## Полезные ссылки

- [Functional Options — Dave Cheney](https://dave.cheney.net/2014/10/17/functional-options-for-friendly-apis)
- [sync.Pool — Go документация](https://pkg.go.dev/sync#Pool)
- [sync.Once — Go документация](https://pkg.go.dev/sync#Once)
- [Creational Patterns in Go — Refactoring Guru](https://refactoring.guru/design-patterns/go)
- [Go Patterns — tmrts/go-patterns](https://github.com/tmrts/go-patterns)

---

## Чекпоинты готовности

- [ ] Применяю factory и functional options
- [ ] Пишу builder там, где много опциональных полей
- [ ] Осторожен с Singleton в доменной логике
- [ ] Знаю `sync.Pool` и компромиссы
- [ ] Понимаю глубокое копирование конфигов
