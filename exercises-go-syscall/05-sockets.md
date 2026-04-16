# 05. Сокеты низкого уровня

## Цель
Работать с TCP, UDP и Unix-domain сокетами напрямую через пакет `net`, понимать жизненный цикл соединения, тайм-ауты, keep-alive и `net.Conn` как интерфейс.

---

## Теория

### Типы сокетов

| Тип | Пакет `net` | Описание |
|-----|-------------|----------|
| TCP | `net.Listen("tcp", ...)` | надёжный поток байтов |
| UDP | `net.ListenPacket("udp", ...)` | датаграммы, без соединения |
| Unix stream | `net.Listen("unix", ...)` | как TCP, но внутри ОС |
| Unix datagram | `net.ListenPacket("unixgram", ...)` | как UDP, но внутри ОС |

### Жизненный цикл TCP-сервера

```
net.Listen → for { l.Accept → conn → goroutine }
                                      ↓
                               io.Copy / Read+Write → conn.Close
```

### Тайм-ауты

```go
conn.SetDeadline(time.Now().Add(30 * time.Second))      // read+write
conn.SetReadDeadline(time.Now().Add(10 * time.Second))  // только read
conn.SetWriteDeadline(time.Now().Add(5 * time.Second))  // только write
```

Тайм-аут — не отмена операции, а абсолютное время. Его нужно обновлять перед каждой операцией в долгих соединениях.

### net.Conn как интерфейс

```go
type Conn interface {
    Read(b []byte) (n int, err error)
    Write(b []byte) (n int, err error)
    Close() error
    LocalAddr() Addr
    RemoteAddr() Addr
    SetDeadline(t time.Time) error
    SetReadDeadline(t time.Time) error
    SetWriteDeadline(t time.Time) error
}
```

Любой `net.Conn` — это `io.ReadWriteCloser`, поэтому с ним работают `bufio`, `json.Decoder`, `io.Copy` и другие.

---

## Задания

### Задание 1. TCP echo-сервер

Напиши сервер, который возвращает клиенту то, что он прислал (echo), и клиент для его тестирования:

```go
// server/main.go
package main

import (
    "fmt"
    "io"
    "net"
    "os"
)

func handleConn(conn net.Conn) {
    defer conn.Close()
    remote := conn.RemoteAddr()
    fmt.Printf("new connection from %s\n", remote)
    n, err := io.Copy(conn, conn) // читаем и тут же пишем обратно
    fmt.Printf("closed %s (copied %d bytes): %v\n", remote, n, err)
}

func main() {
    ln, err := net.Listen("tcp", ":9000")
    if err != nil {
        fmt.Fprintln(os.Stderr, err)
        os.Exit(1)
    }
    fmt.Println("echo server on :9000")
    for {
        conn, err := ln.Accept()
        if err != nil {
            fmt.Fprintln(os.Stderr, "accept:", err)
            continue
        }
        go handleConn(conn)
    }
}
```

```bash
go run server/main.go &
echo "hello world" | nc localhost 9000
```

> 💡 Подсказка: `io.Copy` завершится когда клиент закроет соединение (EOF). Для протоколов с явными сообщениями используй `bufio.Scanner` или `encoding/binary`.

### Задание 2. TCP-сервер с протоколом длина+данные

Реализуй протокол: 4 байта (big-endian uint32) — длина сообщения, затем сами байты:

```go
package main

import (
    "encoding/binary"
    "fmt"
    "io"
    "net"
    "os"
)

func readMsg(r io.Reader) ([]byte, error) {
    var length uint32
    if err := binary.Read(r, binary.BigEndian, &length); err != nil {
        return nil, err
    }
    buf := make([]byte, length)
    _, err := io.ReadFull(r, buf)
    return buf, err
}

func writeMsg(w io.Writer, msg []byte) error {
    if err := binary.Write(w, binary.BigEndian, uint32(len(msg))); err != nil {
        return err
    }
    _, err := w.Write(msg)
    return err
}

func handleConn(conn net.Conn) {
    defer conn.Close()
    for {
        msg, err := readMsg(conn)
        if err != nil {
            return
        }
        fmt.Printf("got: %q\n", msg)
        if err := writeMsg(conn, append([]byte("echo: "), msg...)); err != nil {
            return
        }
    }
}

func main() {
    ln, _ := net.Listen("tcp", ":9001")
    fmt.Println("framed echo on :9001")
    for {
        conn, _ := ln.Accept()
        go handleConn(conn)
    }
}
```

> 💡 Подсказка: `io.ReadFull` гарантирует чтение ровно N байт — в отличие от `Read`, который может вернуть меньше. Никогда не считай, что TCP доставляет сообщения целиком.

### Задание 3. UDP — сервер времени

```go
package main

import (
    "fmt"
    "net"
    "os"
    "time"
)

func main() {
    pc, err := net.ListenPacket("udp", ":9002")
    if err != nil {
        fmt.Fprintln(os.Stderr, err)
        os.Exit(1)
    }
    defer pc.Close()
    fmt.Println("UDP time server on :9002")

    buf := make([]byte, 1024)
    for {
        n, addr, err := pc.ReadFrom(buf)
        if err != nil {
            fmt.Fprintln(os.Stderr, err)
            continue
        }
        fmt.Printf("request from %s: %q\n", addr, buf[:n])
        ts := time.Now().Format(time.RFC3339Nano)
        pc.WriteTo([]byte(ts), addr)
    }
}
```

