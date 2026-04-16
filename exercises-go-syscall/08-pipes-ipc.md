# 08. Пайпы и IPC

## Цель
Использовать анонимные и именованные пайпы (FIFO) для межпроцессного взаимодействия, передавать данные между горутинами через `io.Pipe`, понимать буферизацию пайпа.

---

## Теория

### Типы пайпов

| Тип | Создание | Область видимости |
|-----|----------|------------------|
| Анонимный пайп | `os.Pipe()` | только между родственными процессами |
| Именованный пайп (FIFO) | `syscall.Mkfifo()` | любые процессы (через путь в ФС) |
| `io.Pipe` | `io.Pipe()` | только внутри одного процесса (горутины) |

### Пайп в ядре

```
[write end]  →  [kernel buffer ~64 KB]  →  [read end]
    ↑                                           ↑
SIGPIPE если нет                         блокирует если
reader                                    буфер пустой
```

- Буфер ядра: обычно 65 536 байт (`/proc/sys/fs/pipe-max-size`)
- Запись блокирует если буфер полон (нет места)
- Чтение блокирует если буфер пустой
- EOF при закрытии write-end

---

## Задания

### Задание 1. Анонимный пайп между горутинами

```go
package main

import (
    "bufio"
    "fmt"
    "os"
    "strings"
)

func main() {
    r, w, err := os.Pipe()
    if err != nil {
        fmt.Fprintln(os.Stderr, err)
        os.Exit(1)
    }

    // Пишем в горутине
    go func() {
        defer w.Close()
        messages := []string{"hello", "from", "pipe", "world"}
        for _, msg := range messages {
            fmt.Fprintln(w, msg)
        }
    }()

    // Читаем в main
    sc := bufio.NewScanner(r)
    var all []string
    for sc.Scan() {
        all = append(all, sc.Text())
    }
    r.Close()

    fmt.Println("received:", strings.Join(all, " | "))
}
```

> 💡 Подсказка: обязательно закрывай write-end (`w.Close()`) когда писать больше нечего. Иначе reader будет ждать вечно (EOF никогда не придёт).

### Задание 2. Пайп между процессами через os/exec

Передай вывод одной команды на вход другой:

```go
package main

import (
    "bufio"
    "fmt"
    "os"
    "os/exec"
    "sort"
    "strings"
)

func main() {
    // Эквивалент: ls /usr/bin | sort -r | head -5

    ls := exec.Command("ls", "/usr/bin")
    lsOut, err := ls.StdoutPipe()
    if err != nil {
        fmt.Fprintln(os.Stderr, err)
        os.Exit(1)
    }
    ls.Start()

    // Читаем и обрабатываем в Go вместо sort+head
    var lines []string
    sc := bufio.NewScanner(lsOut)
    for sc.Scan() {
        lines = append(lines, sc.Text())
    }
    ls.Wait()

    sort.Sort(sort.Reverse(sort.StringSlice(lines)))
    fmt.Println("Top 5 (reversed):")
    for i, l := range lines {
        if i >= 5 {
            break
        }
        fmt.Printf("  %s\n", l)
    }
    fmt.Printf("total: %d files\n", len(lines))

    _ = strings.Join(nil, "") // suppress import warning
}
```

> 💡 Подсказка: реализуя пайп в Go, ты получаешь больше контроля: можешь фильтровать, трансформировать, собирать статистику без fork shell-процессов.

### Задание 3. io.Pipe — in-process pipe

`io.Pipe` позволяет подключить writer к reader без промежуточного буфера (synchronous):

```go
package main

import (
    "compress/gzip"
    "crypto/sha256"
    "encoding/hex"
    "fmt"
    "io"
    "os"
)

func main() {
    // Цепочка: source → gzip → sha256 → sink
    // Без записи во временный файл

    pr, pw := io.Pipe()

    // Горутина: сжимает данные и пишет в пайп
    go func() {
        gz := gzip.NewWriter(pw)
        src, _ := os.Open("/etc/os-release")
        defer src.Close()

        if _, err := io.Copy(gz, src); err != nil {
            pw.CloseWithError(err)
            return
        }
        gz.Close()
        pw.Close()
    }()

    // Main: читает из пайпа, считает SHA256
    h := sha256.New()
    n, err := io.Copy(h, pr)
    pr.Close()

    if err != nil {
        fmt.Fprintln(os.Stderr, err)
        os.Exit(1)
    }
    fmt.Printf("compressed %d bytes\n", n)
    fmt.Printf("sha256: %s\n", hex.EncodeToString(h.Sum(nil)))
}
```

