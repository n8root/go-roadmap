# 01. Горутины и стоимость выполнения

## Цель
Понимать, что горутина — не «бесплатный поток», но дешевле OS thread; стек, переключение, когда создавать тысячи goroutines.

---

## Задания

### Задание 1. Старт горутины
1. Запусти `go func() { fmt.Println(1) }()` без `sync.WaitGroup` — почему программа может завершиться до вывода?

Горутина запускается **конкурентно**: планировщик поставит её в очередь, но `main` может вернуться раньше, чем горутина получит процессорное время. Когда `main` завершается, рантайм завершает всю программу, не дожидаясь остальных горутин.

```go
package main

import (
    "fmt"
    "sync"
)

func main() {
    var wg sync.WaitGroup
    wg.Add(1)
    go func() {
        defer wg.Done()
        fmt.Println(1)
    }()
    wg.Wait() // гарантируем завершение горутины
}
```

> 💡 Подсказка: без `wg.Wait()` добавь `time.Sleep(time.Millisecond)` и убедись, что вывод непредсказуем при разных запусках.

### Задание 2. WaitGroup
1. Запусти N=10_000 горутин, каждая инкрементирует счётчик через `atomic` или Mutex — сравни с одним потоком.

```go
package main

import (
    "fmt"
    "sync"
    "sync/atomic"
)

func main() {
    const N = 10_000
    var counter atomic.Int64
    var wg sync.WaitGroup

    wg.Add(N)
    for i := 0; i < N; i++ {
        go func() {
            defer wg.Done()
            counter.Add(1)
        }()
    }
    wg.Wait()
    fmt.Println("counter:", counter.Load()) // всегда 10000
}
```

> 💡 Подсказка: запусти тот же код с обычной `var counter int` без атомика и с флагом `-race` — гонка данных будет обнаружена немедленно.

### Задание 3. Размер стека
1. Прочитай документацию: начальный размер стека горутины и рост (segmented stacks / copy).

Начальный стек горутины в Go — **2 КБ** (до Go 1.2 было 4 КБ, затем уменьшили). При переполнении рантайм автоматически копирует стек в область большего размера (удваивает). Максимальный размер стека по умолчанию — **1 ГБ** (64-bit), его можно изменить через `runtime/debug.SetMaxStack`.

| | Горутина | OS Thread (Linux) |
|---|---|---|
| Начальный стек | **2 КБ** | **8 МБ** |
| Рост стека | динамический (copy) | фиксированный mmap |
| Стоимость создания | ~2–4 мкс | ~10–100 мкс |
| Переключение контекста | ~100 нс (планировщик Go) | ~1–10 мкс (ядро ОС) |
| Типичное кол-во | сотни тысяч | тысячи |

> 💡 Подсказка: проверь текущий стек через `runtime/debug.Stack()` — увидишь текущую глубину стека вызовов.

### Задание 4. Бесконечный рост стека
1. Рекурсивная функция без базы — переполнение стека; сравни с лимитом OS thread stack.

```go
package main

func infinite(n int) int {
    return infinite(n + 1) // паника: runtime: goroutine stack exceeds 1000000000-byte limit
}

func main() {
    infinite(0)
}
```

Горутина растёт до лимита (~1 ГБ) и падает с `stack overflow`. OS thread с лимитом 8 МБ упадёт в ~50 раз быстрее. Это демонстрирует, что динамический стек — не «бесплатная магия», а возможность иметь глубокую рекурсию без резервирования памяти заранее.

### Задание 5. GOMAXPROCS
1. Выведи `runtime.GOMAXPROCS(0)`; измени на 1 и измерь wall time CPU-bound задачи.

```go
package main

import (
    "fmt"
    "runtime"
    "sync"
    "time"
)

func cpuBound(n int) int {
    sum := 0
    for i := 0; i < n; i++ {
        sum += i
    }
    return sum
}

func main() {
    fmt.Println("GOMAXPROCS:", runtime.GOMAXPROCS(0))

    // Тест с текущим GOMAXPROCS
    start := time.Now()
    var wg sync.WaitGroup
    for i := 0; i < 8; i++ {
        wg.Add(1)
        go func() { defer wg.Done(); cpuBound(50_000_000) }()
    }
    wg.Wait()
    fmt.Println("Parallel:", time.Since(start))

    // Тест с GOMAXPROCS=1
    runtime.GOMAXPROCS(1)
    start = time.Now()
    for i := 0; i < 8; i++ {
        wg.Add(1)
        go func() { defer wg.Done(); cpuBound(50_000_000) }()
    }
    wg.Wait()
    fmt.Println("Sequential:", time.Since(start))
}
```

> 💡 Подсказка: `GOMAXPROCS` определяет число **логических процессоров (P)**, которые могут параллельно выполнять горутины. Для I/O-bound задач разница минимальна.

### Задание 6. Не блокируй OS thread зря
1. Пример: `runtime.LockOSThread()` — когда нужен (GUI, некоторые системные вызовы) и почему это дорого.

`LockOSThread` привязывает горутину к конкретному OS thread (M). Это нужно для:
- OpenGL / GUI фреймворки, требующие работы в одном потоке
- CGo вызовы, меняющие thread-local state (например, `pthread_setspecific`)
- Некоторые POSIX API (signals, capabilities)

