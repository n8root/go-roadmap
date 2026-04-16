# 04. Каналы: семантика и паттерны

## Цель
Освоить буферизованные и небуферизованные каналы, закрытие, range, паттерны pipeline, fan-in/fan-out, backpressure.

---

## Задания

### Задание 1. Синхронизация передачей
1. Небуферизованный канал: `make(chan int)` — передача «встречает» приём.

Небуферизованный канал — **точка синхронизации**: отправитель блокируется до тех пор, пока получатель не будет готов принять значение (и наоборот). Это гарантирует happens-before: всё, что отправитель делал до `ch <- v`, видно получателю после `v := <-ch`.

```go
package main

import "fmt"

func main() {
    ch := make(chan int) // небуферизованный

    go func() {
        fmt.Println("горутина: до отправки")
        ch <- 42 // блокируется, пока main не примет
        fmt.Println("горутина: после отправки")
    }()

    fmt.Println("main: до приёма")
    v := <-ch // блокируется, пока горутина не отправит
    fmt.Println("main: получено", v)
    // Вывод всегда строго упорядочен:
    // main: до приёма
    // горутина: до отправки
    // горутина: после отправки (или main: получено 42 — порядок этих двух не гарантирован)
}
```

### Задание 2. Буфер
1. `make(chan int, 2)` — когда запись не блокируется сразу; риск скрытого буферного роста задержки.

Буферизованный канал позволяет отправителю продолжать работу без ожидания получателя — до тех пор, пока буфер не заполнен. Это повышает throughput, но скрывает backpressure и может маскировать медленных получателей.

```go
ch := make(chan int, 2)

ch <- 1 // не блокирует (буфер пуст)
ch <- 2 // не блокирует (1 место осталось)
ch <- 3 // БЛОКИРУЕТ: буфер полон!

// Риск: если producer быстрее consumer,
// и буфер большой — latency растёт незаметно
// (данные "застревают" в буфере)
```

> 💡 Подсказка: правило выбора размера буфера — минимально необходимый. Большой буфер скрывает проблемы производительности. Для backpressure используй небуферизованный или маленький буфер.

### Задание 3. Закрытие
1. Закрой канал со стороны только отправителя; читай `for v := range ch`.
2. Почему чтение из закрытого канала даёт zero value и `ok=false`?

```go
package main

import "fmt"

func producer(ch chan<- int, n int) {
    defer close(ch) // только отправитель закрывает!
    for i := 0; i < n; i++ {
        ch <- i
    }
}

func main() {
    ch := make(chan int, 5)
    go producer(ch, 5)

    // range автоматически завершается при close(ch)
    for v := range ch {
        fmt.Println(v)
    }

    // Чтение из закрытого канала:
    v, ok := <-ch
    fmt.Println(v, ok) // 0 false — zero value + сигнал закрытия
}
```

**Правила закрытия канала:**
- Закрывать может только **один отправитель** (panic при повторном close)
- Никогда не закрывай канал со стороны получателя
- Никогда не закрывай, если несколько отправителей — используй WaitGroup + single closer

> 💡 Подсказка: запись в закрытый канал вызывает **panic**. Это сделано намеренно: закрытие = сигнал "данных больше не будет", попытка отправить после = программная ошибка.

### Задание 4. select
1. `select` с `default` — non-blocking send/receive; с таймаутом через `time.After`.

```go
package main

import (
    "context"
    "fmt"
    "time"
)

func main() {
    ch := make(chan int, 1)

    // Non-blocking receive с default
    select {
    case v := <-ch:
        fmt.Println("получено:", v)
    default:
        fmt.Println("канал пуст, не блокируем")
    }

    // Таймаут
    ch2 := make(chan string)
    go func() {
        time.Sleep(2 * time.Second)
        ch2 <- "результат"
    }()

    select {
    case result := <-ch2:
        fmt.Println("успех:", result)
    case <-time.After(1 * time.Second):
        fmt.Println("таймаут!")
    }

    // Отмена через context
    ctx, cancel := context.WithTimeout(context.Background(), 500*time.Millisecond)
    defer cancel()

    select {
    case v := <-ch:
        fmt.Println("данные:", v)
    case <-ctx.Done():
        fmt.Println("отменено:", ctx.Err())
    }
}
```

