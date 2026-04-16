# 02. Table-driven tests и subtests

## Цель
Покрывать множество кейсов одной таблицей; использовать `t.Run` для изоляции и параллельного запуска.

---

## Задания

### Задание 1. Таблица кейсов

Для функции `ParsePort(s string) (int, error)` создай слайс структур `{name, in, want, wantErr}` с несколькими сценариями.

```go
// port.go
package port

import (
    "fmt"
    "strconv"
)

var ErrInvalidPort = fmt.Errorf("invalid port number")

func ParsePort(s string) (int, error) {
    n, err := strconv.Atoi(s)
    if err != nil || n < 1 || n > 65535 {
        return 0, ErrInvalidPort
    }
    return n, nil
}
```

```go
// port_test.go
package port_test

import (
    "testing"
    "errors"
    "mymodule/port"
)

func TestParsePort(t *testing.T) {
    cases := []struct {
        name    string
        input   string
        want    int
        wantErr error
    }{
        {name: "valid_http",    input: "80",    want: 80,  wantErr: nil},
        {name: "valid_https",   input: "443",   want: 443, wantErr: nil},
        {name: "valid_max",     input: "65535", want: 65535, wantErr: nil},
        {name: "invalid_zero",  input: "0",     want: 0,   wantErr: port.ErrInvalidPort},
        {name: "invalid_neg",   input: "-1",    want: 0,   wantErr: port.ErrInvalidPort},
        {name: "invalid_text",  input: "abc",   want: 0,   wantErr: port.ErrInvalidPort},
        {name: "invalid_over",  input: "65536", want: 0,   wantErr: port.ErrInvalidPort},
        {name: "empty_string",  input: "",      want: 0,   wantErr: port.ErrInvalidPort},
    }
    // ...
}
```

### Задание 2. Subtests

Оберни каждый кейс в `t.Run(tc.name, ...)` — это изолирует кейсы и делает вывод читаемым.

```go
func TestParsePort(t *testing.T) {
    cases := []struct { /* ... */ }{ /* ... */ }

    for _, tc := range cases {
        tc := tc // захват переменной для параллельных тестов (Go < 1.22)
        t.Run(tc.name, func(t *testing.T) {
            got, err := port.ParsePort(tc.input)

            if tc.wantErr != nil {
                if !errors.Is(err, tc.wantErr) {
                    t.Fatalf("ParsePort(%q) error = %v, wantErr %v", tc.input, err, tc.wantErr)
                }
                return
            }
            if err != nil {
                t.Fatalf("ParsePort(%q) unexpected error: %v", tc.input, err)
            }
            if got != tc.want {
                t.Errorf("ParsePort(%q) = %d, want %d", tc.input, got, tc.want)
            }
        })
    }
}
```

Пример вывода `go test -v`:
```
=== RUN   TestParsePort
=== RUN   TestParsePort/valid_http
--- PASS: TestParsePort/valid_http (0.00s)
=== RUN   TestParsePort/valid_https
--- PASS: TestParsePort/valid_https (0.00s)
=== RUN   TestParsePort/invalid_zero
--- PASS: TestParsePort/invalid_zero (0.00s)
=== RUN   TestParsePort/invalid_text
--- PASS: TestParsePort/invalid_text (0.00s)
--- PASS: TestParsePort (0.00s)
PASS
ok      mymodule/port   0.003s
```

Запустить один subtest:
```bash
go test -run TestParsePort/valid_http ./...
go test -run TestParsePort/invalid ./...   # все кейсы с "invalid" в имени
```

### Задание 3. Параллельные subtests

Добавь `t.Parallel()` внутри subtest для параллельного выполнения. Классический баг — захват переменной цикла.

```go
// ❌ Баг: все subtests используют последнее значение tc
for _, tc := range cases {
    t.Run(tc.name, func(t *testing.T) {
        t.Parallel()
        // tc здесь — последний элемент цикла!
        got, _ := port.ParsePort(tc.input)
        _ = got
    })
}

// ✅ Правильно: захватываем tc в локальную переменную (Go < 1.22)
for _, tc := range cases {
    tc := tc // ← создаём новую переменную в каждой итерации
    t.Run(tc.name, func(t *testing.T) {
        t.Parallel() // ← теперь безопасно
        got, err := port.ParsePort(tc.input)
        // ...
    })
}

// ✅ Go 1.22+: семантика цикла изменилась, захват не нужен
// (каждая итерация создаёт новую переменную tc автоматически)
```

> 💡 Подсказка: `t.Parallel()` должен вызываться в самом начале subtest-функции, до любой подготовки. После вызова `t.Parallel()` текущий subtest приостанавливается и возобновляется после завершения родительского теста — родительская тест-функция должна завершиться, прежде чем параллельные subtests начнут работу.

### Задание 4. Ошибки

Сравнивай ошибки через `errors.Is` / `errors.As`, а не строчным сравнением — это работает со `%w`-обёрнутыми ошибками.

```go
// ❌ Хрупкое сравнение строк
if err.Error() != "invalid port number" { ... }

// ✅ Идиоматичное сравнение через errors.Is
if !errors.Is(err, port.ErrInvalidPort) {
    t.Errorf("got error %v, want %v", err, port.ErrInvalidPort)
}

// ✅ Для typed errors — errors.As
var parseErr *port.ParseError
if !errors.As(err, &parseErr) {
    t.Errorf("expected *ParseError, got %T", err)
}
t.Logf("parse error detail: %s", parseErr.Detail)
```

### Задание 5. Golden files

