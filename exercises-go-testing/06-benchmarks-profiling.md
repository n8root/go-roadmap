# 06. Бенчмарки и профилирование

## Цель
Писать `Benchmark*`, интерпретировать ns/op и allocs/op; использовать `benchstat`, `pprof` для горячих участков.

---

## Задания

### Задание 1. Первый бенчмарк

Функция `BenchmarkXxx` получает `*testing.B`. Цикл `for i := 0; i < b.N; i++` — Go сам подбирает `b.N` для достаточно точного измерения.

```go
// sum.go
package sum

func Sum(nums []int) int {
    total := 0
    for _, n := range nums {
        total += n
    }
    return total
}
```

```go
// sum_bench_test.go
package sum_test

import (
    "testing"
    "mymodule/sum"
)

var data = makeData(10000)

func makeData(n int) []int {
    d := make([]int, n)
    for i := range d {
        d[i] = i
    }
    return d
}

func BenchmarkSum(b *testing.B) {
    for i := 0; i < b.N; i++ {
        sum.Sum(data)
    }
}
```

Запуск:
```bash
go test -bench=. -benchmem ./...
```

Пример вывода:
```
goos: linux
goarch: amd64
pkg: mymodule/sum
BenchmarkSum-8    1000000    1054 ns/op    0 B/op    0 allocs/op
PASS
ok      mymodule/sum    1.067s
```

Расшифровка:
- `1000000` — сколько раз запускалась функция
- `1054 ns/op` — наносекунд на одну операцию
- `0 B/op` — байт аллоцировано за операцию
- `0 allocs/op` — количество аллокаций за операцию

### Задание 2. b.ResetTimer() — подготовка данных

Если подготовка данных дорогостоящая, выноси её до цикла и вызывай `b.ResetTimer()` — иначе время подготовки войдёт в измерение.

```go
func BenchmarkSumWithSetup(b *testing.B) {
    // Дорогая подготовка — не должна входить в измерение
    data := make([]int, 1_000_000)
    for i := range data {
        data[i] = i * 2
    }

    b.ResetTimer() // ← сбрасываем таймер после подготовки

    for i := 0; i < b.N; i++ {
        sum.Sum(data)
    }
}

// Когда StopTimer/StartTimer нужны внутри цикла:
func BenchmarkWithIntermediateSetup(b *testing.B) {
    for i := 0; i < b.N; i++ {
        b.StopTimer()
        data := generateRandomData(1000) // не считаем генерацию
        b.StartTimer()

        sum.Sum(data) // ← только это измеряем
    }
}
```

> 💡 Подсказка: `b.ResetTimer()` нужен когда подготовка выполняется **один раз** до цикла. `b.StopTimer()` / `b.StartTimer()` — когда подготовка нужна **в каждой итерации** (например, создание объекта с состоянием).

### Задание 3. b.Run — сравнение сценариев

```go
func BenchmarkSum_Sizes(b *testing.B) {
    sizes := []struct {
        name string
        n    int
    }{
        {"small_10", 10},
        {"medium_1000", 1000},
        {"large_100000", 100_000},
    }

    for _, s := range sizes {
        s := s
        data := makeData(s.n)
        b.Run(s.name, func(b *testing.B) {
            b.ResetTimer()
            for i := 0; i < b.N; i++ {
                sum.Sum(data)
            }
        })
    }
}
```

Вывод:
```
BenchmarkSum_Sizes/small_10-8       50000000     24.5 ns/op    0 B/op    0 allocs/op
BenchmarkSum_Sizes/medium_1000-8     3000000    412 ns/op      0 B/op    0 allocs/op
BenchmarkSum_Sizes/large_100000-8      30000   41200 ns/op     0 B/op    0 allocs/op
```

### Задание 4. benchstat — сравнение до/после оптимизации