> 💡 Подсказка: `time.After` каждый раз создаёт новый timer, который не освобождается до срабатывания. В hot loop используй `time.NewTimer` с `defer timer.Stop()`.

### Задание 5. Fan-out / fan-in
1. Раздай работу из одного канала N воркерам, собери результаты в один канал merge.

```go
package main

import (
    "fmt"
    "sync"
)

// pipeline: генератор → [воркер1, воркер2, воркер3] → merge → sink

func generate(nums ...int) <-chan int {
    out := make(chan int)
    go func() {
        defer close(out)
        for _, n := range nums {
            out <- n
        }
    }()
    return out
}

// Fan-out: один input → N выходных каналов
func fanOut(in <-chan int, workers int) []<-chan int {
    outs := make([]<-chan int, workers)
    for i := range outs {
        out := make(chan int)
        outs[i] = out
        go func(dst chan<- int) {
            defer close(dst)
            for v := range in {
                dst <- v * v // обработка
            }
        }(out)
    }
    return outs
}

// Fan-in: N входных каналов → один выходной
func fanIn(channels ...<-chan int) <-chan int {
    var wg sync.WaitGroup
    merged := make(chan int)

    output := func(ch <-chan int) {
        defer wg.Done()
        for v := range ch {
            merged <- v
        }
    }

    wg.Add(len(channels))
    for _, ch := range channels {
        go output(ch)
    }

    go func() {
        wg.Wait()
        close(merged)
    }()

    return merged
}

func main() {
    gen := generate(1, 2, 3, 4, 5, 6, 7, 8)
    workers := fanOut(gen, 3) // 3 воркера
    results := fanIn(workers...)

    for v := range results {
        fmt.Println(v)
    }
}
```

> 💡 Подсказка: при fan-out через **один общий канал** (все воркеры читают из одного `in`) Go гарантирует, что каждое значение получит ровно один воркер — планировщик балансирует автоматически.

### Задание 6. Контекст отмены
1. Закрой pipeline при `ctx.Done()` — паттерн «done channel».

```go
package main

import (
    "context"
    "fmt"
    "time"
)

func producer(ctx context.Context) <-chan int {
    out := make(chan int)
    go func() {
        defer close(out)
        i := 0
        for {
            select {
            case <-ctx.Done():
                fmt.Println("producer: отменён")
                return
            case out <- i:
                i++
                time.Sleep(100 * time.Millisecond)
            }
        }
    }()
    return out
}

func consumer(ctx context.Context, in <-chan int) {
    for {
        select {
        case <-ctx.Done():
            fmt.Println("consumer: отменён")
            return
        case v, ok := <-in:
            if !ok {
                fmt.Println("consumer: канал закрыт")
                return
            }
            fmt.Println("consumer: получено", v)
        }
    }
}

func main() {
    ctx, cancel := context.WithTimeout(context.Background(), 350*time.Millisecond)
    defer cancel()

    ch := producer(ctx)
    consumer(ctx, ch)
}
```

**Паттерн done channel** (без context, для низкоуровневого кода):
```go
done := make(chan struct{})
defer close(done) // сигнал всем горутинам завершиться

go func() {
    select {
    case <-done:
        return
    case ch <- value:
    }
}()
```

### Задание 7. Ошибки по каналам
1. Отдельный канал ошибок или структура `Result{T; err}` — плюсы/минусы.