Клиент:
```bash
echo "time?" | nc -u localhost 9002
```

> 💡 Подсказка: UDP не гарантирует доставку и порядок. Для надёжных протоколов поверх UDP смотри QUIC (`golang.org/x/net/quic`) или DTLS.

### Задание 4. Unix domain socket

Unix-сокеты быстрее TCP для локального IPC (нет TCP-стека):

```go
// server
package main

import (
    "bufio"
    "fmt"
    "net"
    "os"
)

const sockPath = "/tmp/demo.sock"

func main() {
    os.Remove(sockPath) // удалить старый сокет если есть
    ln, err := net.Listen("unix", sockPath)
    if err != nil {
        fmt.Fprintln(os.Stderr, err)
        os.Exit(1)
    }
    defer os.Remove(sockPath)
    fmt.Println("unix socket server at", sockPath)

    for {
        conn, _ := ln.Accept()
        go func(c net.Conn) {
            defer c.Close()
            sc := bufio.NewScanner(c)
            for sc.Scan() {
                fmt.Fprintf(c, "got: %s\n", sc.Text())
            }
        }(conn)
    }
}
```

Клиент:
```bash
nc -U /tmp/demo.sock
```

> 💡 Подсказка: Unix-сокет — файл в ФС. Права на него управляют доступом. `os.Remove` перед `Listen` обязателен: если программа упала без чистки, сокет остаётся на диске.

### Задание 5. Тайм-ауты и Keep-Alive

Реализуй TCP-сервер, который разрывает соединение если клиент молчит 5 секунд:

```go
package main

import (
    "bufio"
    "fmt"
    "net"
    "os"
    "time"
)

func handleConn(conn net.Conn) {
    defer conn.Close()
    sc := bufio.NewScanner(conn)
    for {
        conn.SetReadDeadline(time.Now().Add(5 * time.Second))
        if !sc.Scan() {
            if err := sc.Err(); err != nil {
                if netErr, ok := err.(net.Error); ok && netErr.Timeout() {
                    fmt.Fprintf(os.Stderr, "%s: idle timeout\n", conn.RemoteAddr())
                } else {
                    fmt.Fprintf(os.Stderr, "%s: %v\n", conn.RemoteAddr(), err)
                }
            }
            return
        }
        fmt.Fprintf(conn, "echo: %s\n", sc.Text())
    }
}

func main() {
    ln, _ := net.Listen("tcp", ":9003")
    fmt.Println("timeout echo on :9003 (5s idle timeout)")
    for {
        conn, _ := ln.Accept()
        // Включаем TCP keep-alive на уровне сокета
        if tc, ok := conn.(*net.TCPConn); ok {
            tc.SetKeepAlive(true)
            tc.SetKeepAlivePeriod(30 * time.Second)
        }
        go handleConn(conn)
    }
}
```

> 💡 Подсказка: различай **application-level timeout** (через `SetDeadline`) и **TCP keep-alive** (через `SetKeepAlive`). Keep-alive обнаруживает «мёртвые» соединения на уровне ОС; deadline — контролирует поведение программы.

### Задание 6. Диалер с настройками

Клиент с кастомным `net.Dialer`:

```go
package main

import (
    "context"
    "fmt"
    "net"
    "net/http"
    "os"
    "time"
)

func main() {
    dialer := &net.Dialer{
        Timeout:   5 * time.Second,  // максимум на установку соединения
        KeepAlive: 30 * time.Second,
        DualStack: true,             // IPv4 + IPv6
    }

    transport := &http.Transport{
        DialContext: dialer.DialContext,
        MaxIdleConns:        100,
        IdleConnTimeout:     90 * time.Second,
        TLSHandshakeTimeout: 5 * time.Second,
    }

    client := &http.Client{
        Transport: transport,
        Timeout:   10 * time.Second,
    }

    resp, err := client.Get("https://example.com")
    if err != nil {
        fmt.Fprintln(os.Stderr, err)
        os.Exit(1)
    }
    defer resp.Body.Close()
    fmt.Println("status:", resp.Status)

    // Прямое TCP-соединение с диалером
    ctx, cancel := context.WithTimeout(context.Background(), 3*time.Second)
    defer cancel()
    conn, err := dialer.DialContext(ctx, "tcp", "example.com:80")
    if err != nil {
        fmt.Fprintln(os.Stderr, "dial:", err)
        os.Exit(1)
    }
    conn.Close()
    fmt.Println("direct dial ok")
}
```

> 💡 Подсказка: стандартный `http.DefaultTransport` использует дефолтный `net.Dialer`. Для production-сервисов всегда создавай кастомный `http.Client` с явными таймаутами — дефолты слишком мягкие.

---

## Чекпоинт

- [ ] Понимаешь разницу TCP / UDP / Unix-socket
- [ ] `io.ReadFull` используется для чтения ровно N байт
- [ ] Тайм-ауты устанавливаются через `SetDeadline` / `SetReadDeadline`
- [ ] TCP keep-alive включается через `(*net.TCPConn).SetKeepAlive`
- [ ] Unix-сокет удаляется перед `Listen` и после завершения
- [ ] `net.Dialer` позволяет настроить параметры соединения
