# 03. Моки, fakes, заглушки

## Цель
Подменять зависимости интерфейсами; осознанно выбирать ручные fakes vs codegen (mockgen); избегать over-mocking.

---

## Задания

### Задание 1. Ручной fake

Интерфейс `Clock` позволяет подменять реальное время в тестах — детерминированные результаты без зависимости от системных часов.

```go
// clock.go
package service

import "time"

// Clock — интерфейс для получения текущего времени
type Clock interface {
    Now() time.Time
}

// RealClock — реализация для production
type RealClock struct{}

func (RealClock) Now() time.Time { return time.Now() }

// Сервис зависит от Clock, а не от time.Now() напрямую
type TokenService struct {
    clock Clock
    ttl   time.Duration
}

func NewTokenService(clock Clock, ttl time.Duration) *TokenService {
    return &TokenService{clock: clock, ttl: ttl}
}

func (s *TokenService) IsExpired(issuedAt time.Time) bool {
    return s.clock.Now().After(issuedAt.Add(s.ttl))
}
```

```go
// clock_test.go
package service_test

import (
    "testing"
    "time"
    "mymodule/service"
)

// FakeClock — детерминированная заглушка для тестов
type FakeClock struct {
    current time.Time
}

func (f *FakeClock) Now() time.Time { return f.current }

func (f *FakeClock) Advance(d time.Duration) { f.current = f.current.Add(d) }

func TestTokenService_IsExpired(t *testing.T) {
    now := time.Date(2024, 1, 1, 12, 0, 0, 0, time.UTC)
    clock := &FakeClock{current: now}
    svc := service.NewTokenService(clock, 1*time.Hour)

    issuedAt := now.Add(-30 * time.Minute)
    if svc.IsExpired(issuedAt) {
        t.Error("токен должен быть валидным (выдан 30 мин назад, TTL = 1 час)")
    }

    // Перематываем время вперёд
    clock.Advance(31 * time.Minute)
    if !svc.IsExpired(issuedAt) {
        t.Error("токен должен быть просрочен через 61 мин")
    }
}
```

> 💡 Подсказка: никогда не вызывай `time.Now()` напрямую в бизнес-логике — всегда внедряй `Clock` интерфейс. Это единственный способ написать надёжные тесты для логики, зависящей от времени.

### Задание 2. Spy / mock счётчиков

`SpySender` — мок, который записывает все вызовы для последующей проверки в тесте. В отличие от fake он не имитирует поведение — он следит за тем, как его используют.

```go
// sender.go
package notify

type Sender interface {
    Send(to, subject, body string) error
}

type NotificationService struct {
    sender Sender
}

func (s *NotificationService) NotifyAll(users []string, msg string) error {
    for _, u := range users {
        if err := s.sender.Send(u, "Уведомление", msg); err != nil {
            return err
        }
    }
    return nil
}
```

```go
// sender_test.go
package notify_test

import (
    "testing"
    "mymodule/notify"
)

// SpySender — записывает все вызовы Send
type SpySender struct {
    calls []struct {
        to, subject, body string
    }
    errOnCall int // возвращать ошибку при этом номере вызова (0 = никогда)
}

func (s *SpySender) Send(to, subject, body string) error {
    s.calls = append(s.calls, struct{ to, subject, body string }{to, subject, body})
    if s.errOnCall > 0 && len(s.calls) == s.errOnCall {
        return fmt.Errorf("send failed at call %d", s.errOnCall)
    }
    return nil
}

func (s *SpySender) CallCount() int { return len(s.calls) }

func TestNotifyAll_SendsToAllUsers(t *testing.T) {
    spy := &SpySender{}
    svc := &notify.NotificationService{sender: spy}

    users := []string{"alice@example.com", "bob@example.com", "carol@example.com"}
    if err := svc.NotifyAll(users, "тест"); err != nil {
        t.Fatalf("NotifyAll: %v", err)
    }

    if spy.CallCount() != len(users) {
        t.Errorf("Send вызван %d раз, ожидалось %d", spy.CallCount(), len(users))
    }
    if spy.calls[0].to != "alice@example.com" {
        t.Errorf("первый получатель = %q, want alice@example.com", spy.calls[0].to)
    }
}
```

### Задание 3. mockgen (опционально)

Сгенерируй мок автоматически с помощью `mockgen`:

```bash
go install go.uber.org/mock/mockgen@latest

# Генерация по интерфейсу
mockgen -source=sender.go -destination=mock_sender.go -package=notify_test
```

Использование в тесте:
```go
import "go.uber.org/mock/gomock"

func TestNotifyAll_WithMockgen(t *testing.T) {
    ctrl := gomock.NewController(t)
    defer ctrl.Finish()

    mockSender := NewMockSender(ctrl)
    // Ожидаем ровно 2 вызова Send с любыми аргументами
    mockSender.EXPECT().Send(gomock.Any(), gomock.Any(), gomock.Any()).
        Return(nil).
        Times(2)

    svc := &notify.NotificationService{}
    svc.SetSender(mockSender)
    _ = svc.NotifyAll([]string{"a@b.com", "c@d.com"}, "msg")
}
```

> 💡 Подсказка: `gomock.Controller` автоматически проверяет все ожидания при завершении теста через `t.Cleanup`. Передай `t` в `gomock.NewController(t)` — тогда `ctrl.Finish()` можно не вызывать явно (вызовется через Cleanup).

### Задание 4. Не мокать всё

Для доменных тестов реальный in-memory репозиторий на `map` лучше мока — он проверяет поведение, а не вызовы:

```go
// Вместо мока репозитория — реальная in-memory реализация
type InMemoryUserRepo struct {
    users map[string]User
    mu    sync.RWMutex
}

func NewInMemoryUserRepo() *InMemoryUserRepo {
    return &InMemoryUserRepo{users: make(map[string]User)}
}

func (r *InMemoryUserRepo) Save(u User) error {
    r.mu.Lock()
    defer r.mu.Unlock()
    r.users[u.ID] = u
    return nil
}

func (r *InMemoryUserRepo) FindByID(id string) (User, error) {
    r.mu.RLock()
    defer r.mu.RUnlock()
    u, ok := r.users[id]
    if !ok {
        return User{}, ErrNotFound
    }
    return u, nil
}

// Тест использует реальный репозиторий — проверяет интеграцию
func TestUserService_CreateAndFind(t *testing.T) {
    repo := NewInMemoryUserRepo()
    svc := NewUserService(repo)

    id, err := svc.CreateUser("alice")
    if err != nil {
        t.Fatalf("CreateUser: %v", err)
    }

    user, err := svc.GetUser(id)
    if err != nil {
        t.Fatalf("GetUser: %v", err)
    }
    if user.Name != "alice" {
        t.Errorf("user.Name = %q, want alice", user.Name)
    }
}
```

### Задание 5. HTTP тест-сервер

`httptest.NewServer` поднимает реальный HTTP-сервер на случайном порту для тестирования HTTP-клиентов — без моков транспортного слоя.

```go
// client_test.go
package client_test

import (
    "encoding/json"
    "net/http"
    "net/http/httptest"
    "testing"
)

func TestHTTPClient_FetchUser(t *testing.T) {
    // Фейковый сервер
    server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
        if r.URL.Path != "/users/42" {
            http.Error(w, "not found", http.StatusNotFound)
            return
        }
        w.Header().Set("Content-Type", "application/json")
        json.NewEncoder(w).Encode(map[string]interface{}{
            "id":   42,
            "name": "Alice",
        })
    }))
    defer server.Close() // останавливаем сервер после теста

    // Тестируем клиент, направляя его на тестовый сервер
    client := NewUserClient(server.URL)
    user, err := client.FetchUser(42)
    if err != nil {
        t.Fatalf("FetchUser: %v", err)
    }
    if user.Name != "Alice" {
        t.Errorf("user.Name = %q, want Alice", user.Name)
    }
}

// Тест для проверки обработки ошибок сервера
func TestHTTPClient_ServerError(t *testing.T) {
    server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
        http.Error(w, "internal error", http.StatusInternalServerError)
    }))
    defer server.Close()

    client := NewUserClient(server.URL)
    _, err := client.FetchUser(1)
    if err == nil {
        t.Fatal("ожидали ошибку при 500 ответе")
    }
}
```

> 💡 Подсказка: `httptest.NewTLSServer` создаёт HTTPS сервер с самоподписанным сертификатом. `httptest.NewRecorder()` позволяет тестировать HTTP-хендлеры напрямую, без запуска сервера.

### Задание 6. Контекст

Проверяй, что сервис корректно обрабатывает отмену контекста:

```go
type SlowSender struct {
    delay time.Duration
}

func (s *SlowSender) Send(ctx context.Context, to, msg string) error {
    select {
    case <-time.After(s.delay):
        return nil
    case <-ctx.Done():
        return ctx.Err()
    }
}

func TestNotify_ContextCancelled(t *testing.T) {
    sender := &SlowSender{delay: 10 * time.Second}
    svc := NewNotifyService(sender)

    ctx, cancel := context.WithTimeout(context.Background(), 50*time.Millisecond)
    defer cancel()

    err := svc.Send(ctx, "user@example.com", "hello")
    if !errors.Is(err, context.DeadlineExceeded) {
        t.Errorf("got %v, want DeadlineExceeded", err)
    }
}
```

### Задание 7. Fake с последовательностью ошибок

Fake, который возвращает ошибки по заданному сценарию:

```go
type ScenarioSender struct {
    responses []error // ответы по очереди
    callIdx   int
}

func (s *ScenarioSender) Send(to, subject, body string) error {
    if s.callIdx >= len(s.responses) {
        return nil
    }
    err := s.responses[s.callIdx]
    s.callIdx++
    return err
}

func TestRetry_RetriesOnTransientError(t *testing.T) {
    sender := &ScenarioSender{
        responses: []error{
            errors.New("временная ошибка"), // первый вызов — ошибка
            nil,                             // второй вызов — успех
        },
    }

    svc := NewRetryService(sender, 3)
    err := svc.SendWithRetry("user@example.com", "test", "body")
    if err != nil {
        t.Errorf("ожидали успех после retry, got: %v", err)
    }
    if sender.callIdx != 2 {
        t.Errorf("ожидали 2 вызова, было %d", sender.callIdx)
    }
}
```

### Задание 8. Параллельность мока

Если мок используется в параллельных тестах, защити его мьютексом:

```go
type ThreadSafeSpy struct {
    mu    sync.Mutex
    calls int
}

func (s *ThreadSafeSpy) Send(to, subject, body string) error {
    s.mu.Lock()
    s.calls++
    s.mu.Unlock()
    return nil
}

func (s *ThreadSafeSpy) CallCount() int {
    s.mu.Lock()
    defer s.mu.Unlock()
    return s.calls
}
```

### Задание 9. Лучшие практики

Правило: мокать **границы** (I/O), не **доменные вычисления**.

Мокай:
- HTTP-клиенты, базы данных, файловую систему
- Внешние сервисы, очереди сообщений
- Часы (`Clock`), генераторы UUID

Не мокай:
- Доменную логику (используй реальные объекты)
- Pure functions (просто вызывай напрямую)
- Простые in-memory структуры данных

### Задание 10. Сводка: fake vs stub vs spy vs mock

| Тип | Реализует | Записывает | Проверяет | Пример в Go |
|---|---|---|---|---|
| **Fake** | Рабочую логику | Нет | Нет | `InMemoryUserRepo` |
| **Stub** | Жёстко заданные ответы | Нет | Нет | `func (s *Stub) Find(id string) User { return s.user }` |
| **Spy** | Поведение + запись вызовов | Да | В тесте | `SpySender.calls` |
| **Mock** | Ожидания + автопроверка | Да | Автоматически | `mockgen` + `EXPECT()` |

Рекомендация для Go: предпочитай **fakes** и **spies** ручной реализации — они проще, понятнее и не требуют фреймворков. `mockgen` оправдан для больших интерфейсов или строгой проверки порядка вызовов.

---

## Полезные ссылки

- [net/http/httptest — официальная документация](https://pkg.go.dev/net/http/httptest)
- [go.uber.org/mock (gomock) — генерация моков](https://github.com/uber-go/mock)
- [Go Blog: Don't just check errors, handle them gracefully](https://go.dev/blog/errors-are-values)
- [testify/mock — альтернатива gomock](https://github.com/stretchr/testify#mock-package)
- [Martin Fowler: Mocks Aren't Stubs](https://martinfowler.com/articles/mocksArentStubs.html)

---

## Чекпоинты готовности

- [ ] Пишу простые fakes без фреймворка
- [ ] Умею `httptest` для HTTP
- [ ] Знаю ограничения codegen моков
- [ ] Не мокаю лишнее в доменном слое
- [ ] Учитываю конкурентный доступ
