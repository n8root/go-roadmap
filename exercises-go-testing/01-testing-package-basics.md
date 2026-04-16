# 01. Пакет `testing`: организация тестов

## Цель
Писать тесты в `*_test.go`, использовать `TestMain`, хелперы с `t.Helper`, `Cleanup`, осознанно применять `-short` и структуру `testdata/`.

---

## Задания

### Задание 1. Первый тест

Напиши функцию `Add(a, b int) int` и тест к ней с использованием `t.Fatalf`. Если тест упадёт — он немедленно прервёт выполнение текущего теста (в отличие от `t.Errorf`, который продолжает).

```go
// calc.go
package calc

func Add(a, b int) int {
    return a + b
}
```

```go
// calc_test.go
package calc

import "testing"

func TestAdd(t *testing.T) {
    got := Add(2, 3)
    want := 5
    if got != want {
        t.Fatalf("Add(2, 3) = %d, want %d", got, want)
    }
}

func TestAdd_negative(t *testing.T) {
    got := Add(-1, -2)
    want := -3
    if got != want {
        t.Fatalf("Add(-1, -2) = %d, want %d", got, want)
    }
}
```

Запуск:
```
go test -v ./...
```

> 💡 Подсказка: `t.Fatalf` останавливает текущий тест-функцию немедленно; `t.Errorf` помечает тест как провалившийся, но продолжает выполнение — используй `Fatalf` когда дальнейшее выполнение бессмысленно.

### Задание 2. Пакеты `_test`

Вынеси тесты в `package calc_test` (с суффиксом `_test`). Это даёт возможность тестировать только публичное API, имитируя поведение внешнего потребителя пакета.

```go
// calc_test.go
package calc_test  // ← отличается от package calc

import (
    "testing"
    "mymodule/calc"
)

func TestAdd_external(t *testing.T) {
    got := calc.Add(10, 20)
    if got != 30 {
        t.Errorf("got %d, want 30", got)
    }
}
```

> 💡 Подсказка: оба пакета (`calc` и `calc_test`) могут существовать в одном каталоге. Это стандартная Go-конвенция — внутренние детали тестируй в `package calc`, внешний контракт — в `package calc_test`.

### Задание 3. TestMain

Реализуй `TestMain(m *testing.M)` для глобальной настройки, которая выполняется один раз перед всеми тестами пакета. Типичный сценарий: создать тестовую БД, запустить сервер, подготовить фикстуры.

```go
// main_test.go
package calc_test

import (
    "fmt"
    "os"
    "testing"
)

var testDB *fakeDB

func TestMain(m *testing.M) {
    // Настройка перед тестами
    fmt.Println("=== setup: initializing test database ===")
    testDB = newFakeDB()

    // Запускаем все тесты
    code := m.Run()

    // Teardown после всех тестов
    fmt.Println("=== teardown: closing test database ===")
    testDB.Close()

    os.Exit(code)
}
```

> 💡 Подсказка: `m.Run()` возвращает код выхода. Не забудь вызвать `os.Exit(code)` — иначе teardown-код отработает, но тесты всегда вернут 0 (успех).

### Задание 4. Хелперы с `t.Helper()`

Создай переиспользуемую функцию-ассерт. `t.Helper()` указывает Go отображать в трассировке стека строку, где был вызван хелпер, а не строку внутри самого хелпера — это резко улучшает читаемость ошибок.

```go
// helpers_test.go
package calc_test

import "testing"

// assertEq — без t.Helper(): трассировка укажет на строку в assertEq
func assertEqBad(t *testing.T, got, want int) {
    if got != want {
        t.Errorf("got %d, want %d", got, want) // ← всегда эта строка
    }
}

// assertEq — с t.Helper(): трассировка укажет на место вызова
func assertEq(t *testing.T, got, want int) {
    t.Helper() // ← ключевая строка
    if got != want {
        t.Errorf("got %d, want %d", got, want)
    }
}

func TestWithHelper(t *testing.T) {
    assertEq(t, Add(2, 2), 4)    // ← ошибка укажет сюда
    assertEq(t, Add(-1, 1), 0)   // ← и сюда
}
```

Вывод без `t.Helper()`:
```
helpers_test.go:9: got 5, want 4
```

Вывод с `t.Helper()`:
```
calc_test.go:23: got 5, want 4   ← указывает на строку вызова assertEq
```

### Задание 5. Cleanup

`t.Cleanup` регистрирует функцию, которая выполнится после завершения теста (аналог `defer`, но работает с `t.Parallel()`). Используй для закрытия файлов, соединений, удаления временных ресурсов.

