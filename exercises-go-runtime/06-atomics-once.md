# 06. Атомики и `sync.Once`

## Цель
Использовать `sync/atomic` для простых счётчиков и флагов; понимать memory ordering в Go на практическом уровне; не заменять mutex «на атомики» без необходимости.

---

## Задания

### Задание 1. Счётчик
1. Реализуй `atomic.Int64` инкремент из многих горутин — сравни с mutex.

```go
package bench_test

import (
    "sync"
    "sync/atomic"
    "testing"
)

// Бенчмарк: atomic.Int64 vs sync.Mutex для счётчика

var atomicCounter atomic.Int64

func BenchmarkAtomicIncrement(b *testing.B) {
    b.RunParallel(func(pb *testing.PB) {
        for pb.Next() {
            atomicCounter.Add(1)
        }
    })
}

var (
    mutexCounter int64
    mu           sync.Mutex
)

func BenchmarkMutexIncrement(b *testing.B) {
    b.RunParallel(func(pb *testing.PB) {
        for pb.Next() {
            mu.Lock()
            mutexCounter++
            mu.Unlock()
        }
    })
}
```

```bash
go test -bench=. -benchtime=3s -cpu=1,4,8 ./...
```

Ожидаемый результат:
```
# 1 CPU: разница небольшая (~2x в пользу atomic)
BenchmarkAtomicIncrement-1    ~5 ns/op
BenchmarkMutexIncrement-1     ~10 ns/op

# 8 CPU: atomic масштабируется значительно лучше
BenchmarkAtomicIncrement-8    ~15 ns/op
BenchmarkMutexIncrement-8     ~60 ns/op  (contention)
```

> 💡 Подсказка: `atomic.Int64` (Go 1.19+) — типобезопасная обёртка над `sync/atomic` функциями. Предпочитай её вместо `atomic.AddInt64(&v, 1)` для ясности кода.

### Задание 2. Compare-and-swap
1. Используй `CompareAndSwap` для lock-free попытки обновить максимум (осторожно с ABA — когда не актуально в Go heap).

```go
package main

import (
    "fmt"
    "sync"
    "sync/atomic"
)

// Lock-free обновление максимума через CAS loop
func updateMax(max *atomic.Int64, val int64) {
    for {
        current := max.Load()
        if val <= current {
            return // текущее значение уже не меньше — ничего делать не надо
        }
        // Пытаемся поменять current → val
        // Если другая горутина успела изменить max — retry
        if max.CompareAndSwap(current, val) {
            return // успешно обновили
        }
        // CAS неудачен: другая горутина изменила max, пробуем снова
    }
}

func main() {
    var maxVal atomic.Int64
    var wg sync.WaitGroup

    values := []int64{3, 7, 1, 9, 4, 6, 8, 2, 5}
    for _, v := range values {
        wg.Add(1)
        go func(val int64) {
            defer wg.Done()
            updateMax(&maxVal, val)
        }(v)
    }
    wg.Wait()
    fmt.Println("max:", maxVal.Load()) // всегда 9
}
```

**ABA-проблема**: поток читает значение A, другой поток меняет A→B→A, первый поток делает CAS(A→new) — успешно, хотя значение менялось. В Go heap ABA маловероятна для числовых счётчиков (значение монотонно растёт), но актуальна для lock-free структур данных с указателями.

### Задание 3. atomic.Value
1. Храни неизменяемый snapshot конфигурации в `atomic.Value` — безопасная замена целиком.

```go
package main

import (
    "fmt"
    "sync/atomic"
    "time"
)

type Config struct {
    Host     string
    Port     int
    MaxConns int
    Debug    bool
}

// Горячая перезагрузка конфигурации без блокировки читателей
type ConfigManager struct {
    value atomic.Value // всегда хранит *Config
}

func NewConfigManager(initial *Config) *ConfigManager {
    cm := &ConfigManager{}
    cm.value.Store(initial)
    return cm
}

func (cm *ConfigManager) Get() *Config {
    return cm.value.Load().(*Config) // O(1), без блокировок
}

func (cm *ConfigManager) Update(cfg *Config) {
    cm.value.Store(cfg) // атомарная замена всего снимка
}

func main() {
    manager := NewConfigManager(&Config{
        Host: "localhost", Port: 8080, MaxConns: 100,
    })

    // Читатели — без блокировки
    go func() {
        for i := 0; i < 10; i++ {
            cfg := manager.Get()
            fmt.Printf("reader: port=%d debug=%v\n", cfg.Port, cfg.Debug)
            time.Sleep(100 * time.Millisecond)
        }
    }()

    // Писатель обновляет конфиг целиком
    time.Sleep(300 * time.Millisecond)
    manager.Update(&Config{
        Host: "prod.example.com", Port: 443, MaxConns: 1000, Debug: false,
    })
    fmt.Println("config updated")

    time.Sleep(500 * time.Millisecond)
}
```

> 💡 Подсказка: `atomic.Value` требует хранить значения **одного и того же конкретного типа**. Нельзя сначала сохранить `*ConfigA`, потом `*ConfigB` — будет panic. Используй интерфейс или `any` обёртку.

