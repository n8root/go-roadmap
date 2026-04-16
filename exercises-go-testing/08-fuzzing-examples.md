# 08. Fuzzing и примеры (Examples)

## Цель
Использовать `testing.F` для поиска крашей; писать `Example*` тесты для документации API.

---

## Задания

### Задание 1. Первый fuzz target

Fuzzing автоматически генерирует входные данные, пытаясь найти паники, некорректное поведение, нарушения инвариантов. `testing.F` — точка входа для fuzz-тестов.

```go
// hexparser.go
package hexparser

import (
    "encoding/hex"
    "fmt"
)

// ParseHex декодирует hex-строку в байты.
// Возвращает ошибку при некорректном входе.
func ParseHex(s string) ([]byte, error) {
    if len(s) == 0 {
        return nil, fmt.Errorf("пустая строка")
    }
    if len(s)%2 != 0 {
        return nil, fmt.Errorf("нечётная длина строки: %d", len(s))
    }
    b, err := hex.DecodeString(s)
    if err != nil {
        return nil, fmt.Errorf("некорректный hex: %w", err)
    }
    return b, nil
}
```

```go
// hexparser_fuzz_test.go
package hexparser_test

import (
    "testing"
    "mymodule/hexparser"
)

func FuzzParseHex(f *testing.F) {
    // Сиды — известные кейсы для начала фаззинга
    f.Add("00ff")
    f.Add("deadbeef")
    f.Add("")
    f.Add("zz")    // некорректный hex
    f.Add("0")     // нечётная длина

    f.Fuzz(func(t *testing.T, s string) {
        // Фазз-движок будет мутировать s и искать паники
        result, err := hexparser.ParseHex(s)

        // Основное правило: функция НИКОГДА не должна паниковать
        // Ошибки — допустимы, паники — нет

        if err != nil {
            // При ошибке result должен быть nil
            if result != nil {
                t.Errorf("ParseHex(%q): ошибка, но result != nil: %v", s, result)
            }
            return
        }

        // При успехе проверяем основной инвариант
        if len(result)*2 != len(s) {
            t.Errorf("ParseHex(%q): len(result)=%d, ожидалось %d", s, len(result), len(s)/2)
        }
    })
}
```

Запуск в режиме corpus (только known cases, быстро):
```bash
go test -run FuzzParseHex ./...
```

Запуск в режиме фаззинга (генерирует новые inputs):
```bash
go test -fuzz=FuzzParseHex -fuzztime=30s ./...
```

### Задание 2. Seed corpus — f.Add()

`f.Add()` добавляет известные «интересные» входные данные. Фазз-движок использует их как отправную точку для мутаций.

```go
func FuzzParseHex(f *testing.F) {
    // Базовые корректные кейсы
    f.Add("00")
    f.Add("ff")
    f.Add("00ff")
    f.Add("deadbeef")
    f.Add("0102030405060708090a0b0c0d0e0f")

    // Граничные и ошибочные кейсы
    f.Add("")         // пустая строка
    f.Add("0")        // нечётная длина
    f.Add("gg")       // не-hex символы
    f.Add("FFFF")     // uppercase hex

    // Многобайтовые символы Unicode
    f.Add("привет")
    f.Add("\x00\xff")

    f.Fuzz(func(t *testing.T, s string) {
        _, _ = hexparser.ParseHex(s) // не должно паниковать
    })
}
```

> 💡 Подсказка: подбирай сиды так, чтобы покрыть разные пути кода — граничные значения, ошибочные форматы, специальные символы. Фазз-движок будет мутировать именно их, поэтому разнообразные сиды дают лучшее покрытие.

### Задание 3. Corpus на диске и регрессионные кейсы

Когда фазз-движок находит краш, он сохраняет входные данные в директорию corpus:

```
testdata/
└── fuzz/
    └── FuzzParseHex/
        ├── seed/
        │   └── 00ff          # из f.Add()
        └── 7a8b9c2d1e3f4a5b  # найденный краш (имя = хэш)
```

Содержимое файла corpus:
```
go test fuzz v1
string("a\x00b")
```

Запусти corpus как обычные тесты (без фаззинга):
```bash
go test -run FuzzParseHex ./...
```

Каждый файл в `testdata/fuzz/FuzzParseHex/` запускается как отдельный тест-кейс — это и есть регрессионная защита.

