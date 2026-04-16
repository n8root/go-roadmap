# 07. Вытеснение, GC и stop-the-world (обзор)

## Цель
Понимать кооперативное/вытесняющее планирование горутин, влияние STW на латентность, триггеры GC; связь с `GOGC`.

---

## Задания

### Задание 1. История preemption
1. Кратко: до какой версии Go длинные циклы без функций могли блокировать другие G на том же P и почему сейчас лучше?

До **Go 1.14** планировщик был **кооперативным**: горутина могла быть вытеснена только в точках вызова функций (function call preemption points). Длинный цикл без вызовов функций мог «захватить» P на неограниченное время:

```go
// До Go 1.14: этот код мог заблокировать планировщик на целом P
func infiniteLoop() {
    for {
        // нет вызовов функций → нет точек вытеснения
        // другие горутины на том же P ГОЛОДАЮТ
        i++
    }
}
```

Начиная с **Go 1.14** введён **асинхронный preemption** (async preemption): `sysmon` посылает сигнал `SIGURG` на OS thread, который прерывает выполнение горутины в произвольном месте и даёт управление планировщику. Теперь даже плотный цикл прерывается каждые ~10 мс.

> 💡 Подсказка: команда `go tool trace` покажет goroutine preemption events. Ищи события `GoPreempt` — это async preemption в действии.

### Задание 2. Асинхронный preemption
1. Прочитай release notes о async preemption — зачем сигналы/лентап на уровне ОС?

Async preemption реализован через **SIGURG** (Unix) / **SetThreadContext** (Windows):

```
sysmon: обнаруживает G работающую >10мс без preemption
  → posix_signal(SIGURG) на соответствующий M
  
M: получает SIGURG
  → signal handler сохраняет регистры (как обычный context switch)
  → передаёт управление asyncPreempt()
  → планировщик решает: вернуть G или поставить другую
```

Почему SIGURG, а не другой сигнал? SIGURG исторически редко используется приложениями и не конфликтует с CGo-библиотеками. Он был выбран как "наименее вредный" сигнал для перехвата.

**Практическое следствие**: после Go 1.14 больше нет необходимости добавлять `runtime.Gosched()` в tight loops — планировщик сам позаботится о переключении.

### Задание 3. STW фазы GC
1. Назови фазы mark, mark termination, sweep — что из этого STW и зачем кратковременно останавливать мир?

Go использует **трёхцветный конкурентный mark-and-sweep GC**:

```
Фазы GC:

1. GC start (STW ~0.1мс):
   - Включение write barriers
   - Корневые объекты становятся серыми
   - Все горутины проверяют: нет ли у них "серых" указателей

2. Concurrent mark (параллельно с программой):
   - Mark workers сканируют heap (concurrently)
   - Write barrier отслеживает новые указатели (нет STW!)
   - Может занимать сотни миллисекунд

3. Mark termination (STW ~0.5мс):
   - Финальная проверка: все объекты либо белые (garbage) либо чёрные (live)
   - Подготовка к sweep
   - Flush write barrier buffers

4. Concurrent sweep (параллельно с программой):
   - Освобождение "белых" объектов (garbage)
   - Постепенно, по мере аллокаций (incremental sweep)
   - Нет STW!
```

**Почему нужен STW**: write barrier отслеживает изменения в heap, но в момент "mark termination" нужно убедиться, что ни одна горутина не может создать новую ссылку на "белый" объект. Без кратковременной остановки GC не может корректно завершить маркировку.

### Задание 4. GOGC
1. Эксперимент: увеличь `GOGC=500` на сервисе с большим heap — trade-off CPU vs память.

`GOGC` определяет **когда** запускается следующий GC:
```
следующий_GC = текущий_heap × (1 + GOGC/100)
```

- `GOGC=100` (по умолчанию): GC когда heap вырастет в 2 раза от live data
- `GOGC=200`: GC когда heap вырастет в 3 раза — реже GC, больше памяти
- `GOGC=500`: GC когда heap вырастет в 6 раз — очень редко, очень много памяти
- `GOGC=off`: никогда не запускать GC автоматически

```go
package main

import (
    "fmt"
    "os"
    "runtime"
    "runtime/debug"
    "time"
)

func main() {
    // Прочитать GOGC из переменной окружения
    gogc := os.Getenv("GOGC")
    fmt.Printf("GOGC=%s\n", gogc)

    // Текущие настройки GC
    stats := &runtime.MemStats{}
    runtime.ReadMemStats(stats)
    fmt.Printf("HeapAlloc: %d MB\n", stats.HeapAlloc/1024/1024)
    fmt.Printf("NumGC: %d\n", stats.NumGC)

    // Принудительный GC для сравнения
    start := time.Now()
    debug.FreeOSMemory() // GC + возврат памяти ОС
    fmt.Printf("GC took: %v\n", time.Since(start))
}
```

```bash
# Тест: одна и та же нагрузка с разными GOGC
GOGC=100 go run server.go &  # default: частый GC, меньше памяти
GOGC=400 go run server.go &  # редкий GC, больше памяти, лучше latency

# Сравни p99 latency и RSS (Resident Set Size)
```