### Задание 4. Once
1. Два параллельных вызова `once.Do(init)` — `init` выполнится один раз; что если `init` паникует?

```go
package main

import (
    "fmt"
    "sync"
)

var once sync.Once

// Нормальное использование
func initNormal() {
    once.Do(func() {
        fmt.Println("инициализация выполнена")
        // дорогая операция...
    })
}

// Что происходит при панике в once.Do?
func demonstratePanicInOnce() {
    var panicOnce sync.Once

    recover1 := func() {
        defer func() {
            if r := recover(); r != nil {
                fmt.Println("recovered:", r)
            }
        }()
        panicOnce.Do(func() {
            fmt.Println("do: начало")
            panic("что-то пошло не так!")
        })
    }

    recover1() // паника, но recover её поймает

    // ВАЖНО: once теперь считается "выполненным" — ФУНКЦИЯ БОЛЬШЕ НЕ ВЫЗОВЕТСЯ!
    panicOnce.Do(func() {
        fmt.Println("do: второй вызов") // НЕ ВЫПОЛНИТСЯ
    })

    fmt.Println("программа продолжается, но инициализация не завершена")
}
```

**Поведение при панике**: если функция в `once.Do` паникует, `Once` всё равно считается выполненным. Повторный вызов `Do` **не запустит** функцию снова. Это может привести к ситуации "навсегда сломанной инициализации".

Решение (Go 1.21+): используй `sync.OnceFunc` для функций с возможными ошибками.

```go
// Go 1.21+: OnceFunc безопасен при панике — паника НЕ помечает Once как выполненный
initFn := sync.OnceFunc(func() {
    // если паника — следующий вызов попробует снова
})
```

### Задание 5. Happens-before
1. Прочитай раздел memory model в спецификации Go — что гарантирует `atomic` vs mutex?

**Go Memory Model** (упрощённо):

| Операция | Гарантия happens-before |
|---|---|
| `mu.Lock()` после `mu.Unlock()` | все записи до Unlock видны после Lock |
| `atomic.Store` → `atomic.Load` | Store виден Load в той же горутине (или после синхронизации) |
| `ch <- v` → `v := <-ch` | всё до отправки видно после приёма |
| `wg.Done()` → `wg.Wait()` return | все записи в горутине видны после Wait |

```go
var x int
var ready atomic.Bool

// Горутина 1:
x = 42          // запись
ready.Store(true) // atomic store (синхронизирует)

// Горутина 2:
if ready.Load() { // atomic load
    fmt.Println(x) // БЕЗОПАСНО: atomic гарантирует видимость x=42
}
```

> 💡 Подсказка: в Go атомарные операции гарантируют **sequentially consistent** порядок (самый сильный). Это безопаснее, чем `memory_order_relaxed` в C++, но нужно всё равно понимать, что гарантирует каждый примитив.

### Задание 6. False sharing (продвинуто)
1. Почему несколько atomic счётчиков на одной cache line может быть медленнее — бенчмарк с padding.

```go
package bench_test

import (
    "sync/atomic"
    "testing"
    "unsafe"
)

// Без padding: счётчики на одной cache line (64 байта)
type CountersNoPad struct {
    a, b, c, d int64 // 4 × 8 = 32 байта — все в одной cache line
}

// С padding: каждый счётчик на своей cache line
type CounterPadded struct {
    value int64
    _     [56]byte // padding до 64 байт (размер cache line)
}

type CountersWithPad struct {
    a, b, c, d CounterPadded
}

var _ = unsafe.Sizeof(CounterPadded{}) // проверка размера = 64

var nopad CountersNoPad
var withpad CountersWithPad

// 4 горутины, каждая пишет в свой счётчик
func BenchmarkFalseSharing(b *testing.B) {
    b.RunParallel(func(pb *testing.PB) {
        for pb.Next() {
            // Все 4 счётчика в одной cache line — false sharing!
            atomic.AddInt64(&nopad.a, 1)
        }
    })
}

func BenchmarkNoPadding(b *testing.B) {
    b.RunParallel(func(pb *testing.PB) {
        for pb.Next() {
            // Каждый счётчик на своей cache line — нет contention
            atomic.AddInt64(&withpad.a.value, 1)
        }
    })
}
```

**Почему false sharing замедляет**: когда два CPU ядра пишут в разные переменные, находящиеся на одной cache line (64 байта), они вынуждены **инвалидировать кэш** друг друга при каждой записи. При NUMA это особенно дорого.

```
Без padding:  [счётчик_A счётчик_B счётчик_C счётчик_D] ← одна cache line
              CPU0 пишет A → инвалидирует кэш CPU1, CPU2, CPU3

С padding:    [счётчик_A  ...padding...]  ← cache line CPU0
              [счётчик_B  ...padding...]  ← cache line CPU1
              Инвалидации между CPU нет!
```

### Задание 7. Когда НЕ atomic
1. Сложные инварианты на структуре — только mutex или канал.