> 💡 Подсказка: найденные краши **всегда коммитируй** в репозиторий. Они становятся частью test suite и защищают от регрессий. CI будет проверять их при каждом push.

### Задание 4. Инварианты — encode/decode roundtrip

Самый мощный паттерн для fuzzing — проверка инвариантов (свойств, которые всегда должны выполняться).

```go
// encoder.go
package codec

import "encoding/base64"

func Encode(data []byte) string {
    return base64.StdEncoding.EncodeToString(data)
}

func Decode(s string) ([]byte, error) {
    return base64.StdEncoding.DecodeString(s)
}
```

```go
// codec_fuzz_test.go
package codec_test

import (
    "bytes"
    "testing"
    "mymodule/codec"
)

func FuzzEncodeDecodeRoundtrip(f *testing.F) {
    f.Add([]byte("hello"))
    f.Add([]byte(""))
    f.Add([]byte{0, 255, 128})
    f.Add([]byte("привет мир"))

    f.Fuzz(func(t *testing.T, original []byte) {
        // Инвариант: Decode(Encode(x)) == x для любого x
        encoded := codec.Encode(original)
        decoded, err := codec.Decode(encoded)
        if err != nil {
            t.Fatalf("Decode(Encode(%q)) error: %v", original, err)
        }
        if !bytes.Equal(original, decoded) {
            t.Errorf(
                "roundtrip mismatch:\noriginal: %q\ndecoded:  %q",
                original, decoded,
            )
        }
    })
}
```

Другие полезные инварианты для fuzzing:
- Парсер не паникует на любом входе
- Длина выходных данных в разумных пределах
- `Validate(data) == nil` тогда и только тогда когда `Parse(data)` успешен
- Выход детерминирован: два вызова с одним входом дают одинаковый результат

### Задание 5. Ограничение времени

```bash
# Фаззим 30 секунд
go test -fuzz=FuzzParseHex -fuzztime=30s ./...

# Фаззим 5 минут
go test -fuzz=FuzzParseHex -fuzztime=5m ./...

# Фаззим 1000 итераций
go test -fuzz=FuzzParseHex -fuzztime=1000x ./...

# Параллельный фаззинг (по умолчанию GOMAXPROCS)
go test -fuzz=FuzzParseHex -fuzztime=60s -parallel=4 ./...
```

> 💡 Подсказка: фаззинг в CI обычно запускают с коротким таймаутом (30-60 секунд) — это находит «низко висящие» баги. Длительный фаззинг (часы/дни) запускают в отдельном окружении (например, OSS-Fuzz или локально).

### Задание 6. Производительность fuzz body

Fuzz body выполняется миллионы раз — держи его быстрым:

```go
// ❌ Медленный fuzz body — I/O замедляет обход
func FuzzSlow(f *testing.F) {
    f.Add("input")
    f.Fuzz(func(t *testing.T, s string) {
        os.WriteFile("/tmp/fuzz-input.txt", []byte(s), 0644) // ← очень медленно!
        result := parse(s)
        _ = result
    })
}

// ✅ Быстрый fuzz body — только CPU
func FuzzFast(f *testing.F) {
    f.Add("input")
    f.Fuzz(func(t *testing.T, s string) {
        result, err := parse(s)
        if err == nil && result == nil {
            t.Fatal("parse вернул nil без ошибки")
        }
    })
}
```

Практические правила:
- Не делай I/O внутри fuzz body
- Не используй `t.Log` — он медленный и создаёт аллокации
- Не создавай файлы/соединения — используй in-memory структуры
- Ограничь размер входных данных через проверку в начале

### Задание 7. Example тесты — документация с проверкой

`Example*` тесты одновременно служат документацией (отображаются на pkg.go.dev) и тестами (комментарий `// Output:` проверяется автоматически).

```go
// port.go
package port

import (
    "fmt"
    "strconv"
)

func ParsePort(s string) (int, error) {
    n, err := strconv.Atoi(s)
    if err != nil || n < 1 || n > 65535 {
        return 0, fmt.Errorf("invalid port: %q", s)
    }
    return n, nil
}
```