**Почему дорого**: рантайм не может использовать этот M для других горутин, пока не вызван `UnlockOSThread`. Число OS threads растёт, каждый потребляет ~8 МБ виртуальной памяти.

```go
func doGUIWork() {
    runtime.LockOSThread()
    defer runtime.UnlockOSThread()
    // только здесь вызываем OpenGL/GUI API
}
```

### Задание 7. Шпион за числом горутин
1. Периодически печатай `runtime.NumGoroutine()` в сервере под нагрузкой (тестовый HTTP).

```go
package main

import (
    "fmt"
    "net/http"
    "runtime"
    "time"
)

func monitor() {
    for {
        fmt.Printf("[monitor] goroutines: %d\n", runtime.NumGoroutine())
        time.Sleep(time.Second)
    }
}

func main() {
    go monitor()

    http.HandleFunc("/", func(w http.ResponseWriter, r *http.Request) {
        fmt.Fprintln(w, "ok")
    })
    http.ListenAndServe(":8080", nil)
}
```

Запусти нагрузку: `hey -n 10000 -c 100 http://localhost:8080/` и наблюдай рост/спад числа горутин. Утечка — когда число после окончания нагрузки не возвращается к исходному.

> 💡 Подсказка: если горутины растут и не убывают — это утечка. Типичная причина: горутина заблокирована на канале, который никто не закрывает.

### Задание 8. Пул горутин
1. Сравни «неограниченный» spawn с worker pool фиксированного размера на CPU-bound задаче.

```go
package main

import (
    "fmt"
    "sync"
)

// WorkerPool запускает фиксированное число воркеров
func WorkerPool(workers int, jobs <-chan int, results chan<- int) {
    var wg sync.WaitGroup
    for i := 0; i < workers; i++ {
        wg.Add(1)
        go func() {
            defer wg.Done()
            for job := range jobs {
                // обработка задачи
                results <- job * job
            }
        }()
    }
    go func() {
        wg.Wait()
        close(results)
    }()
}

func main() {
    const numJobs = 100_000
    const numWorkers = 8 // ограничение параллелизма

    jobs := make(chan int, numWorkers)
    results := make(chan int, numWorkers)

    WorkerPool(numWorkers, jobs, results)

    go func() {
        for i := 0; i < numJobs; i++ {
            jobs <- i
        }
        close(jobs)
    }()

    count := 0
    for range results {
        count++
    }
    fmt.Println("processed:", count)
}
```

**Неограниченный spawn** (`go func(){}()` на каждый запрос) при 100K задачах создаст 100K горутин одновременно: память растёт, планировщик перегружен. Worker pool фиксирует верхнюю планку параллелизма.

> 💡 Подсказка: используй `golang.org/x/sync/errgroup` для пулов с обработкой ошибок — он управляет WaitGroup автоматически.

### Задание 9. Лучшие практики
1. Правило: не создавай неограниченно горутины на входящие запросы без backpressure.

Ключевые правила:
- **Каждая горутина должна завершаться** — используй `context.Context` для отмены
- **Backpressure через буферизованные каналы**: `make(chan struct{}, limit)` как семафор
- **Горутина не должна "теряться"**: всегда либо WaitGroup, либо done channel
- **Мониторинг**: `runtime.NumGoroutine()` в метриках продакшн-сервиса

```go
// Семафор через буферизованный канал
sem := make(chan struct{}, 100) // max 100 параллельных горутин

for _, task := range tasks {
    sem <- struct{}{} // захват слота (блокирует если 100 заняты)
    go func(t Task) {
        defer func() { <-sem }() // освобождение слота
        process(t)
    }(task)
}
```

### Задание 10. Сводка

**Горутина vs OS Thread — сравнительная таблица:**

| Характеристика | Горутина (Go) | OS Thread (Linux) |
|---|---|---|
| Начальный стек | **2 КБ** | **8 МБ** |
| Максимальный стек | 1 ГБ (настраивается) | 8 МБ (ulimit) |
| Переключение контекста | ~100 нс | ~1–10 мкс |
| Стоимость создания | ~2–4 мкс | ~10–100 мкс |
| Управление | Go runtime (userspace) | ОС ядро |
| Типичный масштаб | **100K+** горутин | **1K–10K** потоков |
| Планировщик | кооперативный + вытесняющий | вытесняющий (preemptive) |
| Привязка к CPU | через P (GOMAXPROCS) | через планировщик ОС |

---

## Полезные ссылки

- [Effective Go — Goroutines](https://go.dev/doc/effective_go#goroutines)
- [Go Blog: Concurrency is not parallelism](https://go.dev/blog/waza-talk)
- [runtime package docs — NumGoroutine, GOMAXPROCS](https://pkg.go.dev/runtime)
- [Go internals: goroutine stack growth](https://docs.google.com/document/d/1wAaf1rYoM4S4gtnPh0zOlGzWtrZFQ5suE8qr2sD8uWQ/pub)
- [Uber Go Style Guide — Goroutines](https://github.com/uber-go/guide/blob/master/style.md#goroutines)

---

## Чекпоинты готовности

- [ ] Объясняю жизненный цикл горутины и WaitGroup
- [ ] Знаю роль GOMAXPROCS для CPU-bound
- [ ] Понимаю рост стека и риски рекурсии
- [ ] Оцениваю число горутин в рантайме
- [ ] Применяю пулы для ограничения параллелизма