```go
func TestWithTempFile(t *testing.T) {
    // Создаём временный файл
    f, err := os.CreateTemp("", "test-*.txt")
    if err != nil {
        t.Fatalf("CreateTemp: %v", err)
    }

    // Cleanup выполнится после теста, даже если тест упадёт
    t.Cleanup(func() {
        f.Close()
        os.Remove(f.Name())
        t.Logf("cleaned up temp file: %s", f.Name())
    })

    // Используем файл в тесте
    _, err = f.WriteString("hello test")
    if err != nil {
        t.Fatalf("Write: %v", err)
    }
}
```

> 💡 Подсказка: `t.Cleanup` предпочтительнее `defer` в тестах, потому что он корректно работает вместе с `t.Parallel()` — `defer` может выполниться раньше, чем завершится параллельный тест.

### Задание 6. Skip и short

`testing.Short()` возвращает `true` при запуске с флагом `-short`. Используй его для пропуска медленных тестов (тяжёлые вычисления, сетевые вызовы) в быстрой итерации разработки.

```go
func TestSlowIntegration(t *testing.T) {
    if testing.Short() {
        t.Skip("пропускаем медленный тест в режиме -short")
    }
    // ... долгий тест (например, с реальной БД)
    time.Sleep(2 * time.Second)
}
```

Запуск:
```bash
go test -short ./...          # пропустит медленные тесты
go test ./...                 # запустит все тесты
```

### Задание 7. Параллельность пакетов

По умолчанию Go запускает тесты разных пакетов параллельно (до `GOMAXPROCS` пакетов одновременно). Флаг `-p 1` отключает параллелизм пакетов.

```bash
go test -p 1 ./...    # последовательно, один пакет за раз
go test -p 4 ./...    # параллельно, до 4 пакетов одновременно (по умолчанию)
```

Ограничивай `-p 1` когда пакеты делят общий ресурс: один порт, файловую систему, глобальное состояние ОС.

### Задание 8. Случайность

Начиная с Go 1.20, тесты запускаются в случайном порядке внутри пакета. Зафиксируй seed для воспроизводимости:

```go
import "math/rand/v2"

func TestWithRandom(t *testing.T) {
    // Go 1.20+: seed задаётся через GORANDSEED или автоматически
    // При падении тест выведет seed для воспроизведения
    r := rand.New(rand.NewPCG(42, 0)) // фиксированный seed
    value := r.IntN(100)
    t.Logf("random value: %d", value)
}
```

Запуск с воспроизводимым seed:
```bash
GORANDSEED=12345 go test ./...
```

### Задание 9. Структура каталогов

Рекомендуемая структура тестовых файлов:

```
mypackage/
├── foo.go              # основной код
├── foo_test.go         # юнит-тесты (package foo или package foo_test)
├── integration_test.go # интеграционные тесты (//go:build integration)
└── testdata/
    ├── input.json      # фикстуры для тестов
    ├── golden/
    │   └── output.json # golden файлы (эталонный вывод)
    └── fuzz/
        └── FuzzFoo/    # corpus для фаззинга
```

`testdata/` — специальный каталог, который Go не компилирует и не считает пакетом. Читай файлы из него через относительный путь: файлы доступны относительно каталога пакета.

```go
func TestFromFile(t *testing.T) {
    data, err := os.ReadFile("testdata/input.json")
    if err != nil {
        t.Fatalf("ReadFile: %v", err)
    }
    // ...
}
```

### Задание 10. Лучшие практики — таблица конвенций именования

| Паттерн | Пример | Когда использовать |
|---|---|---|
| `TestFunc` | `TestAdd` | Базовый позитивный кейс |
| `TestFunc_scenario` | `TestAdd_overflow` | Конкретный сценарий |
| `TestFunc_condition_result` | `TestAdd_negative_returnsNeg` | Явные условие и ожидание |
| `TestType_Method` | `TestCalculator_Add` | Метод структуры |
| `TestType_Method_scenario` | `TestCalculator_Add_zero` | Метод + сценарий |

Принципы хорошего теста:
- Один тест — одна смысловая единица
- Имя теста объясняет, что именно проверяется
- Не использовать `time.Sleep` для синхронизации (только каналы / `WaitGroup`)
- `t.Log` / `t.Logf` вместо `fmt.Println` — вывод только при падении теста

---

## Полезные ссылки

- [Официальная документация пакета testing](https://pkg.go.dev/testing)
- [Go Blog: Using subtests and sub-benchmarks](https://go.dev/blog/subtests)
- [Go Wiki: TableDrivenTests](https://go.dev/wiki/TableDrivenTests)
- [testify/assert — популярная библиотека утверждений](https://github.com/stretchr/testify)
- [Go Blog: Test names — советы по именованию](https://go.dev/doc/faq#test_name)

---

## Чекпоинты готовности

- [ ] Размещаю тесты рядом с кодом и использую `testdata/`
- [ ] Применяю `t.Helper` в ассертах
- [ ] Знаю `Cleanup`, `Skip`, `-short`
- [ ] Понимаю `TestMain` для интеграционной подготовки
- [ ] Именую тесты осмысленно