```bash
# Установка
go install golang.org/x/perf/cmd/benchstat@latest

# Запуск до оптимизации — сохраняем результат
go test -bench=BenchmarkSum -benchmem -count=10 ./... > old.txt

# ... вносим оптимизацию в код ...

# Запуск после оптимизации
go test -bench=BenchmarkSum -benchmem -count=10 ./... > new.txt

# Сравниваем
benchstat old.txt new.txt
```

Пример вывода `benchstat`:
```
goos: linux
goarch: amd64
pkg: mymodule/sum

           │   old.txt    │          new.txt           │
           │    sec/op    │   sec/op     vs base        │
Sum-8        1.054µ ± 2%   0.312µ ± 1%  -70.40% (p=0.000 n=10)

           │   old.txt    │          new.txt           │
           │    B/op      │    B/op      vs base        │
Sum-8        1024 ± 0%      0 ± 0%     -100.00% (p=0.000 n=10)

           │   old.txt    │          new.txt           │
           │  allocs/op   │  allocs/op   vs base        │
Sum-8        1.000 ± 0%    0.000 ± 0%  -100.00% (p=0.000 n=10)
```

- `p=0.000` — статистически значимое улучшение
- `-70.40%` — ускорение на 70%
- `± 2%` — разброс измерений (меньше = стабильнее)

> 💡 Подсказка: всегда запускай бенчмарки с `-count=5` или `-count=10`. Это позволяет `benchstat` вычислить статистическую значимость (p-value). Один запуск не даёт надёжных данных.

### Задание 5. CPU профилирование

```bash
# Записываем CPU профиль
go test -bench=BenchmarkSum -benchmem -cpuprofile=cpu.prof ./...

# Анализ в браузере (интерактивный flame graph)
go tool pprof -http=:8081 cpu.prof

# Анализ в CLI
go tool pprof cpu.prof
(pprof) top10          # топ 10 функций по времени CPU
(pprof) list Sum       # аннотированный исходный код функции
(pprof) web            # граф вызовов в браузере
```

> 💡 Подсказка: `go tool pprof -http=:8081` открывает удобный веб-интерфейс с flame graph, graph view и source view. Ищи функции с большим `flat` (сами тратят CPU) и большим `cum` (их вызовы тратят CPU).

### Задание 6. Memory профилирование

```bash
# Записываем memory профиль
go test -bench=BenchmarkSum -benchmem -memprofile=mem.prof ./...

# Анализ
go tool pprof -http=:8081 mem.prof
```

Пример оптимизации — переиспользование буфера:

```go
// ❌ Каждый вызов создаёт новый буфер
func JoinStrings(parts []string) string {
    result := ""
    for _, p := range parts {
        result += p  // ← N аллокаций
    }
    return result
}

// ✅ Один буфер, переиспользуем
func JoinStringsFast(parts []string) string {
    var sb strings.Builder
    for _, p := range parts {
        sb.WriteString(p)  // ← 0 лишних аллокаций
    }
    return sb.String()
}

func BenchmarkJoinStrings(b *testing.B) {
    parts := []string{"hello", " ", "world", "!"}
    b.Run("slow", func(b *testing.B) {
        for i := 0; i < b.N; i++ {
            JoinStrings(parts)
        }
    })
    b.Run("fast", func(b *testing.B) {
        for i := 0; i < b.N; i++ {
            JoinStringsFast(parts)
        }
    })
}
```

Вывод `benchmem`:
```
BenchmarkJoinStrings/slow-8    5000000    312 ns/op    48 B/op    3 allocs/op
BenchmarkJoinStrings/fast-8   20000000     78 ns/op     8 B/op    1 allocs/op
```

### Задание 7. Избегай лишних измерений