> 💡 Подсказка: `io.Pipe` — синхронный (небуферизованный): запись блокирует до тех пор, пока читатель не прочитает данные. Для буферизованного in-process pipe используй `bytes.Buffer` + mutex или канал горутин.

### Задание 4. Именованный пайп (FIFO)

FIFO позволяет двум независимым процессам общаться через путь в ФС:

```go
// producer/main.go
package main

import (
    "fmt"
    "os"
    "syscall"
    "time"
)

const fifoPath = "/tmp/demo.fifo"

func main() {
    syscall.Mkfifo(fifoPath, 0600) // создать FIFO (если нет)

    fmt.Println("opening fifo for write (blocks until reader connects)...")
    f, err := os.OpenFile(fifoPath, os.O_WRONLY, os.ModeNamedPipe)
    if err != nil {
        fmt.Fprintln(os.Stderr, err)
        os.Exit(1)
    }
    defer f.Close()

    for i := 1; i <= 5; i++ {
        msg := fmt.Sprintf("message %d at %s\n", i, time.Now().Format(time.TimeOnly))
        f.WriteString(msg)
        fmt.Print("sent: ", msg)
        time.Sleep(500 * time.Millisecond)
    }
    fmt.Println("producer done")
}
```

```go
// consumer/main.go
package main

import (
    "bufio"
    "fmt"
    "os"
    "syscall"
)

const fifoPath = "/tmp/demo.fifo"

func main() {
    syscall.Mkfifo(fifoPath, 0600)

    fmt.Println("opening fifo for read (blocks until writer connects)...")
    f, err := os.Open(fifoPath)
    if err != nil {
        fmt.Fprintln(os.Stderr, err)
        os.Exit(1)
    }
    defer f.Close()

    sc := bufio.NewScanner(f)
    for sc.Scan() {
        fmt.Println("recv:", sc.Text())
    }
    fmt.Println("consumer done (EOF)")
}
```

Запусти в двух терминалах:
```bash
# Терминал 1
go run consumer/main.go

# Терминал 2
go run producer/main.go
```

> 💡 Подсказка: открытие FIFO блокирует до тех пор, пока оба конца не открыты (writer + reader). Исключение: `O_NONBLOCK` — открытие не блокирует, но запись без reader вернёт `ENXIO`.

### Задание 5. Замер пропускной способности пайпа

```go
package main

import (
    "fmt"
    "io"
    "os"
    "time"
)

func main() {
    r, w, _ := os.Pipe()

    const total = 256 * 1024 * 1024 // 256 МБ
    const chunk = 64 * 1024          // 64 КБ

    buf := make([]byte, chunk)

    start := time.Now()
    written := 0

    // Пишем в фоне
    go func() {
        defer w.Close()
        for written < total {
            n, _ := w.Write(buf)
            written += n
        }
    }()

    // Читаем и считаем байты
    read, _ := io.Copy(io.Discard, r)
    r.Close()

    elapsed := time.Since(start)
    throughput := float64(read) / elapsed.Seconds() / (1024 * 1024)
    fmt.Printf("transferred: %d MB in %s (%.1f MB/s)\n",
        read/1024/1024, elapsed.Round(time.Millisecond), throughput)
}
```

> 💡 Подсказка: пропускная способность анонимного пайпа в Linux — обычно 2–10 ГБ/с (зависит от размера буфера и числа переключений контекста). Сравни с `io.Copy` между двумя `bytes.Buffer` — будет значительно быстрее.

---

## Чекпоинт

- [ ] Write-end пайпа закрыт после завершения записи (иначе reader блокируется)
- [ ] `io.Pipe` — синхронный, `os.Pipe` — буферизованный (ядром)
- [ ] FIFO блокирует открытие до появления обоих участников
- [ ] `SIGPIPE` посылается при записи в пайп без читателя
- [ ] Размер буфера пайпа в Linux: `fcntl(fd, F_GETPIPE_SZ)` (обычно 64 КБ)
