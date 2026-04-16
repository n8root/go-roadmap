# 03. Work stealing и блокировки

## Цель
Понять, зачем P крадёт работу у других P; как ведёт себя планировщик при блокировках на mutex, channel, syscall.

---

## Задания

### Задание 1. Work stealing
1. Объясни, зачем половина локальной очереди переносится при steal и как это балансирует нагрузку.

**Work stealing** — алгоритм балансировки нагрузки в Go scheduler:

```
Ситуация: P0 пуста, P1 загружена

  P0 (idle)          P1 (busy)
  LRQ: []            LRQ: [G3, G4, G5, G6, G7, G8]
  M0 ищет работу     M1 выполняет G2

  Шаг 1: M0 проверяет global queue → пусто
  Шаг 2: M0 крадёт у P1 ПОЛОВИНУ очереди

  P0 (active)        P1 (less busy)
  LRQ: [G3, G4, G5]  LRQ: [G6, G7, G8]
  M0 выполняет G3    M1 продолжает G2
```

Почему **половина**, а не одна? Перенос одной G минимизирует данные, но половина даёт P0 запас работы без необходимости немедленно красть снова. Компромисс между latency первой G и overhead повторных краж.

> 💡 Подсказка: порядок поиска работы у M: 1) локальная LRQ, 2) global queue, 3) netpoller, 4) steal у случайного P. Это важно для понимания latency.

### Задание 2. Справедливость
1. Почему GOMAXPROCS не гарантирует «идеальную» справедливость между независимыми процессами ОС?

`GOMAXPROCS` управляет числом **логических P внутри процесса**, но планировщик ОС управляет **OS threads (M)**. Если система загружена другими процессами, ОС может реже давать время слоты нашим M. Кроме того:
- Work stealing неравномерен: P с коротким временем выполнения G получает больше "поворотов"
- Timer goroutines могут непредсказуемо вытеснять вычислительные горутины
- NUMA-топология: кража с дальнего NUMA узла значительно дороже локальной

### Задание 3. Блокировка на mutex
1. Напиши два бенчмарка: высокая конкуренция на `mutex` vs `atomic` — сравни профили.

```go
package bench_test

import (
    "sync"
    "sync/atomic"
    "testing"
)

// Бенчмарк mutex counter
var mu sync.Mutex
var counterMu int64

func BenchmarkMutexCounter(b *testing.B) {
    b.RunParallel(func(pb *testing.PB) {
        for pb.Next() {
            mu.Lock()
            counterMu++
            mu.Unlock()
        }
    })
}

// Бенчмарк atomic counter
var counterAtomic atomic.Int64

func BenchmarkAtomicCounter(b *testing.B) {
    b.RunParallel(func(pb *testing.PB) {
        for pb.Next() {
            counterAtomic.Add(1)
        }
    })
}
```

Запуск и сравнение:
```bash
go test -bench=. -benchtime=5s -cpu=1,2,4,8 ./...
```

Ожидаемые результаты (ориентировочные):
```
BenchmarkMutexCounter-1    ~100 ns/op
BenchmarkMutexCounter-8    ~400 ns/op  (contention растёт с числом CPU)

BenchmarkAtomicCounter-1   ~10 ns/op
BenchmarkAtomicCounter-8   ~25 ns/op   (масштабируется значительно лучше)
```

> 💡 Подсказка: добавь профилирование mutex через `runtime.SetMutexProfileFraction(1)` и запусти `go test -bench=BenchmarkMutex -mutexprofile=mutex.pprof`, затем `go tool pprof mutex.pprof`.

### Задание 4. Блокировка на канале
1. Горутина ждёт на пустом channel receive — где она находится с точки зрения scheduler (ожидание, не занимает CPU)?

```
G вызывает <-ch (канал пуст):

  G: running → waiting (планировщик убирает G с M)
  M: освобождается, берёт следующую G из LRQ
  
  channel внутри хранит список waiters (G):
  ch.recvq = [G1, G3, G7, ...]  // очередь ожидателей

  Когда отправитель делает ch <- val:
  G1 пробуждается → runnable → помещается в LRQ
  M получает G1 и продолжает выполнение
```

Ключевой момент: заблокированная на channel горутина **не потребляет CPU** и **не блокирует OS thread**. Это кардинально отличается от busy-wait цикла (`for {}` без yield).

### Задание 5. `runtime.Gosched`
1. Когда уместен явный yield — почти никогда в прикладном коде; пример из тестов/рантайма.

`runtime.Gosched()` передаёт управление другим горутинам без блокировки текущей. Текущая G переходит в `runnable` и помещается в конец очереди.

```go
// Редкий легитимный пример: tight loop без function calls
// (до Go 1.14 без async preemption такой цикл мог заблокировать P)
func spinWait(ready *int32) {
    for atomic.LoadInt32(ready) == 0 {
        runtime.Gosched() // позволяем другим горутинам работать
    }
}

// Современная альтернатива (предпочтительно):
func betterWait(ch <-chan struct{}) {
    <-ch // планировщик сам переключится, Gosched не нужен
}
```

В тестах `Gosched` иногда используют для создания race conditions в тестах планировщика или для проверки что конкурентный код корректен при переключениях.

> 💡 Подсказка: с Go 1.14 async preemption делает `Gosched` почти ненужным в прикладном коде. Если хочется yield — лучше использовать `time.Sleep(0)` или канал.

### Задание 6. `runtime.LockOSThread` + blocking
1. Сценарий cgo/блокирующего вызова — почему может понадобиться отдельный M.