```go
// НЕПРАВИЛЬНО: atomic для связных инвариантов
type BrokenBalance struct {
    total    atomic.Int64
    reserved atomic.Int64
    // Инвариант: available = total - reserved >= 0
    // НО: между двумя атомарными операциями нет транзакционности!
}

func (b *BrokenBalance) Reserve(amount int64) bool {
    total := b.total.Load()
    reserved := b.reserved.Load()
    if total-reserved < amount {
        return false
    }
    b.reserved.Add(amount) // ГОНКА: между проверкой и Add другая горутина могла изменить reserved
    return true
}

// ПРАВИЛЬНО: mutex для связных инвариантов
type SafeBalance struct {
    mu       sync.Mutex
    total    int64
    reserved int64
}

func (b *SafeBalance) Reserve(amount int64) bool {
    b.mu.Lock()
    defer b.mu.Unlock()
    if b.total-b.reserved < amount {
        return false
    }
    b.reserved += amount // атомарно в рамках critical section
    return true
}
```

### Задание 8. uint64 alignment
1. Почему на 32-битных архитектурах иногда требуют выравнивание для 64-bit atomics — актуальность в 2026?

На 32-битных архитектурах (arm, 386) атомарные операции с `int64`/`uint64` требуют, чтобы переменная была **8-байтово выровнена** в памяти. Если это не так — `panic: runtime error: invalid memory address`.

```go
// Проблема на 32-bit (исторически):
type BadStruct struct {
    flag   bool    // 1 байт
    _      [3]byte // padding вручную
    value  int64   // теперь выровнен по 8
}

// В Go 1.19+ с sync/atomic типами выравнивание гарантируется автоматически:
type GoodStruct struct {
    flag  bool
    value atomic.Int64 // Go runtime гарантирует правильное выравнивание
}
```

В 2026 году 32-битные целевые платформы практически не используются в production (кроме embedded). Однако при кросс-компиляции `GOARCH=386` или `GOARCH=arm` проблема остаётся актуальной. Используй `atomic.Int64` вместо `int64` + `sync/atomic` функций — это решает проблему автоматически.

### Задание 9. Практика
1. Перепиши hot path счётчика метрик с mutex на `atomic` — benchstat.

```bash
# Шаг 1: запусти бенчмарки с mutex, сохрани результат
go test -bench=BenchmarkCounter -count=10 ./... > before.txt

# Шаг 2: замени mutex → atomic.Int64 в коде

# Шаг 3: запусти бенчмарки снова
go test -bench=BenchmarkCounter -count=10 ./... > after.txt

# Шаг 4: сравни через benchstat
go install golang.org/x/perf/cmd/benchstat@latest
benchstat before.txt after.txt
```

Пример вывода `benchstat`:
```
name              old time/op    new time/op    delta
CounterIncrement     58.2ns ± 3%    14.1ns ± 2%  -75.77%  (p=0.000 n=10+10)

name              old allocs/op  new allocs/op  delta
CounterIncrement      0.00           0.00          ~     (all equal)
```

> 💡 Подсказка: `p=0.000` означает высокую статистическую значимость результата. `benchstat` требует `-count=10+` прогонов для статистически достоверных результатов — один прогон бенчмарка не показателен.

### Задание 10. Сводка
1. Правило: atomic для простых чисел/флагов, не для связных структур данных.

**Когда использовать `sync/atomic`:**

| Задача | Примитив | Пример |
|---|---|---|
| Счётчик запросов | `atomic.Int64` | `requests.Add(1)` |
| Флаг готовности | `atomic.Bool` | `ready.Store(true)` |
| Снимок конфигурации | `atomic.Value` | `cfg.Store(&Config{...})` |
| Версионный счётчик | `atomic.Uint64` | `version.Add(1)` |
| Lock-free максимум | CAS loop | `CompareAndSwap` |

**Когда НЕ использовать `sync/atomic`:**
- Несколько полей с общим инвариантом → `sync.Mutex`
- Сложная логика (проверка + модификация нескольких полей) → `sync.Mutex`
- Передача данных между горутинами → `channel`

---

## Полезные ссылки

- [sync/atomic package docs — Go 1.19+ typed atomics](https://pkg.go.dev/sync/atomic)
- [Go Memory Model (официальная спецификация)](https://go.dev/ref/mem)
- [False sharing и cache lines (CPU cache basics)](https://en.wikipedia.org/wiki/False_sharing)
- [benchstat: статистически корректное сравнение бенчмарков](https://pkg.go.dev/golang.org/x/perf/cmd/benchstat)
- [sync.OnceFunc — Go 1.21](https://pkg.go.dev/sync#OnceFunc)

---

## Чекпоинты готовности

- [ ] Использую `atomic.Int64`/`atomic.Value` идиоматично
- [ ] Понимаю `sync.Once` и паники внутри
- [ ] Знаю базовые гарантии memory model
- [ ] Не злоупотребляю lock-free без профилирования
- [ ] Осознаю false sharing на горячих путях
