# 08. pprof, execution trace, race detector

## Цель
Доказывать гипотезы о поведении планировщика и горутин инструментами: CPU/heap/mutex profile, `go tool trace`, `-race`.

---

## Задания

### Задание 1. CPU profile
1. Запусти HTTP-сервер с нагрузкой `hey`/`wrk`; снимай `curl http://localhost:6060/debug/pprof/profile?seconds=30` или `pprof` из кода.

**Настройка pprof эндпоинта** (достаточно одного импорта):

```go
package main

import (
    "fmt"
    "net/http"
    _ "net/http/pprof" // side-effect import: регистрирует /debug/pprof/* роуты
    "time"
)

func heavyWork(w http.ResponseWriter, r *http.Request) {
    // Симуляция CPU-bound работы
    result := 0
    for i := 0; i < 10_000_000; i++ {
        result += i * i
    }
    fmt.Fprintf(w, "result: %d\n", result)
}

func main() {
    // Основной сервис
    mux := http.NewServeMux()
    mux.HandleFunc("/work", heavyWork)
    go http.ListenAndServe(":8080", mux)

    // pprof эндпоинт на отдельном порту (НЕ открывай в интернет!)
    go http.ListenAndServe(":6060", nil) // nil = DefaultServeMux с pprof роутами

    fmt.Println("server started. pprof: http://localhost:6060/debug/pprof/")
    time.Sleep(time.Hour)
}
```

**Доступные эндпоинты** после импорта `net/http/pprof`:
```
GET /debug/pprof/           — список всех профилей
GET /debug/pprof/profile    — CPU profile (по умолчанию 30с)
GET /debug/pprof/heap       — heap allocation profile
GET /debug/pprof/goroutine  — stack traces всех горутин
GET /debug/pprof/mutex      — mutex contention profile
GET /debug/pprof/block      — блокировки на channel/mutex
GET /debug/pprof/trace      — execution trace (короткий)
```

**Пошаговая сессия CPU профилирования**:
```bash
# Шаг 1: запусти нагрузку в фоне
hey -n 100000 -c 50 http://localhost:8080/work &

# Шаг 2: сними CPU профиль (30 секунд)
go tool pprof http://localhost:6060/debug/pprof/profile?seconds=30
# ИЛИ сохрани файл:
curl -o cpu.pprof "http://localhost:6060/debug/pprof/profile?seconds=30"

# Шаг 3: анализ в интерактивном режиме
go tool pprof cpu.pprof

# Основные команды в pprof REPL:
(pprof) top10          # топ 10 функций по CPU
(pprof) top10 -cum     # по cumulative time (включая вызываемые)
(pprof) list heavyWork # исходный код с аннотацией hotspots
(pprof) web            # граф в браузере (требует graphviz: apt install graphviz)
(pprof) svg > graph.svg # сохранить граф

# Шаг 4: веб-интерфейс (рекомендуется)
go tool pprof -http=:8090 cpu.pprof
# Открой http://localhost:8090 — flame graph, граф вызовов, исходник
```

> 💡 Подсказка: Flame Graph (View → Flame Graph в веб-интерфейсе) — самый интуитивный способ найти hotspots. Широкие "полки" = много CPU времени в этой функции.

### Задание 2. Heap
1. Найди топ аллокаций — оптимизируй одну функцию, сравни `alloc_space`.

```bash
# Heap profile: что аллоцировано прямо сейчас (inuse_space)
go tool pprof http://localhost:6060/debug/pprof/heap

# Heap profile: всё что было аллоцировано (alloc_space) — для поиска мусора
go tool pprof -alloc_space http://localhost:6060/debug/pprof/heap

# В pprof REPL:
(pprof) top10          # топ аллокаторов
(pprof) list handler   # строки кода с количеством аллокаций
```

Пример кода с лишними аллокациями и его оптимизация:
```go
// До оптимизации: fmt.Sprintf аллоцирует каждый раз
func buildKey(userID int, sessionID string) string {
    return fmt.Sprintf("user:%d:sess:%s", userID, sessionID) // 1 alloc
}

// После: strings.Builder с sync.Pool
var builderPool = sync.Pool{New: func() any { return &strings.Builder{} }}

func buildKeyFast(userID int, sessionID string) string {
    b := builderPool.Get().(*strings.Builder)
    b.Reset()
    b.WriteString("user:")
    b.WriteString(strconv.Itoa(userID))
    b.WriteString(":sess:")
    b.WriteString(sessionID)
    result := b.String()
    builderPool.Put(b)
    return result // 0 allocs (кроме результирующей строки)
}
```

