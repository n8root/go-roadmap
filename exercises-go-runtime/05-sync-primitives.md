# 05. sync: Mutex, RWMutex, WaitGroup, Pool

## Цель
Выбирать примитив под задачу; понимать стоимость RWMutex; применять `sync.Pool` для переиспользования аллокаций.

---

## Задания

### Задание 1. Mutex
1. Защити map[int]int с `sync.Mutex` в конкурентном инкременте; прогон с `-race`.

```go
package main

import (
    "fmt"
    "sync"
)

type SafeCounter struct {
    mu sync.Mutex
    m  map[int]int
}

func (c *SafeCounter) Inc(key int) {
    c.mu.Lock()
    defer c.mu.Unlock()
    c.m[key]++
}

func (c *SafeCounter) Get(key int) int {
    c.mu.Lock()
    defer c.mu.Unlock()
    return c.m[key]
}

func main() {
    counter := &SafeCounter{m: make(map[int]int)}
    var wg sync.WaitGroup

    for i := 0; i < 1000; i++ {
        wg.Add(1)
        go func(id int) {
            defer wg.Done()
            counter.Inc(id % 10)
        }(i)
    }
    wg.Wait()
    fmt.Println("key 0:", counter.Get(0))
}
```

Запусти с детектором гонок:
```bash
go run -race main.go
# Без mutex: WARNING: DATA RACE
# С mutex: чисто
```

> 💡 Подсказка: `defer mu.Unlock()` безопаснее явного `mu.Unlock()` в конце функции — работает корректно при панике и раннем return.

### Задание 2. RWMutex
1. Много читателей, редкий писатель — `RWMutex`; бенчмарк vs `Mutex` при 100% чтениях.

`RWMutex` позволяет **множественные параллельные чтения** при условии отсутствия записи. Это ключевое преимущество для read-heavy workloads (кэши, конфиги, справочники).

```go
package bench_test

import (
    "sync"
    "testing"
)

var (
    data    = make(map[int]int)
    mu      sync.Mutex
    rwmu    sync.RWMutex
)

func init() {
    for i := 0; i < 1000; i++ {
        data[i] = i * i
    }
}

// Чтение через обычный Mutex
func BenchmarkMutexRead(b *testing.B) {
    b.RunParallel(func(pb *testing.PB) {
        i := 0
        for pb.Next() {
            mu.Lock()
            _ = data[i%1000]
            mu.Unlock()
            i++
        }
    })
}

// Чтение через RWMutex (параллельные читатели не блокируют друг друга)
func BenchmarkRWMutexRead(b *testing.B) {
    b.RunParallel(func(pb *testing.PB) {
        i := 0
        for pb.Next() {
            rwmu.RLock()
            _ = data[i%1000]
            rwmu.RUnlock()
            i++
        }
    })
}

// Запись (для контекста)
func BenchmarkRWMutexWrite(b *testing.B) {
    b.RunParallel(func(pb *testing.PB) {
        i := 0
        for pb.Next() {
            rwmu.Lock()
            data[i%1000] = i
            rwmu.Unlock()
            i++
        }
    })
}
```

```bash
go test -bench=. -benchtime=3s -cpu=8 ./...
# RWMutexRead при 8 CPU в 3-5 раз быстрее MutexRead
```

> 💡 Подсказка: `RWMutex` **дороже** `Mutex` при высокой конкуренции на запись — писатель должен дождаться всех читателей. Если соотношение read/write < 90/10, разница незначительна.

### Задание 3. WaitGroup
1. Дождись N горутин; запрети повторный `Add` после `Wait` — типичная ошибка.

```go
package main

import (
    "fmt"
    "sync"
)

func main() {
    var wg sync.WaitGroup

    // ПРАВИЛЬНО: Add вызывается ДО запуска горутины
    for i := 0; i < 5; i++ {
        wg.Add(1)
        go func(id int) {
            defer wg.Done()
            fmt.Println("worker", id)
        }(i)
    }
    wg.Wait()
    fmt.Println("все горутины завершены")

    // ОШИБКА: Add после Wait — паника или гонка
    // go func() {
    //     wg.Add(1)  // может выполниться ПОСЛЕ Wait вернул 0
    //     defer wg.Done()
    // }()
    // wg.Wait()
}
```

Правила WaitGroup:
- `Add(n)` вызывается в той горутине, которая **запускает** другие горутины
- Никогда не вызывай `Add` внутри самой горутины если `Wait` уже может завершиться
- `Done()` = `Add(-1)`, поэтому `defer wg.Done()` — стандартный идиом

### Задание 4. Once
1. `sync.Once` для однократной инициализации — реализуй ленивый синглтон конфигурации.

```go
package config

import (
    "fmt"
    "sync"
)

type Config struct {
    DSN      string
    MaxConns int
}

var (
    instance *Config
    once     sync.Once
)

func GetConfig() *Config {
    once.Do(func() {
        fmt.Println("инициализация конфига (один раз)")
        instance = &Config{
            DSN:      "postgres://localhost/db",
            MaxConns: 10,
        }
    })
    return instance
}

// Тест: 1000 параллельных вызовов — инициализация только одна
func main() {
    var wg sync.WaitGroup
    for i := 0; i < 1000; i++ {
        wg.Add(1)
        go func() {
            defer wg.Done()
            cfg := GetConfig()
            _ = cfg.DSN
        }()
    }
    wg.Wait()
}
```

