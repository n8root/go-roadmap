# 01. Аргументы, окружение, stdin/stdout

## Цель
Уметь читать аргументы командной строки, переменные окружения и организовывать ввод/вывод через стандартные потоки.

---

## Теория

### os.Args и flag

```go
// os.Args[0] — путь к исполняемому файлу
// os.Args[1:] — аргументы

import "flag"

var verbose = flag.Bool("v", false, "verbose output")
var port    = flag.Int("port", 8080, "listen port")

flag.Parse()
args := flag.Args() // позиционные аргументы после флагов
```

### Переменные окружения

```go
import "os"

val := os.Getenv("HOME")           // "" если нет
val, ok := os.LookupEnv("HOME")   // явная проверка наличия
os.Setenv("FOO", "bar")           // установить
os.Unsetenv("FOO")                // удалить
env := os.Environ()               // []string{"KEY=VALUE", ...}
```

### Стандартные потоки

```go
os.Stdin   // *os.File  (fd 0)
os.Stdout  // *os.File  (fd 1)
os.Stderr  // *os.File  (fd 2)
```

`fmt.Print*` пишет в Stdout. Ошибки и диагностику — в Stderr, чтобы не смешивать с полезным выводом.

### Буферизованное чтение stdin

```go
scanner := bufio.NewScanner(os.Stdin)
for scanner.Scan() {
    line := scanner.Text()
    fmt.Println(line)
}
if err := scanner.Err(); err != nil {
    fmt.Fprintln(os.Stderr, "read error:", err)
    os.Exit(1)
}
```

---

## Задания

### Задание 1. Базовый парсинг флагов

Напиши программу `greet`, которая:
- принимает флаг `-name string` (по умолчанию `"World"`)
- принимает флаг `-count int` (по умолчанию `1`)
- выводит `Hello, <name>!` ровно `count` раз

```go
package main

import (
    "flag"
    "fmt"
)

func main() {
    name  := flag.String("name", "World", "who to greet")
    count := flag.Int("count", 1, "how many times")
    flag.Parse()

    for i := 0; i < *count; i++ {
        fmt.Printf("Hello, %s!\n", *name)
    }
}
```

Проверь:
```bash
go run . -name Alice -count 3
go run . -help        # автоматическая справка от flag
go run . -unknown     # ошибка: flag provided but not defined
```

> 💡 Подсказка: `flag.Usage` можно переопределить для кастомного вывода справки.

### Задание 2. Переменные окружения с приоритетом

Напиши функцию `getConfig(key, defaultVal string) string`, которая:
1. Ищет значение в флаге командной строки (`-<key>`)
2. Если флаг не передан — берёт из переменной окружения `<KEY>` (в верхнем регистре)
3. Если и её нет — возвращает `defaultVal`

```go
package main

import (
    "flag"
    "fmt"
    "os"
    "strings"
)

func getConfig(key, defaultVal string) string {
    f := flag.Lookup(key)
    if f != nil && f.Value.String() != f.DefValue {
        return f.Value.String()
    }
    if v, ok := os.LookupEnv(strings.ToUpper(key)); ok {
        return v
    }
    return defaultVal
}

func main() {
    host := flag.String("host", "", "server host")
    flag.Parse()
    _ = host

    fmt.Println("host:", getConfig("host", "localhost"))
}
```

Проверь:
```bash
HOST=example.com go run .
go run . -host myhost.local
HOST=example.com go run . -host myhost.local  # флаг побеждает
```

> 💡 Подсказка: популярный паттерн в 12-factor apps — конфигурация через env, флаги перекрывают для отладки.

### Задание 3. Фильтр строк (stdin → stdout)

Напиши программу-фильтр `grep-lite`: читает строки из stdin, выводит только те, что содержат подстроку, переданную первым аргументом.