```go
// ❌ Инициализация попадает в b.N цикл
func BenchmarkBad(b *testing.B) {
    for i := 0; i < b.N; i++ {
        logger := log.New(os.Discard, "", 0) // дорогая инициализация!
        logger.Println("test")
    }
}

// ✅ Инициализация вне цикла
func BenchmarkGood(b *testing.B) {
    logger := log.New(os.Discard, "", 0)
    b.ResetTimer()
    for i := 0; i < b.N; i++ {
        logger.Println("test")
    }
}

// ❌ Не позволяй компилятору оптимизировать вычисление
var result int

func BenchmarkSum_NoOptimize(b *testing.B) {
    var r int
    for i := 0; i < b.N; i++ {
        r = sum.Sum(data) // ← компилятор может исключить вызов!
    }
    result = r // ← сохраняем в глобальную переменную — предотвращает оптимизацию
}
```

### Задание 8. Параллельные бенчмарки

`b.RunParallel` проверяет масштабируемость структур данных под конкуренцией:

```go
func BenchmarkSafeCounter_Parallel(b *testing.B) {
    c := &SafeCounter{}

    b.RunParallel(func(pb *testing.PB) {
        // pb.Next() возвращает true пока есть итерации
        for pb.Next() {
            c.Inc()
        }
    })
}

// Сравнение mutex vs atomic
func BenchmarkCounter_Mutex(b *testing.B) {
    c := &MutexCounter{}
    b.RunParallel(func(pb *testing.PB) {
        for pb.Next() {
            c.Inc()
        }
    })
}

func BenchmarkCounter_Atomic(b *testing.B) {
    c := &AtomicCounter{}
    b.RunParallel(func(pb *testing.PB) {
        for pb.Next() {
            c.Inc()
        }
    })
}
```

Запуск с разным GOMAXPROCS:
```bash
go test -bench=BenchmarkCounter -benchmem -cpu=1,2,4,8 ./...
```

Вывод:
```
BenchmarkCounter_Mutex-1     100000000    11.2 ns/op
BenchmarkCounter_Mutex-2      30000000    42.1 ns/op   ← деградация под конкуренцией
BenchmarkCounter_Mutex-4      20000000    67.3 ns/op
BenchmarkCounter_Atomic-1    200000000     5.1 ns/op
BenchmarkCounter_Atomic-2    150000000     8.2 ns/op   ← масштабируется лучше
BenchmarkCounter_Atomic-4    120000000     9.8 ns/op
```

### Задание 9. Лучшие практики

- Бенчмаркируй на **реалистичных данных** (размер, распределение), а не на искусственных
- На ноутбуке используй `go test -bench=. -count=10 -benchtime=3s` для стабильных результатов
- Запускай бенчмарки на **выделенной машине** для CI, без фоновых процессов
- Используй `b.SetBytes(n)` чтобы benchstat считал MB/s (для I/O операций)
- Сравнивай только через `benchstat` — не на глаз

### Задание 10. Когда оптимизация не стоит усложнения

Не оптимизируй если:
- Функция вызывается редко (< 1000 раз/сек)
- Улучшение < 10% при p > 0.05 в benchstat
- Результирующий код требует сложных комментариев для понимания
- Аллокации происходят при инициализации, а не в горячем пути

Сначала **измеряй** (`pprof`), потом **оптимизируй**. Преждевременная оптимизация — корень всех зол.

---

## Полезные ссылки

- [testing.B — официальная документация](https://pkg.go.dev/testing#B)
- [golang.org/x/perf/cmd/benchstat](https://pkg.go.dev/golang.org/x/perf/cmd/benchstat)
- [Go Blog: Profiling Go Programs](https://go.dev/blog/pprof)
- [go tool pprof — документация](https://pkg.go.dev/runtime/pprof)
- [Dave Cheney: High Performance Go Workshop](https://dave.cheney.net/high-performance-go-workshop/dotgo-paris.html)

---

## Чекпоинты готовности

- [ ] Пишу корректные бенчмарки с ResetTimer
- [ ] Использую `-benchmem` и benchstat
- [ ] Читаю CPU/memory pprof
- [ ] Знаю `RunParallel` для конкурентных структур
- [ ] Не оптимизирую без измерений