> 💡 Подсказка: начиная с Go 1.19 появился `GOMEMLIMIT` — задаёт максимум памяти для heap. Это лучший способ ограничить память чем `GOGC`, т.к. GC ускоряется при приближении к лимиту.

### Задание 5. Latency и GC
1. `GODEBUG=gctrace=1` — интерпретируй строку лога (heap size, pause).

```bash
GODEBUG=gctrace=1 go run main.go 2>&1 | grep "^gc"
```

Пример строки вывода:
```
gc 12 @3.456s 2%: 0.12+45+0.23 ms clock, 0.49+12/34/0+0.92 ms cpu, 48->52->26 MB, 51 MB goal, 0 MB stacks, 0 MB globals, 8 P
```

Расшифровка:
```
gc 12          — номер GC цикла
@3.456s        — время от старта программы
2%             — доля CPU времени, занятого GC
0.12+45+0.23   — wall clock: STW_start + concurrent_mark + STW_end (мс)
0.49+12/34/0+0.92 — CPU time: STW_start + assist/background/idle + STW_end
48->52->26 MB  — heap: перед GC → пик → после (live objects)
51 MB goal     — целевой размер heap следующего GC (= 26 × GOGC/100 + 26)
8 P            — число процессоров
```

**Что смотреть в первую очередь**:
- `0.12+...+0.23 ms`: STW паузы — должны быть < 1 мс
- `48->52->26 MB`: если "после" растёт от цикла к циклу — утечка памяти
- `2%`: нагрузка GC на CPU — при > 10-20% стоит оптимизировать аллокации

### Задание 6. Ballast / huge heap (продвинуто)
1. Ознакомься с паттерном heap ballast — этичность и риски.

**Heap ballast** — намеренное выделение большого объекта для увеличения базового heap, что снижает частоту GC:

```go
package main

import "runtime"

func main() {
    // Ballast: 1 ГБ "мусора" который никогда не освобождается
    // Это обманывает GC: live data = 1ГБ + реальные данные
    // GOGC=100 → следующий GC при heap = 2ГБ (вместо реального ~100МБ × 2)
    ballast := make([]byte, 1<<30) // 1 GB
    runtime.KeepAlive(ballast)     // не даём GC собрать

    // Реальный код...
}
```

**Почему это работает**: GC триггерируется когда heap вырастает в `(1 + GOGC/100)` раз от live data. Искусственно увеличивая "live data" через ballast, мы откладываем GC.

**Риски и этичность**:
- Реальная память резервируется и не доступна другим процессам
- `GOMEMLIMIT` (Go 1.19+) — более чистая альтернатива: `GOMEMLIMIT=2GiB go run server.go`
- Ballast теряет эффект при неожиданных memory spikes (GC не успевает справиться)

> 💡 Подсказка: в современном Go (1.19+) предпочитай `GOMEMLIMIT` вместо ballast. Он динамически ускоряет GC при приближении к лимиту, не резервируя реальную память.

### Задание 7. Финализаторы
1. Почему `runtime.SetFinalizer` не гарантирует своевременный вызов — не полагаться на него для ресурсов.

```go
package main

import (
    "fmt"
    "runtime"
)

type Resource struct {
    name string
}

func NewResource(name string) *Resource {
    r := &Resource{name: name}
    // Финализатор вызывается КОГДА-ТО после того, как GC решит собрать объект
    runtime.SetFinalizer(r, func(r *Resource) {
        fmt.Printf("finalizer: закрываю %s\n", r.name)
        // ПРОБЛЕМА: может не вызваться вообще при завершении программы!
    })
    return r
}

func main() {
    r := NewResource("db-connection")
    _ = r

    // Финализатор МОЖЕТ не вызваться здесь
    // GC не обязан запускаться перед завершением программы
    fmt.Println("программа завершается")
    // runtime.GC() // принудительный GC — финализатор вызовется, но это костыль
}
```

**Проблемы финализаторов:**
- Не вызывается при завершении программы
- Вызывается в произвольный момент (может быть спустя секунды или минуты)
- Объект с финализатором "выживает" один дополнительный GC цикл
- Циклические ссылки: объект с финализатором никогда не соберётся

**Правильный подход**: используй явное закрытие через `defer r.Close()` или паттерн `io.Closer`.

### Задание 8. Goroutine leak
1. Симулируй утечку горутин (канал без читателя) — `NumGoroutine` растёт.