### Задание 3. Mutex profile
1. `runtime.SetMutexProfileFraction(1)` — найди горячий mutex.

```go
package main

import (
    "net/http"
    _ "net/http/pprof"
    "runtime"
)

func main() {
    // Включить mutex профилирование
    // 1 = профилировать каждое событие (дорого, только для отладки)
    // 10 = каждое 10-е событие (компромисс)
    runtime.SetMutexProfileFraction(10)

    // Также включить block профиль (блокировки на channel)
    runtime.SetBlockProfileRate(1) // наносекунды (1 = все события)

    http.ListenAndServe(":6060", nil)
}
```

```bash
# Mutex profile
go tool pprof http://localhost:6060/debug/pprof/mutex
(pprof) top10    # функции с наибольшим mutex contention

# Block profile (блокировки на channel, sync.WaitGroup, etc.)
go tool pprof http://localhost:6060/debug/pprof/block
(pprof) top10
```

### Задание 4. Execution trace
1. `go test -trace=trace.out` или `trace.Start` в `main`; `go tool trace trace.out` — изучи goroutine analysis, scheduler latency.

**Запись execution trace в коде**:
```go
package main

import (
    "os"
    "runtime/trace"
    "time"
)

func main() {
    // Открыть файл для записи trace
    f, err := os.Create("trace.out")
    if err != nil {
        panic(err)
    }
    defer f.Close()

    // Начать запись
    if err := trace.Start(f); err != nil {
        panic(err)
    }
    defer trace.Stop() // ВАЖНО: Stop записывает финальные данные

    // Код программы...
    doWork()
    time.Sleep(time.Second)
}
```

**Запуск через тесты** (самый удобный способ):
```bash
go test -trace=trace.out -run TestMyFeature ./...
go tool trace trace.out
```

**Что смотреть в `go tool trace`**:

```
Разделы веб-интерфейса trace:
├── View trace                    — временная шкала: горутины, GC, syscall
│   ├── Goroutines (G)            — синие блоки = работа, красные = preempted
│   ├── Heap                      — размер heap во времени
│   └── Threads (M)               — OS threads, syscall (жёлтые)
├── Goroutine analysis            — время работы/ожидания каждой горутины
│   ├── Execution time            — реальное CPU время
│   ├── Network wait              — ожидание сети (netpoller)
│   ├── Sync block                — ожидание mutex/channel
│   └── Scheduler wait            — ожидание в run queue!
└── User-defined tasks            — trace.NewTask / trace.Log аннотации
```

**Как добавить аннотации в trace**:
```go
import "runtime/trace"

func processOrder(ctx context.Context, orderID int) {
    ctx, task := trace.NewTask(ctx, "processOrder")
    defer task.End()

    trace.Log(ctx, "orderID", strconv.Itoa(orderID))

    trace.WithRegion(ctx, "validate", func() {
        validateOrder(orderID)
    })

    trace.WithRegion(ctx, "save", func() {
        saveOrder(orderID)
    })
}
```

> 💡 Подсказка: "Scheduler wait" в goroutine analysis — время, которое горутина провела в run queue ожидая свободного P. Большое значение = перегруженный планировщик или слишком мало P.

### Задание 5. Goroutine profile
1. `debug/pprof/goroutine` — найди зависшие горутины в блокировке на channel.

```bash
# Полный дамп всех горутин
curl http://localhost:6060/debug/pprof/goroutine?debug=2

# Или через pprof
go tool pprof http://localhost:6060/debug/pprof/goroutine
(pprof) top    # топ по числу горутин в одном состоянии
(pprof) traces # полные стектрейсы
```

Пример вывода с заблокированными горутинами:
```
goroutine 47 [chan receive, 3 minutes]:
main.leakyHandler.func1()
    /home/user/app/main.go:42 +0x28
created by main.leakyHandler
    /home/user/app/main.go:39 +0x6c

goroutine 48 [chan receive, 3 minutes]:
main.leakyHandler.func1()
    /home/user/app/main.go:42 +0x28
...
# 1000 горутин в одном и том же месте = очевидная утечка
```

