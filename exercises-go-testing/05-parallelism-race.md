# 05. Параллельность тестов и race detector

## Цель
Безопасно использовать `t.Parallel`, находить гонки с `-race`, понимать ложные ожидания в async-коде.

---

## Задания

### Задание 1. t.Parallel

`t.Parallel()` позволяет нескольким тестам выполняться одновременно в рамках одного пакета. Без него тесты идут последовательно.

```go
func TestProcessOrder(t *testing.T) {
    t.Parallel() // ← объявляем параллельность немедленно

    result := ProcessOrder(Order{ID: "1", Amount: 100})
    if result.Status != "ok" {
        t.Errorf("status = %q, want ok", result.Status)
    }
}

func TestCancelOrder(t *testing.T) {
    t.Parallel() // ← тоже параллельный

    result := CancelOrder("1")
    if result.Status != "cancelled" {
        t.Errorf("status = %q, want cancelled", result.Status)
    }
}
```

Замерь разницу во времени:
```bash
go test -v -count=1 ./...              # последовательно (нет t.Parallel)
go test -v -count=1 -parallel=4 ./...  # параллельно, до 4 горутин
```

> 💡 Подсказка: `t.Parallel()` приостанавливает текущую тест-функцию до завершения всех последовательных тестов в пакете, затем возобновляет её вместе с другими параллельными тестами. Флаг `-parallel` задаёт максимальное число одновременных тестов (по умолчанию `GOMAXPROCS`).

### Задание 2. Ловушка захвата переменной цикла

Классический баг в Go до 1.22: все closure захватывают одну переменную цикла по ссылке.

```go
// ❌ Баг: все subtests используют последнее значение tc
func TestParsePort_BAD(t *testing.T) {
    cases := []struct {
        name  string
        input string
        want  int
    }{
        {"http", "80", 80},
        {"https", "443", 443},
        {"custom", "8080", 8080},
    }

    for _, tc := range cases {
        t.Run(tc.name, func(t *testing.T) {
            t.Parallel()
            // ⚠️ tc здесь — всегда последний элемент (8080)!
            got, _ := ParsePort(tc.input)
            if got != tc.want {
                t.Errorf("ParsePort(%q) = %d, want %d", tc.input, got, tc.want)
            }
        })
    }
}

// ✅ Исправление для Go < 1.22: копируем tc в локальную переменную
func TestParsePort_OK(t *testing.T) {
    cases := []struct {
        name  string
        input string
        want  int
    }{
        {"http", "80", 80},
        {"https", "443", 443},
        {"custom", "8080", 8080},
    }

    for _, tc := range cases {
        tc := tc // ← создаём новую переменную в каждой итерации
        t.Run(tc.name, func(t *testing.T) {
            t.Parallel()
            got, _ := ParsePort(tc.input)
            if got != tc.want {
                t.Errorf("ParsePort(%q) = %d, want %d", tc.input, got, tc.want)
            }
        })
    }
}
```

> 💡 Подсказка: начиная с **Go 1.22** семантика `for` изменилась — каждая итерация создаёт новую переменную. Строка `tc := tc` больше не нужна в Go 1.22+, но оставить её не вредно.

### Задание 3. Race detector — намеренная гонка

Напиши намеренную гонку и убедись, что `-race` её обнаруживает.

```go
// counter.go
package counter

// UnsafeCounter — намеренно небезопасный счётчик (только для демонстрации)
type UnsafeCounter struct {
    value int // ← нет защиты!
}

func (c *UnsafeCounter) Inc() { c.value++ }
func (c *UnsafeCounter) Get() int { return c.value }
```

```go
// counter_test.go
package counter_test

import (
    "sync"
    "testing"
)

// TestUnsafeCounter_RaceDemo — этот тест НАМЕРЕННО падает с -race
func TestUnsafeCounter_RaceDemo(t *testing.T) {
    c := &UnsafeCounter{}
    var wg sync.WaitGroup

    for i := 0; i < 1000; i++ {
        wg.Add(1)
        go func() {
            defer wg.Done()
            c.Inc() // ← гонка! конкурентная запись без синхронизации
        }()
    }
    wg.Wait()

    t.Logf("counter = %d (ожидалось 1000, но из-за гонки может быть меньше)", c.Get())
}
```

Запуск:
```bash
go test -race -run TestUnsafeCounter_RaceDemo ./...
```

Вывод race detector:
```
==================
WARNING: DATA RACE
Write at 0x00c0000b6008 by goroutine 8:
  counter.(*UnsafeCounter).Inc()
      /path/counter.go:8 +0x38

Previous write at 0x00c0000b6008 by goroutine 7:
  counter.(*UnsafeCounter).Inc()
      /path/counter.go:8 +0x38
==================
```

Исправление с mutex:
```go
type SafeCounter struct {
    mu    sync.Mutex
    value int
}

func (c *SafeCounter) Inc() {
    c.mu.Lock()
    c.value++
    c.mu.Unlock()
}

func (c *SafeCounter) Get() int {
    c.mu.Lock()
    defer c.mu.Unlock()
    return c.value
}
```

### Задание 4. Гонка на map

Конкурентная запись в `map` — частая причина паники в Go.

```go
// ❌ Гонка на map — race detector поймает
func TestMapRace(t *testing.T) {
    m := make(map[string]int)
    var wg sync.WaitGroup

    for i := 0; i < 100; i++ {
        wg.Add(1)
        go func(n int) {
            defer wg.Done()
            m[fmt.Sprintf("key%d", n)] = n // ← concurrent write!
        }(i)
    }
    wg.Wait()
}

// ✅ Исправление — sync.Map
func TestMapSafe(t *testing.T) {
    var m sync.Map
    var wg sync.WaitGroup

    for i := 0; i < 100; i++ {
        wg.Add(1)
        go func(n int) {
            defer wg.Done()
            m.Store(fmt.Sprintf("key%d", n), n)
        }(i)
    }
    wg.Wait()
}
```