```go
// port_example_test.go
package port_test

import (
    "fmt"
    "mymodule/port"
)

// ExampleParsePort демонстрирует базовое использование функции.
func ExampleParsePort() {
    p, err := port.ParsePort("8080")
    if err != nil {
        fmt.Println("error:", err)
        return
    }
    fmt.Println(p)
    // Output:
    // 8080
}

// ExampleParsePort_invalid демонстрирует обработку некорректного порта.
func ExampleParsePort_invalid() {
    _, err := port.ParsePort("99999")
    fmt.Println(err)
    // Output:
    // invalid port: "99999"
}

// ExampleParsePort_multiple демонстрирует работу с несколькими портами.
func ExampleParsePort_multiple() {
    ports := []string{"80", "443", "8080", "invalid"}
    for _, s := range ports {
        p, err := port.ParsePort(s)
        if err != nil {
            fmt.Printf("%s: error\n", s)
            continue
        }
        fmt.Printf("%s: %d\n", s, p)
    }
    // Output:
    // 80: 80
    // 443: 443
    // 8080: 8080
    // invalid: error
}
```

Запуск примеров как тестов:
```bash
go test -run Example ./...
```

> 💡 Подсказка: если вывод программы недетерминирован (например, порядок элементов map), используй `// Unordered output:` — тест будет проверять наличие строк без учёта порядка.

### Задание 8. pkgsite — локальная документация

```bash
# Установка pkgsite
go install golang.org/x/pkgsite/cmd/pkgsite@latest

# Запуск локального сервера документации
pkgsite -open .

# Открывается браузер с документацией, включая Example функции
```

Правила хороших Example тестов:
- Имя функции: `ExampleFunc`, `ExampleType_Method`, `ExampleFunc_suffix`
- `// Output:` должен совпадать с stdout **точно** (включая пробелы)
- Комментарий перед функцией становится документацией
- Не используй `fmt.Println` для вывода ошибок в stderr — только stdout

### Задание 9. Лучшие практики fuzzing

Где fuzzing особенно эффективен:
- **Парсеры**: JSON, XML, протоколы, форматы файлов
- **Декодеры**: base64, hex, бинарные форматы
- **Валидаторы**: URL, email, IP-адреса
- **Компрессия**: gzip, zlib, zstd
- **Криптография**: ввод в cipher, hash функции

Где fuzzing менее эффективен:
- Функции с небольшим множеством допустимых входов
- Чистая бизнес-логика без парсинга
- Функции с сайд-эффектами (I/O-зависимые)

### Задание 10. Структура corpus файлов

```
mypackage/
└── testdata/
    └── fuzz/
        └── FuzzParseHex/
            ├── a1b2c3d4e5f6...  # найден фаззером (краш)
            ├── b2c3d4e5f6a1...  # найден фаззером (другой краш)
            └── seed/            # НЕ создаётся автоматически!
                                 # Сиды из f.Add() хранятся в памяти
```

Когда fuzzing находит краш и сохраняет файл, его содержимое выглядит так:
```
go test fuzz v1
string("a\x00\xff\x80b")
```

Запуск конкретного corpus файла:
```bash
go test -run "FuzzParseHex/a1b2c3d4e5f6" ./...
```

Сравнение fuzzing и table-driven тестов:

| | Table-driven | Fuzzing |
|---|---|---|
| Кейсы | Ручные | Автогенерированные |
| Покрытие | Известные пути | Неизвестные пути |
| Инварианты | Явные `if got != want` | Паника + инварианты |
| Скорость | Быстро | Медленно (итерации) |
| Применение | Документация логики | Поиск неожиданных багов |

---

## Полезные ссылки

- [Go Blog: Fuzzing is Beta Ready](https://go.dev/blog/fuzz-beta)
- [Go Fuzzing — официальная документация](https://go.dev/doc/fuzz/)
- [testing.F — API документация](https://pkg.go.dev/testing#F)
- [OSS-Fuzz — Google's continuous fuzzing for open source](https://github.com/google/oss-fuzz)
- [golang.org/x/pkgsite — локальная документация](https://pkg.go.dev/golang.org/x/pkgsite)

---

## Чекпоинты готовности

- [ ] Пишу fuzz targets для парсеров
- [ ] Сохраняю найденные краши в testdata
- [ ] Проверяю инварианты внутри fuzz
- [ ] Добавляю Example для публичного API
- [ ] Понимаю ограничения fuzzing