```go
package main

// #include <pthread.h>
// void set_thread_name(const char* name) { /* pthread_setname_np(...) */ }
import "C"
import "runtime"

func callWithThreadLocalState() {
    // LockOSThread гарантирует, что эта горутина всегда
    // выполняется на ОДНОМ и том же OS thread
    runtime.LockOSThread()
    defer runtime.UnlockOSThread()

    // C-функция использует pthread_specific (thread-local storage)
    // Без LockOSThread горутина могла бы переехать на другой M
    // и TLS-данные оказались бы на другом thread
    C.set_thread_name(C.CString("worker"))
    
    // ... остальной CGo код
}
```

Влияние на scheduler:
- M с `LockOSThread` **не может** брать другие горутины
- Если такая горутина блокируется — рантайм создаёт **новый M** для P
- Злоупотребление может привести к O(N) OS threads

### Задание 7. Fairness каналов
1. Очередь ожидателей на channel — FIFO для waiters; как это влияет на латентность?

Channel использует **FIFO-очередь** для waiters: первая заблокировавшаяся горутина получит значение первой. Это предотвращает голодание, но может увеличить среднюю латентность если "медленный" waiter стоит первым.

```go
// Демонстрация FIFO семантики
ch := make(chan int)

// G1, G2, G3 блокируются в порядке запуска
go func() { v := <-ch; fmt.Println("G1 got", v) }() // получит первым
go func() { v := <-ch; fmt.Println("G2 got", v) }()
go func() { v := <-ch; fmt.Println("G3 got", v) }()

time.Sleep(time.Millisecond) // даём горутинам заблокироваться

ch <- 10 // → G1
ch <- 20 // → G2
ch <- 30 // → G3
```

> 💡 Подсказка: для задач с разными приоритетами используй несколько каналов и `select`, а не единственный FIFO-канал.

### Задание 8. Starvation
1. Редкие случаи голодания на mutex в старых версиях — ознакомься с улучшениями в release notes.

До Go 1.9 `sync.Mutex` мог вызывать **starvation**: если G1 постоянно захватывает и освобождает mutex быстрее, чем планировщик успевает переключить на ожидающую G2, то G2 может ждать очень долго.

Начиная с **Go 1.9** mutex имеет два режима:
- **Normal mode**: горутины конкурируют за mutex в порядке FIFO, но новопробуждённая G конкурирует с текущими running G (может проиграть)
- **Starvation mode**: если G ждала > 1мс, mutex переходит в starvation mode — следующий unlock напрямую передаёт mutex первой в очереди G, bypass spinning

```go
// Тест на голодание (упрощённо)
var mu sync.Mutex
var count int

// Быстрый захватчик
go func() {
    for i := 0; i < 1_000_000; i++ {
        mu.Lock()
        count++
        mu.Unlock()
    }
}()

// Медленный — в старых Go мог ждать очень долго
go func() {
    time.Sleep(time.Millisecond)
    mu.Lock()
    defer mu.Unlock()
    fmt.Println("finally got the lock, count =", count)
}()
```

### Задание 9. Практика
1. Профилируй `mutex` profile через `runtime.SetMutexProfileFraction` (опционально).

```go
package main

import (
    "net/http"
    _ "net/http/pprof"
    "runtime"
    "sync"
)

func main() {
    // Включаем mutex профилирование (1 = каждый event)
    runtime.SetMutexProfileFraction(1)

    var mu sync.Mutex
    var shared map[string]int = make(map[string]int)

    http.HandleFunc("/update", func(w http.ResponseWriter, r *http.Request) {
        mu.Lock()
        shared["key"]++
        mu.Unlock()
    })

    // Профиль доступен по: GET /debug/pprof/mutex
    http.ListenAndServe(":6060", nil)
}
```

```bash
# Снять mutex profile
go tool pprof http://localhost:6060/debug/pprof/mutex

# В интерактивном режиме:
(pprof) top10        # топ функций по contention
(pprof) web          # граф (требует graphviz)
```

### Задание 10. Сводка

**Таблица: тип блокировки → влияние на M/P/G**

| Тип блокировки | G состояние | P | M | CPU |
|---|---|---|---|---|
| Blocking syscall (файл/сеть) | waiting | **отвязывается** от M | блокирован в ядре | новый M берёт P |
| Сетевой I/O (epoll) | waiting | остаётся у M | **освобождается** | нет waste |
| `sync.Mutex` (занят) | waiting | остаётся у M | **освобождается** | нет waste |
| `channel` receive (пусто) | waiting | остаётся у M | **освобождается** | нет waste |
| Busy-wait (`for {}`) | running | занят | занят | **100% CPU waste** |
| `runtime.Gosched()` | runnable | освобождается | берёт следующую G | минимальный overhead |

> 💡 Подсказка: только блокирующий syscall на обычном файловом дескрипторе может привести к неограниченному росту OS threads. Сетевой I/O через netpoller этой проблемы не имеет.

---

## Полезные ссылки

- [Go scheduler: Work stealing (исходники runtime/proc.go)](https://github.com/golang/go/blob/master/src/runtime/proc.go)
- [sync.Mutex starvation mode — Go 1.9 release notes](https://go.dev/doc/go1.9#sync)
- [runtime.SetMutexProfileFraction docs](https://pkg.go.dev/runtime#SetMutexProfileFraction)
- [Go Memory Model](https://go.dev/ref/mem)
- [Scheduling In Go: Part II - Go Scheduler (William Kennedy)](https://www.ardanlabs.com/blog/2018/08/scheduling-in-go-part2.html)

---

## Чекпоинты готовности

- [ ] Объясняю work stealing интуитивно
- [ ] Различаю ожидание на channel и spin на CPU
- [ ] Понимаю последствия LockOSThread
- [ ] Связываю mutex contention с профилированием
- [ ] Знаю ограничения «справедливости» планировщика