### Задание 5. Атомики в тестах

`atomic.Int64` — lock-free альтернатива mutex для простых счётчиков:

```go
import "sync/atomic"

type AtomicCounter struct {
    value atomic.Int64
}

func (c *AtomicCounter) Inc() { c.value.Add(1) }
func (c *AtomicCounter) Get() int64 { return c.value.Load() }

func TestAtomicCounter_Concurrent(t *testing.T) {
    t.Parallel()
    c := &AtomicCounter{}
    var wg sync.WaitGroup

    const n = 10000
    for i := 0; i < n; i++ {
        wg.Add(1)
        go func() {
            defer wg.Done()
            c.Inc()
        }()
    }
    wg.Wait()

    if got := c.Get(); got != n {
        t.Errorf("counter = %d, want %d", got, n)
    }
}
```

### Задание 6. WaitGroup vs time.Sleep

`time.Sleep` в тестах — признак плохого дизайна. Используй `sync.WaitGroup` или каналы для синхронизации.

```go
// ❌ Ненадёжно: sleep может быть слишком коротким или слишком длинным
func TestWorker_BAD(t *testing.T) {
    w := NewWorker()
    w.Start()
    time.Sleep(100 * time.Millisecond) // ← флапает в нагрузке!
    if w.ProcessedCount() == 0 {
        t.Error("worker должен был обработать задачи")
    }
}

// ✅ Надёжно: WaitGroup или канал завершения
func TestWorker_WaitGroup(t *testing.T) {
    var wg sync.WaitGroup
    results := make([]int, 0)
    var mu sync.Mutex

    for i := 0; i < 5; i++ {
        wg.Add(1)
        go func(n int) {
            defer wg.Done()
            result := process(n)
            mu.Lock()
            results = append(results, result)
            mu.Unlock()
        }(i)
    }

    wg.Wait() // ← детерминированно ждём завершения всех горутин

    if len(results) != 5 {
        t.Errorf("got %d results, want 5", len(results))
    }
}

// ✅ Надёжно: канал сигнала завершения
func TestWorker_Channel(t *testing.T) {
    done := make(chan struct{})
    go func() {
        doWork()
        close(done)
    }()

    select {
    case <-done:
        // успех
    case <-time.After(5 * time.Second):
        t.Fatal("таймаут: работа не завершилась за 5 секунд")
    }
}
```

> 💡 Подсказка: если ты видишь `time.Sleep` в тесте — это сигнал, что либо дизайн кода нужно улучшить (добавить WaitGroup/канал), либо тест тестирует не то, что нужно.

### Задание 7. CI с race detector

```yaml
# .github/workflows/test.yml
- name: Run tests with race detector
  run: go test -race -count=1 -timeout=300s ./...
```

Race detector увеличивает потребление памяти в 5-10 раз и замедляет выполнение в 2-20 раз. Включай его только в CI, а не в каждом локальном запуске.

### Задание 8. Ограничения race detector

Race detector **не ловит**:
- **Логические гонки** (состояние гонки без data race): один поток читает устаревшее значение, которое другой уже «логически» обновил, но через правильный mutex
- **Дедлоки** — используй `go test -timeout` + ручной анализ goroutine dump
- **Гонки через файловую систему** — конкурентная запись в файл

```go
// Пример логической гонки (race detector не поймает):
type Cache struct {
    mu    sync.Mutex
    items map[string]Item
}

func (c *Cache) Get(key string) (Item, bool) {
    c.mu.Lock()
    item, ok := c.items[key]
    c.mu.Unlock() // ← разблокировали...
    // ← ...между Lock и следующим использованием item
    // другой поток мог удалить item из items,
    // но мы уже получили копию — data race нет, но логика нарушена
    return item, ok
}
```

### Задание 9. Лучшие практики

Чеклист для конкурентного кода:
- Каждый тест с `t.Parallel()` изолирован (не меняет глобальное состояние)
- Нет `time.Sleep` для синхронизации
- Все публичные типы с конкурентным доступом имеют тест с `-race`
- Мьютексы объявлены рядом с данными, которые они защищают
- `sync.WaitGroup` используется корректно: `Add` до старта горутины

### Задание 10. Чеклист перед merge конкурентного PR

- [ ] `go test -race ./...` проходит без предупреждений
- [ ] Все новые горутины ограничены по жизненному циклу (нет утечек)
- [ ] Нет `time.Sleep` в тестах
- [ ] Общие ресурсы защищены mutex или atomic
- [ ] Тесты с `t.Parallel()` не меняют глобальных переменных
- [ ] Обработка отмены контекста проверена

---

## Полезные ссылки

- [Go Blog: Introducing the Go Race Detector](https://go.dev/blog/race-detector)
- [sync пакет — Mutex, WaitGroup, atomic](https://pkg.go.dev/sync)
- [sync/atomic — атомарные операции](https://pkg.go.dev/sync/atomic)
- [Go Blog: Share Memory By Communicating](https://go.dev/blog/codelab-share)
- [Data Race Patterns in Go — детальный анализ](https://go.dev/doc/articles/race_detector)

---

## Чекпоинты готовности

- [ ] Безопасно комбинирую `t.Parallel` и таблицы
- [ ] Регулярно гоняю `-race` на CI
- [ ] Знаю типичные источники гонок в Go
- [ ] Минимизирую sleep в тестах
- [ ] Понимаю ограничения race detector