Для сложных выводов (JSON, XML, HTML) используй golden files — эталонные файлы в `testdata/golden/`. Флаг `-update` перезаписывает их актуальным выводом.

```go
// golden_test.go
package port_test

import (
    "encoding/json"
    "flag"
    "os"
    "testing"
)

var update = flag.Bool("update", false, "обновить golden файлы")

func TestMarshalPort(t *testing.T) {
    p := struct {
        Port int    `json:"port"`
        Host string `json:"host"`
    }{Port: 8080, Host: "localhost"}

    got, err := json.MarshalIndent(p, "", "  ")
    if err != nil {
        t.Fatalf("marshal: %v", err)
    }

    goldenPath := "testdata/golden/port.json"

    if *update {
        // Перезаписываем golden файл
        if err := os.WriteFile(goldenPath, got, 0644); err != nil {
            t.Fatalf("write golden: %v", err)
        }
        return
    }

    want, err := os.ReadFile(goldenPath)
    if err != nil {
        t.Fatalf("read golden: %v", err)
    }

    if string(got) != string(want) {
        t.Errorf("output mismatch:\ngot:\n%s\n\nwant:\n%s", got, want)
    }
}
```

Обновить golden файлы:
```bash
go test -run TestMarshalPort -update ./...
```

> 💡 Подсказка: golden файлы коммитируются в репозиторий. Когда вывод намеренно меняется, разработчик запускает тесты с `-update` и коммитит изменённые golden файлы вместе с кодом.

### Задание 6. Имена

Конвенция имён subtests влияет на читаемость в CI-логах и возможность точечного запуска.

```
TestParsePort/valid_http       ← go test -run TestParsePort/valid_http
TestParsePort/invalid_negative ← go test -run TestParsePort/invalid
TestParsePort/empty_string
```

> 💡 Подсказка: Go заменяет пробелы в имени subtest на `_` при фильтрации через `-run`. Используй `_` вместо пробелов в именах для предсказуемости. Слеш `/` обозначает иерархию subtests.

### Задание 7. Хелпер таблицы

Для больших таблиц вынеси подготовку в отдельную функцию:

```go
type portTestCase struct {
    name    string
    input   string
    want    int
    wantErr error
}

func parsePortCases() []portTestCase {
    return []portTestCase{
        {name: "valid_http",   input: "80",  want: 80},
        {name: "invalid_zero", input: "0",   wantErr: port.ErrInvalidPort},
        // ...
    }
}

func TestParsePort(t *testing.T) {
    for _, tc := range parsePortCases() {
        tc := tc
        t.Run(tc.name, func(t *testing.T) {
            // ...
        })
    }
}

func BenchmarkParsePort(b *testing.B) {
    for _, tc := range parsePortCases() {
        b.Run(tc.name, func(b *testing.B) {
            for i := 0; i < b.N; i++ {
                _, _ = port.ParsePort(tc.input)
            }
        })
    }
}
```

### Задание 8. Бенчмарк рядом

Добавь `BenchmarkParsePort` — используй те же кейсы из таблицы, что и для тестов.

```go
func BenchmarkParsePort(b *testing.B) {
    b.Run("valid", func(b *testing.B) {
        for i := 0; i < b.N; i++ {
            _, _ = port.ParsePort("8080")
        }
    })
    b.Run("invalid", func(b *testing.B) {
        for i := 0; i < b.N; i++ {
            _, _ = port.ParsePort("invalid")
        }
    })
}
```

### Задание 9. Лучшая практика

Принципы table-driven тестов:
- Таблица содержит только **данные**, не логику
- Если логика подготовки кейса сложнее пары строк — выноси в отдельный тест
- Используй структуры, а не отдельные переменные — легче добавлять поля
- Называй поля явно: `wantErr`, а не просто `err`

```go
// ❌ Логика в таблице — усложняет чтение
cases := []struct{}{
    {input: func() string { return strings.TrimSpace("  80  ") }()},
}

// ✅ Данные в таблице, логика в теле субтеста
cases := []struct{ input string }{{input: "80"}}
for _, tc := range cases {
    t.Run(..., func(t *testing.T) {
        // Предобработка здесь, если нужна
        trimmed := strings.TrimSpace(tc.input)
        _, _ = port.ParsePort(trimmed)
    })
}
```

### Задание 10. Когда table-driven не подходит

Table-driven тесты не подходят когда:
- Каждый кейс требует принципиально разной подготовки состояния
- Порядок вызовов важен и зависит от кейса
- Тест проверяет поведение во времени (события, таймауты)
- Кейсов мало (1-2) и таблица лишь усложняет

В таких случаях пиши отдельные тест-функции с говорящими именами:
```go
func TestCache_ExpiredEntry_ReturnsNotFound(t *testing.T) { ... }
func TestCache_ConcurrentWrites_NoDataRace(t *testing.T) { ... }
```

---

## Полезные ссылки

- [Go Blog: Using subtests and sub-benchmarks](https://go.dev/blog/subtests)
- [Go Wiki: TableDrivenTests](https://go.dev/wiki/TableDrivenTests)
- [errors.Is и errors.As — официальная документация](https://pkg.go.dev/errors)
- [google/go-cmp — продвинутое сравнение структур в тестах](https://github.com/google/go-cmp)
- [Golden files pattern — примеры реализации](https://go.dev/src/cmd/go/testdata/)

---

## Чекпоинты готовности

- [ ] Пишу table-driven тесты с именованными subtests
- [ ] Безопасно использую `t.Parallel` с циклом
- [ ] Сравниваю ошибки идиоматично
- [ ] Знаю паттерн golden files
- [ ] Понимаю границы применимости таблиц