Ключевые состояния горутин в дампе:
- `[running]` — выполняется прямо сейчас
- `[chan receive]` — ждёт значение из канала
- `[chan send]` — ждёт когда канал освободится
- `[select]` — ждёт в select
- `[semacquire]` — ждёт mutex или semaphore
- `[sleep]` — в `time.Sleep`

### Задание 6. Race
1. Прогон `-race` в тестах и на бинарнике (медленнее) — когда достаточно тестов?

**Пример гонки данных**, которую обнаруживает `-race`:

```go
package main

import (
    "fmt"
    "sync"
)

// ГОНКА: map без синхронизации
func raceExample() {
    m := make(map[string]int)
    var wg sync.WaitGroup

    for i := 0; i < 10; i++ {
        wg.Add(1)
        go func(n int) {
            defer wg.Done()
            m["key"] = n    // ГОНКА: конкурентная запись в map
            _ = m["key"]    // ГОНКА: конкурентное чтение
        }(i)
    }
    wg.Wait()
    fmt.Println(m)
}

func main() {
    raceExample()
}
```

```bash
# Race detector обнаружит:
go run -race main.go

# Вывод:
==================
WARNING: DATA RACE
Write at 0x00c000104180 by goroutine 8:
  main.raceExample.func1()
      /home/user/main.go:14 +0x44

Previous write at 0x00c000104180 by goroutine 7:
  main.raceExample.func1()
      /home/user/main.go:14 +0x44

Goroutine 8 (running) created at:
  main.raceExample()
      /home/user/main.go:11 +0x88
==================
```

**Стратегия использования `-race`**:
```bash
# В тестах (рекомендуется всегда в CI):
go test -race ./...

# При сборке бинарника (примерно 2-10x медленнее, 5-10x больше памяти):
go build -race -o server_race .

# В production: НЕ рекомендуется (overhead), но иногда полезно кратковременно
GORACE="log_path=/tmp/race strip_path_prefix=/home/user" ./server_race
```

> 💡 Подсказка: `-race` обнаруживает только те гонки, которые реально произошли при выполнении. 100% покрытие тестами с `-race` не гарантирует отсутствие гонок — только вероятностная проверка. Для exhaustive проверки используй formal verification (редко практично).

### Задание 7. fgprof (опционально)
1. Ознакомься с wall-clock профилированием для ожидания I/O.

Стандартный CPU pprof профилирует только **on-CPU** время. Горутины, ожидающие I/O, mutex или channel, **не появляются** в CPU profile.

```go
import "github.com/felixge/fgprof"

func main() {
    // fgprof: wall-clock профиль (on-CPU + off-CPU)
    http.DefaultServeMux.Handle("/debug/fgprof", fgprof.Handler())
    go http.ListenAndServe(":6060", nil)
}
```

```bash
go install github.com/felixge/fgprof/cmd/fgprof@latest

# Снять wall-clock профиль
fgprof -seconds 10 -output fgprof.pprof http://localhost:6060/debug/fgprof
go tool pprof -http=:8090 fgprof.pprof
```

**Когда нужен fgprof**:
- CPU profile показывает маленькую нагрузку, но latency высокая
- Подозрение на ожидание I/O, locks, или внешних сервисов
- Нужно понять где горутины тратят wall-clock время, а не только CPU

### Задание 8. Сравнение до/после
1. Сохрани pprof до оптимизации — сравни через `pprof -base`.

```bash
# Снять профиль ДО оптимизации
curl -o before.pprof "http://localhost:6060/debug/pprof/profile?seconds=30"

# Внести изменения в код, перезапустить сервер

# Снять профиль ПОСЛЕ
curl -o after.pprof "http://localhost:6060/debug/pprof/profile?seconds=30"

# Сравнить: base = before, сравниваем с after
go tool pprof -base before.pprof after.pprof
(pprof) top    # отрицательные значения = улучшение, положительные = регрессия
(pprof) web    # граф разницы

# Для heap: сравнение аллокаций
go tool pprof -base before_heap.pprof after_heap.pprof
```

**Сравнение бенчмарков через benchstat**:
```bash
# Запустить бенчмарки N раз (статистическая достоверность)
go test -bench=BenchmarkHandler -benchmem -count=10 ./... > before.txt

# После оптимизации
go test -bench=BenchmarkHandler -benchmem -count=10 ./... > after.txt

# Сравнение с p-value
go install golang.org/x/perf/cmd/benchstat@latest
benchstat before.txt after.txt
```