```go
package main

import (
    "fmt"
    "net/http"
    _ "net/http/pprof"
    "runtime"
    "time"
)

// Горутина-детектор утечек
func leakDetector(threshold int) {
    initial := runtime.NumGoroutine()
    ticker := time.NewTicker(time.Second)
    defer ticker.Stop()

    for range ticker.C {
        current := runtime.NumGoroutine()
        fmt.Printf("[leak detector] goroutines: %d (initial: %d, delta: %+d)\n",
            current, initial, current-initial)
        if current > initial+threshold {
            fmt.Printf("ПРЕДУПРЕЖДЕНИЕ: возможная утечка горутин! +%d\n", current-initial)
        }
    }
}

// Симуляция утечки
func leakyHandler(w http.ResponseWriter, r *http.Request) {
    ch := make(chan int) // канал без буфера

    go func() {
        // Эта горутина будет заблокирована ВЕЧНО
        // т.к. никто не читает из ch после возврата handler'а
        result := <-ch
        fmt.Fprintln(w, result)
    }()

    // handler возвращается, ch выходит из области видимости
    // но горутина остаётся заблокированной на <-ch!
    fmt.Fprintln(w, "ok")
}

// Исправленная версия с context
func safeHandler(w http.ResponseWriter, r *http.Request) {
    ch := make(chan int, 1) // буферизованный или

    go func() {
        select {
        case result := <-ch:
            _ = result
        case <-r.Context().Done(): // отмена при завершении запроса
            return
        }
    }()

    ch <- 42 // гарантируем, что горутина получит значение
    fmt.Fprintln(w, "ok")
}

func main() {
    go leakDetector(10)

    http.HandleFunc("/leak", leakyHandler)
    http.HandleFunc("/safe", safeHandler)
    http.ListenAndServe(":8080", nil)
}
```

```bash
# Симуляция нагрузки
hey -n 1000 -c 10 http://localhost:8080/leak
# Наблюдай: NumGoroutine растёт и не уменьшается после завершения нагрузки

# Профиль заблокированных горутин
curl http://localhost:6060/debug/pprof/goroutine?debug=1
```

> 💡 Подсказка: библиотека `go.uber.org/goleak` предоставляет `goleak.VerifyNone(t)` для автоматической проверки утечек горутин в тестах. Это must-have для тестирования concurrent кода.

### Задание 9. Лучшие практики
1. Избегай лишних аллокаций в горячем пути — связь с частотой GC.

```go
// ПЛОХО: аллокация в hot path
func processRequest(r *http.Request) string {
    // fmt.Sprintf всегда аллоцирует новую строку
    key := fmt.Sprintf("user:%d:session:%s", r.UserID, r.SessionID)
    // []byte конвертация аллоцирует
    return strings.ToUpper(string([]byte(key)))
}

// ХОРОШО: минимум аллокаций
var keyBuf strings.Builder

func processRequestFast(userID int, sessionID string) string {
    // strings.Builder переиспользует буфер (или используй sync.Pool)
    keyBuf.Reset()
    keyBuf.WriteString("user:")
    keyBuf.WriteString(strconv.Itoa(userID))
    keyBuf.WriteString(":session:")
    keyBuf.WriteString(sessionID)
    return keyBuf.String()
}
```

**Связь аллокаций с GC**:
- Каждая аллокация увеличивает heap
- Больше heap → чаще GC (при фиксированном GOGC)
- Частый GC → больший % CPU на GC + STW паузы

Используй `go test -bench=. -benchmem` чтобы видеть `allocs/op` и целенаправленно их снижать.

### Задание 10. Сводка

**Как планировщик и GC влияют на p99 латентность HTTP-сервиса:**

**Планировщик**: Горутины в обработчиках HTTP могут быть вытеснены sysmon'ом (~10 мс). При высокой нагрузке локальные run queues P переполняются, горутины ждут в глобальной очереди. Это добавляет scheduling latency в хвост распределения. Work stealing помогает, но не устраняет задержки при скачках нагрузки.

**GC (STW)**: Каждый GC цикл имеет две STW паузы (mark start + mark termination). В современном Go они обычно < 1 мс, но в p99 latency они напрямую видны. Если приложение аллоцирует много (большой heap, частые GC), то p99 будет включать GC паузы. `GOGC=400` или `GOMEMLIMIT` снижают частоту GC ценой памяти, что напрямую улучшает p99.

```
Типичный профиль HTTP latency:
  p50: 5 мс   (нормальное выполнение)
  p95: 15 мс  (scheduling delays)
  p99: 50 мс  (GC STW + scheduling под нагрузкой)
  p999: 200мс (редкие события: background sweep, GC assist)
```

---

## Полезные ссылки

- [Go GC: Prioritizing low latency and simplicity (blog)](https://go.dev/blog/gc-latency)
- [GOGC и GOMEMLIMIT документация](https://pkg.go.dev/runtime#hdr-Environment_Variables)
- [go.uber.org/goleak — goroutine leak detector](https://github.com/uber-go/goleak)
- [Go GC guide (официальный)](https://tip.golang.org/doc/gc-guide)
- [Async preemption — Go 1.14 release notes](https://go.dev/doc/go1.14#runtime)

---

## Чекпоинты готовности

- [ ] Понимаю идею preemption горутин
- [ ] Знаю, что такое STW и почему паузы важны
- [ ] Умею читать gctrace на базовом уровне
- [ ] Настраиваю GOGC осознанно
- [ ] Распознаю утечки горутин