```go
package main

import (
    "bufio"
    "fmt"
    "os"
    "strings"
)

func main() {
    if len(os.Args) < 2 {
        fmt.Fprintln(os.Stderr, "usage: grep-lite <pattern>")
        os.Exit(2)
    }
    pattern := os.Args[1]

    scanner := bufio.NewScanner(os.Stdin)
    for scanner.Scan() {
        line := scanner.Text()
        if strings.Contains(line, pattern) {
            fmt.Println(line)
        }
    }
    if err := scanner.Err(); err != nil {
        fmt.Fprintln(os.Stderr, "error:", err)
        os.Exit(1)
    }
}
```

Проверь:
```bash
go build -o grep-lite .
echo -e "foo\nbar\nfoobar" | ./grep-lite foo
ls /etc | ./grep-lite host
```

> 💡 Подсказка: при больших файлах `bufio.NewScanner` по умолчанию ограничен 64 КБ на строку. Увеличь буфер через `scanner.Buffer(make([]byte, 1<<20), 1<<20)`.

### Задание 4. Запись в stderr и коды выхода

Напиши программу, которая:
- принимает путь к файлу аргументом
- если файла нет — пишет ошибку в stderr и завершается с кодом `1`
- если есть — выводит первую строку в stdout и завершается с кодом `0`

```go
package main

import (
    "bufio"
    "fmt"
    "os"
)

func main() {
    if len(os.Args) < 2 {
        fmt.Fprintln(os.Stderr, "usage: firstline <file>")
        os.Exit(2)
    }

    f, err := os.Open(os.Args[1])
    if err != nil {
        fmt.Fprintf(os.Stderr, "error: %v\n", err)
        os.Exit(1)
    }
    defer f.Close()

    scanner := bufio.NewScanner(f)
    if scanner.Scan() {
        fmt.Println(scanner.Text())
    }
}
```

Проверь:
```bash
go run . /etc/hostname  # выводит имя хоста, exit 0
go run . /no/such/file  # ошибка в stderr, exit 1
echo $?                 # 1
```

> 💡 Подсказка: `defer f.Close()` не вызывается при `os.Exit()` напрямую. Если нужна гарантия — оберни логику в отдельную функцию с возвратом кода.

### Задание 5. Построчное чтение большого файла

Измерь разницу между `ioutil.ReadAll` (всё в память) и `bufio.Scanner` (построчно) на файле размером 100 МБ.

```go
package main

import (
    "bufio"
    "fmt"
    "os"
    "runtime"
    "time"
)

func withScanner(path string) int {
    f, _ := os.Open(path)
    defer f.Close()
    n := 0
    sc := bufio.NewScanner(f)
    for sc.Scan() {
        n++
    }
    return n
}

func withReadAll(path string) int {
    data, _ := os.ReadFile(path)
    n := 0
    for _, b := range data {
        if b == '\n' {
            n++
        }
    }
    return n
}

func memStats() uint64 {
    var m runtime.MemStats
    runtime.ReadMemStats(&m)
    return m.HeapAlloc
}

func main() {
    path := os.Args[1]

    before := memStats()
    start := time.Now()
    n := withScanner(path)
    fmt.Printf("Scanner: %d lines, %v, heap+%d B\n", n, time.Since(start), memStats()-before)

    runtime.GC()
    before = memStats()
    start = time.Now()
    n = withReadAll(path)
    fmt.Printf("ReadAll: %d lines, %v, heap+%d B\n", n, time.Since(start), memStats()-before)
}
```

Создай тестовый файл:
```bash
seq 1 5000000 > /tmp/big.txt   # ~40 MB
go run . /tmp/big.txt
```

> 💡 Подсказка: `Scanner` использует O(строка) памяти; `ReadAll` — O(файл). Для файлов > RAM используй только потоковый подход.

---

## Чекпоинт

- [ ] `flag.Parse()` вызван до чтения значений флагов
- [ ] Ошибки записаны в `os.Stderr`, а не в `os.Stdout`
- [ ] `os.Exit` вызван с правильным кодом (0 — успех, 1 — ошибка, 2 — неверный вызов)
- [ ] Большие потоки читаются через `bufio.Scanner`, а не `ReadAll`
- [ ] Конфигурация следует приоритету: флаг > env > default