> 💡 Подсказка: `sync.Once` безопаснее `init()` когда инициализация может завершиться ошибкой или требует параметров. Используй `oncefunc` (Go 1.21) для версий с возвратом ошибки.

### Задание 5. Cond (редко)
1. Когда `sync.Cond` уместен vs channel — прочитай примеры в документации.

`sync.Cond` полезен когда нужно **broadcast**: разбудить сразу несколько горутин при одном событии.

```go
// Пример: пул соединений с ожиданием освобождения слота
type Pool struct {
    mu    sync.Mutex
    cond  *sync.Cond
    conns int
    max   int
}

func NewPool(max int) *Pool {
    p := &Pool{max: max}
    p.cond = sync.NewCond(&p.mu)
    return p
}

func (p *Pool) Acquire() {
    p.mu.Lock()
    for p.conns >= p.max {
        p.cond.Wait() // освобождает mutex и ждёт Signal/Broadcast
    }
    p.conns++
    p.mu.Unlock()
}

func (p *Pool) Release() {
    p.mu.Lock()
    p.conns--
    p.cond.Signal() // будит одного waiter
    p.mu.Unlock()
}
```

В большинстве случаев channel предпочтительнее `sync.Cond`, но Cond нужен когда:
- Нужен `Broadcast` (разбудить всех ждущих одновременно)
- Условие пробуждения сложное и не выражается через значение в канале

### Задание 6. Pool
1. `sync.Pool` для буферов `[]byte` в HTTP handler — бенчмарк allocs/op.

`sync.Pool` хранит временные объекты для переиспользования между запросами. GC может очищать Pool в любой момент (при каждом GC цикле).

```go
package main

import (
    "bytes"
    "fmt"
    "net/http"
    "sync"
)

var bufPool = sync.Pool{
    New: func() any {
        return new(bytes.Buffer)
    },
}

func handler(w http.ResponseWriter, r *http.Request) {
    buf := bufPool.Get().(*bytes.Buffer)
    buf.Reset() // ВАЖНО: сбросить перед использованием
    defer bufPool.Put(buf)

    // Используем буфер для формирования ответа
    fmt.Fprintf(buf, "Hello, %s! Path: %s", r.RemoteAddr, r.URL.Path)
    w.Write(buf.Bytes())
}
```

Бенчмарк для сравнения:
```go
package bench_test

import (
    "bytes"
    "sync"
    "testing"
)

var pool = sync.Pool{New: func() any { return new(bytes.Buffer) }}

func BenchmarkWithPool(b *testing.B) {
    b.ReportAllocs()
    for i := 0; i < b.N; i++ {
        buf := pool.Get().(*bytes.Buffer)
        buf.Reset()
        buf.WriteString("hello world")
        pool.Put(buf)
    }
}

func BenchmarkWithoutPool(b *testing.B) {
    b.ReportAllocs()
    for i := 0; i < b.N; i++ {
        buf := new(bytes.Buffer) // новая аллокация каждый раз
        buf.WriteString("hello world")
    }
}
```

```bash
go test -bench=. -benchmem ./...
# BenchmarkWithPool      ~5 ns/op    0 allocs/op
# BenchmarkWithoutPool   ~50 ns/op   1 allocs/op  (64 B)
```

> 💡 Подсказка: `sync.Pool` не гарантирует что объект выживет до следующего `Get`. Не храни там важное состояние и всегда вызывай `Reset()` перед использованием возвращённого объекта.

### Задание 7. Map
1. `sync.Map` — когда оправдан (много ключей, частые LoadOrStore) vs `map`+mutex.

```go
package main

import (
    "fmt"
    "sync"
)

// sync.Map: идиоматичное использование
func syncMapExample() {
    var m sync.Map

    // Store
    m.Store("user:1", "Alice")
    m.Store("user:2", "Bob")

    // Load
    if v, ok := m.Load("user:1"); ok {
        fmt.Println(v.(string))
    }

    // LoadOrStore: атомарное "получи или сохрани"
    actual, loaded := m.LoadOrStore("user:3", "Charlie")
    fmt.Println(actual, loaded) // Charlie false (новый)

    // Range: итерация (порядок не гарантирован)
    m.Range(func(k, v any) bool {
        fmt.Printf("%s: %s\n", k, v)
        return true // false = прекратить итерацию
    })

    // Delete
    m.Delete("user:1")
}
```

**Сравнение `sync.Map` vs `map` + `sync.RWMutex`:**

| Характеристика | `sync.Map` | `map` + `RWMutex` |
|---|---|---|
| Читать существующие ключи | **очень быстро** (без lock) | быстро (RLock) |
| Запись новых ключей | медленнее | быстро |
| Итерация | медленнее | быстро под RLock |
| Сложность | простой API | требует дисциплины |
| Лучший случай | **много ключей, редкие изменения** | частые записи |