Пример вывода `benchstat`:
```
name            old time/op    new time/op    delta
Handler           2.34ms ± 3%    0.89ms ± 2%  -61.97%  (p=0.000 n=10+10)
Handler/alloc     1.23ms ± 5%    0.31ms ± 3%  -74.80%  (p=0.000 n=10+10)

name            old allocs/op  new allocs/op  delta
Handler             234 ± 0%        45 ± 0%   -80.77%  (p=0.000 n=10+10)

name            old bytes/op   new bytes/op   delta
Handler          48.2kB ± 1%    9.8kB ± 2%   -79.67%  (p=0.000 n=10+10)
```

> 💡 Подсказка: `p=0.000` = высокая достоверность. `n=10+10` = 10 прогонов до и после. Правило: если `p > 0.05` или доверительные интервалы перекрываются — изменение статистически незначимо, нужно больше прогонов.

### Задание 9. Лучшие практики
1. Не оптимизируй без профиля; не верь одному бенчмарку на ноутбуке под питанием от батареи.

**Чеклист профилирования:**

1. **Измерь сначала, оптимизируй потом**: без профиля 80% усилий тратится на не-hotspot код
2. **Воспроизводимые условия**: бенчмарки на одном железе, без других нагрузок, от сети питания
3. **Статистика**: `benchstat` с `-count=10+`, а не один запуск
4. **Реалистичная нагрузка**: production-like данные, не синтетические микробенчмарки
5. **Один параметр за раз**: меняй одну вещь, измеряй, потом следующую
6. **Профиль = доказательство**: commit message должен содержать "benchstat показал -X%"

```bash
# Золотое правило: всегда прогревай benchmark
go test -bench=. -benchmem -count=3 -benchtime=3s ./...
#                             ^                   ^
#               статистика              достаточно времени
```

### Задание 10. Итоговый кейс
1. Возьми маленький сервис: построй trace, найди длинную блокировку или неожиданное ожидание, исправь, приложи скрин/описание до-после.

**Пошаговый workflow оптимизации сервиса:**

```bash
# 1. Запусти сервис с pprof
go run -race main.go

# 2. Нагрузи сервис
hey -n 50000 -c 100 http://localhost:8080/api/users

# 3. Собери данные профилирования
curl -o cpu.pprof "http://localhost:6060/debug/pprof/profile?seconds=30"
curl -o heap.pprof "http://localhost:6060/debug/pprof/heap"
curl -o goroutine.pprof "http://localhost:6060/debug/pprof/goroutine"

# 4. Запись execution trace (кратковременно)
curl -o trace.out "http://localhost:6060/debug/pprof/trace?seconds=5"

# 5. Анализ
go tool pprof -http=:8091 cpu.pprof      # CPU flame graph
go tool pprof -http=:8092 heap.pprof     # heap аллокации
go tool trace trace.out                   # goroutine analysis

# 6. Найди проблему, исправь, повтори шаги 2-5

# 7. Сравни результаты
benchstat before.txt after.txt
go tool pprof -base before_cpu.pprof after_cpu.pprof
```

**Типичные находки при профилировании:**
- `encoding/json.Marshal` в hot path → используй `easyjson` или `sonic`
- `fmt.Sprintf` для логов → `zap.Logger` с zero-allocation
- `http.Get` без пула соединений → `http.Client` с настроенным `Transport`
- `sync.Mutex` на каждый запрос → `sync.RWMutex` или sharding
- Горутины в `chan receive` → утечка, исправить через context

---

## Полезные ссылки

- [net/http/pprof package docs](https://pkg.go.dev/net/http/pprof)
- [Go Blog: Profiling Go Programs](https://go.dev/blog/pprof)
- [go tool trace документация](https://pkg.go.dev/runtime/trace)
- [fgprof: wall-clock profiler](https://github.com/felixge/fgprof)
- [benchstat: статистическое сравнение бенчмарков](https://pkg.go.dev/golang.org/x/perf/cmd/benchstat)

---

## Чекпоинты готовности

- [ ] Снимаю и читаю CPU/heap/mutex pprof
- [ ] Использую execution trace для задержек планировщика
- [ ] Интерпретирую goroutine profile
- [ ] Регулярно включаю `-race` в CI
- [ ] Сравниваю профили до и после изменений