```go
// Паттерн 1: отдельный канал ошибок
type Worker struct {
    Results chan string
    Errors  chan error
}

// Паттерн 2: Result struct (предпочтительно)
type Result[T any] struct {
    Value T
    Err   error
}

func process(ids []int) <-chan Result[string] {
    out := make(chan Result[string])
    go func() {
        defer close(out)
        for _, id := range ids {
            if id < 0 {
                out <- Result[string]{Err: fmt.Errorf("invalid id: %d", id)}
                continue
            }
            out <- Result[string]{Value: fmt.Sprintf("item-%d", id)}
        }
    }()
    return out
}

func main() {
    for res := range process([]int{1, -2, 3}) {
        if res.Err != nil {
            fmt.Println("ошибка:", res.Err)
            continue
        }
        fmt.Println("успех:", res.Value)
    }
}
```

| Подход | Плюсы | Минусы |
|---|---|---|
| Отдельный канал ошибок | простота select | нужно drain оба канала, синхронизация сложнее |
| `Result[T]` struct | единый поток данных, легко range | небольшой overhead на каждое значение |
| `errgroup` | автоматический cancel, WaitGroup | только первая ошибка |

### Задание 8. Антипаттерн
1. Использование `chan int` для каждого счётчика вместо `atomic` — когда канал избыточен.

```go
// ПЛОХО: канал как счётчик
func badCounter() {
    ch := make(chan int, 1)
    ch <- 0

    go func() {
        v := <-ch
        ch <- v + 1 // медленно: 2 операции на канале vs 1 atomic
    }()
}

// ХОРОШО: atomic для простого счётчика
func goodCounter() {
    var counter atomic.Int64
    go func() {
        counter.Add(1) // одна атомарная операция
    }()
}
```

Канал избыточен, когда:
- Нужен просто счётчик/флаг → используй `atomic`
- Нет необходимости в синхронизации между горутинами → просто локальная переменная
- Передача ownership не нужна → mutex или atomic

### Задание 9. Лучшие практики
1. Не закрывай канал, если несколько отправителей — используй `sync.WaitGroup` + single closer или `errgroup`.

```go
package main

import (
    "fmt"
    "sync"
)

func main() {
    ch := make(chan int)
    var wg sync.WaitGroup

    // Несколько отправителей — НИКТО из них не закрывает канал
    for i := 0; i < 5; i++ {
        wg.Add(1)
        go func(id int) {
            defer wg.Done()
            ch <- id * 10
        }(i)
    }

    // Единый closer — отдельная горутина
    go func() {
        wg.Wait()
        close(ch) // безопасно: только этот closer закрывает
    }()

    for v := range ch {
        fmt.Println(v)
    }
}
```

### Задание 10. Сводка

**Decision tree: когда канал, когда mutex, когда atomic**

```
Нужна передача данных между горутинами?
  ├── ДА → Нужна синхронизация по значению? → CHANNEL
  └── НЕТ → Нужна защита shared state?
              ├── ДА → Много читателей, редко пишем? → RWMutex
              │        Иначе → Mutex
              └── НЕТ → Простой счётчик/флаг? → atomic.Int64 / atomic.Bool
                         Снимок конфигурации? → atomic.Value
                         Сложный инвариант? → Mutex (не atomic!)
```

**Правила выбора:**
1. `atomic` — только для одного значения, без зависимостей между несколькими полями
2. `channel` — когда данные "переходят" от одной горутины к другой (ownership transfer)
3. `mutex` — когда несколько горутин разделяют структуру данных
4. `context` — для отмены и дедлайнов между горутинами

---

## Полезные ссылки

- [Go Blog: Go Concurrency Patterns](https://go.dev/blog/pipelines)
- [Go Blog: Advanced Go Concurrency Patterns](https://go.dev/blog/advanced-go-concurrency-patterns)
- [Go Tour: Channels](https://tour.golang.org/concurrency/2)
- [Effective Go: Channels](https://go.dev/doc/effective_go#channels)
- [golang.org/x/sync/errgroup](https://pkg.go.dev/golang.org/x/sync/errgroup)

---

## Чекпоинты готовности

- [ ] Объясняю семантику закрытия канала
- [ ] Строю pipeline и fan-out/in
- [ ] Использую `select` с отменой
- [ ] Передаю ошибки без гонок
- [ ] Не злоупотребляю каналами для простого состояния