> 💡 Подсказка: `sync.Map` оптимизирован для двух сценариев: 1) ключ записывается один раз и часто читается, 2) конкурентные горутины работают с непересекающимися наборами ключей.

### Задание 8. Deadlock
1. Намеренно получи deadlock двумя mutex в разном порядке — как детектить?

```go
package main

import (
    "fmt"
    "sync"
    "time"
)

var (
    mu1 sync.Mutex
    mu2 sync.Mutex
)

// Горутина 1: захватывает mu1, затем mu2
func goroutine1() {
    mu1.Lock()
    fmt.Println("G1: захватил mu1")
    time.Sleep(10 * time.Millisecond) // даём G2 захватить mu2
    mu2.Lock() // DEADLOCK: G2 держит mu2 и ждёт mu1
    defer mu2.Unlock()
    defer mu1.Unlock()
    fmt.Println("G1: захватил оба (никогда не дойдём сюда)")
}

// Горутина 2: захватывает mu2, затем mu1 — ОБРАТНЫЙ ПОРЯДОК!
func goroutine2() {
    mu2.Lock()
    fmt.Println("G2: захватил mu2")
    time.Sleep(10 * time.Millisecond)
    mu1.Lock() // DEADLOCK: G1 держит mu1 и ждёт mu2
    defer mu1.Unlock()
    defer mu2.Unlock()
    fmt.Println("G2: захватил оба (никогда не дойдём сюда)")
}
```

**Как детектировать deadlock:**

1. **Go runtime**: при deadlock всех горутин рантайм сам печатает `all goroutines are asleep - deadlock!` и stack traces
2. **`go-deadlock`** библиотека: `github.com/sasha-s/go-deadlock` — drop-in замена `sync.Mutex`, детектирует deadlock с таймаутом и выводит путь блокировки
3. **`go tool trace`**: визуализирует ожидание горутин
4. **`pprof/goroutine`**: показывает все заблокированные горутины со стектрейсами

```bash
# Установить go-deadlock для отладки:
go get github.com/sasha-s/go-deadlock

# В коде заменить:
# import "sync" → import "github.com/sasha-s/go-deadlock"
# Остальной код без изменений — API совместимо
```

### Задание 9. Лучшие практики
1. Держи критические секции короткими; не вызывай неизвестный код под mutex.

```go
// ПЛОХО: I/O и неизвестный callback под mutex
func badUpdate(mu *sync.Mutex, data *Data) {
    mu.Lock()
    defer mu.Unlock()
    data.process()      // может быть медленным
    sendToNetwork(data) // НИКОГДА! может блокировать надолго
    callback(data)      // неизвестный код может захватить другой mutex → deadlock
}

// ХОРОШО: минимальная критическая секция
func goodUpdate(mu *sync.Mutex, data *Data) {
    // Подготовка вне lock
    processed := prepareData(data)

    mu.Lock()
    *data = processed // только присваивание
    mu.Unlock()

    // Отправка вне lock
    sendToNetwork(processed)
}
```

**Правила критических секций:**
- Никогда не вызывай I/O (сеть, диск) под mutex
- Никогда не вызывай пользовательские callback'и под mutex
- Никогда не захватывай другой mutex внутри locked секции (если порядок не определён)
- Используй `defer mu.Unlock()` для надёжности при panic

### Задание 10. Сводка

**Чеклист выбора примитива для shared state:**

```
1. Нужна ли синхронизация вообще?
   └── Если данные только в одной горутине → ничего не нужно

2. Передача данных между горутинами?
   └── ДА → channel (ownership transfer)

3. Простой счётчик/флаг без зависимостей?
   └── ДА → atomic.Int64 / atomic.Bool / atomic.Value

4. Структура с несколькими полями?
   └── Читается значительно чаще, чем пишется?
       ├── ДА → sync.RWMutex
       └── НЕТ → sync.Mutex

5. Большой набор независимых ключей, редко меняется?
   └── ДА → sync.Map

6. Временные буферы ([]byte, объекты) в hot path?
   └── ДА → sync.Pool

7. Однократная инициализация?
   └── ДА → sync.Once
```

---

## Полезные ссылки

- [sync package docs](https://pkg.go.dev/sync)
- [Go Blog: Share Memory By Communicating](https://go.dev/blog/codelab-share)
- [go-deadlock: mutex deadlock detector](https://github.com/sasha-s/go-deadlock)
- [Uber Go Style Guide: Synchronization](https://github.com/uber-go/guide/blob/master/style.md#mutex)
- [Go 1.21: sync.OnceFunc](https://pkg.go.dev/sync#OnceFunc)

---

## Чекпоинты готовности

- [ ] Использую Mutex/RWMutex осознанно
- [ ] Правильно применяю WaitGroup и Once
- [ ] Знаю, когда Pool снижает allocs
- [ ] Понимаю ограничения sync.Map
- [ ] Избегаю дедлоков и длинных критических секций
