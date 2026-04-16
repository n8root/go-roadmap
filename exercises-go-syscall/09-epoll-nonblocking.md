# 09. Неблокирующий I/O и epoll

## Цель
Понять как Go runtime использует epoll внутри, написать простой event loop на `syscall.EpollCreate1`, работать с неблокирующими сокетами вручную.

---

## Теория

### Как Go runtime использует epoll

```
Горутина вызывает conn.Read()
         ↓
    данных нет → горутина паркуется (не блокирует OS thread)
         ↓
    runtime добавляет fd в epoll
         ↓
    netpoller goroutine ждёт epoll_wait
         ↓
    данные пришли → горутина разбужена → получает данные
```

Go прячет всю сложность epoll за `net.Conn`. Но понимать механизм важно для:
- Написания высокопроизводительных серверов
- Работы с нестандартными fd (tty, evdev, inotify)
- Отладки производительности

### epoll API

```c
// Создать epoll instance
int epfd = epoll_create1(0);

// Зарегистрировать fd
struct epoll_event ev = { .events = EPOLLIN, .data.fd = sockfd };
epoll_ctl(epfd, EPOLL_CTL_ADD, sockfd, &ev);

// Ждать событий
int n = epoll_wait(epfd, events, MAX_EVENTS, timeout_ms);
```

### Флаги событий

| Флаг | Значение |
|------|----------|
| `EPOLLIN` | данные готовы к чтению |
| `EPOLLOUT` | буфер готов к записи |
| `EPOLLERR` | ошибка на fd |
| `EPOLLHUP` | соединение закрыто |
| `EPOLLET` | edge-triggered режим |
| `EPOLLONESHOT` | событие только один раз |

---

## Задания

### Задание 1. Наблюдение за netpoller Go

Прежде чем писать epoll самому, посмотри как Go использует его:

```go
package main

import (
    "fmt"
    "net"
    "os"
    "os/exec"
    "strconv"
    "strings"
    "time"
)

func main() {
    // Создаём несколько соединений
    ln, _ := net.Listen("tcp", "127.0.0.1:0")
    addr := ln.Addr().String()

    go func() {
        for {
            conn, err := ln.Accept()
            if err != nil {
                return
            }
            go func(c net.Conn) {
                time.Sleep(10 * time.Second)
                c.Close()
            }(conn)
        }
    }()

    conns := make([]net.Conn, 100)
    for i := range conns {
        conns[i], _ = net.Dial("tcp", addr)
    }

    // Посмотрим сколько fd использует процесс
    pid := os.Getpid()
    out, _ := exec.Command("ls", fmt.Sprintf("/proc/%d/fd", pid)).Output()
    fdCount := len(strings.Split(strings.TrimSpace(string(out)), "\n"))
    fmt.Printf("PID %d: %d open fds for %d connections\n", pid, fdCount, len(conns))

    // Найдём epoll fd
    for _, line := range strings.Split(string(out), "\n") {
        fdStr := strings.TrimSpace(line)
        if fdStr == "" {
            continue
        }
        fdNum, _ := strconv.Atoi(fdStr)
        link, _ := os.Readlink(fmt.Sprintf("/proc/%d/fd/%d", pid, fdNum))
        if strings.Contains(link, "eventpoll") {
            fmt.Printf("  fd %d -> %s  (Go's netpoller!)\n", fdNum, link)
        }
    }

    ln.Close()
    for _, c := range conns {
        c.Close()
    }
}
```

> 💡 Подсказка: в выводе `ls /proc/<pid>/fd` ты увидишь fd вида `anon_inode:[eventpoll]` — это и есть epoll instance, который Go runtime создал для своего netpoller.

### Задание 2. Простой epoll event loop для stdin

Читай stdin в неблокирующем режиме через epoll (упражнение на понимание механизма):

```go
package main

import (
    "fmt"
    "os"
    "syscall"
)

func main() {
    epfd, err := syscall.EpollCreate1(0)
    if err != nil {
        fmt.Fprintln(os.Stderr, "epoll_create1:", err)
        os.Exit(1)
    }
    defer syscall.Close(epfd)

    stdinFD := int(os.Stdin.Fd())

    // Переводим stdin в неблокирующий режим
    flags, _, errno := syscall.Syscall(syscall.SYS_FCNTL, uintptr(stdinFD), syscall.F_GETFL, 0)
    if errno != 0 {
        fmt.Fprintln(os.Stderr, "fcntl F_GETFL:", errno)
        os.Exit(1)
    }
    _, _, errno = syscall.Syscall(syscall.SYS_FCNTL, uintptr(stdinFD), syscall.F_SETFL,
        flags|syscall.O_NONBLOCK)
    if errno != 0 {
        fmt.Fprintln(os.Stderr, "fcntl F_SETFL:", errno)
        os.Exit(1)
    }

    // Регистрируем stdin в epoll
    event := syscall.EpollEvent{
        Events: syscall.EPOLLIN,
        Fd:     int32(stdinFD),
    }
    if err := syscall.EpollCtl(epfd, syscall.EPOLL_CTL_ADD, stdinFD, &event); err != nil {
        fmt.Fprintln(os.Stderr, "epoll_ctl:", err)
        os.Exit(1)
    }

    fmt.Println("event loop started, type something (Ctrl+D to exit):")
    events := make([]syscall.EpollEvent, 10)
    buf := make([]byte, 1024)

    for {
        n, err := syscall.EpollWait(epfd, events, 1000) // таймаут 1 сек
        if err != nil {
            if err == syscall.EINTR {
                continue
            }
            fmt.Fprintln(os.Stderr, "epoll_wait:", err)
            break
        }

        if n == 0 {
            fmt.Println("[tick: no events]")
            continue
        }

        for i := 0; i < n; i++ {
            if events[i].Events&syscall.EPOLLIN != 0 {
                nread, err := syscall.Read(stdinFD, buf)
                if nread > 0 {
                    fmt.Printf("read %d bytes: %q\n", nread, buf[:nread])
                }
                if err != nil || nread == 0 {
                    fmt.Println("EOF or error, exiting")
                    return
                }
            }
        }
    }
}
```

> 💡 Подсказка: `EINTR` возвращается при прерывании epoll_wait сигналом. Всегда обрабатывай его циклом `continue`. Это классический источник багов в event loop.

### Задание 3. Multi-fd epoll: мониторинг нескольких файлов

Следи за несколькими именованными пайпами одновременно:

```go
package main

import (
    "fmt"
    "os"
    "syscall"
)

func main() {
    // Создаём два FIFO
    fifos := []string{"/tmp/fifo1", "/tmp/fifo2"}
    for _, path := range fifos {
        os.Remove(path)
        if err := syscall.Mkfifo(path, 0600); err != nil {
            fmt.Fprintln(os.Stderr, "mkfifo:", err)
            os.Exit(1)
        }
    }
    defer func() {
        for _, p := range fifos { os.Remove(p) }
    }()

    fmt.Println("open fifos with: echo 'hello' > /tmp/fifo1")
    fmt.Println("                 echo 'world' > /tmp/fifo2")

    epfd, _ := syscall.EpollCreate1(0)
    defer syscall.Close(epfd)

    fdToPath := make(map[int32]string)

    for _, path := range fifos {
        // O_RDONLY|O_NONBLOCK — открыть без блокировки (не ждать writer)
        fd, err := syscall.Open(path, syscall.O_RDONLY|syscall.O_NONBLOCK, 0)
        if err != nil {
            fmt.Fprintln(os.Stderr, "open:", path, err)
            os.Exit(1)
        }
        fdToPath[int32(fd)] = path

        ev := syscall.EpollEvent{Events: syscall.EPOLLIN, Fd: int32(fd)}
        syscall.EpollCtl(epfd, syscall.EPOLL_CTL_ADD, fd, &ev)
        fmt.Printf("watching fd=%d path=%s\n", fd, path)
    }

    events := make([]syscall.EpollEvent, 8)
    buf := make([]byte, 4096)

    for {
        n, _ := syscall.EpollWait(epfd, events, 5000)
        if n == 0 {
            fmt.Println("[timeout, still waiting...]")
            continue
        }
        for i := 0; i < n; i++ {
            fd := int(events[i].Fd)
            path := fdToPath[events[i].Fd]
            nread, _ := syscall.Read(fd, buf)
            if nread > 0 {
                fmt.Printf("[%s] got: %q\n", path, buf[:nread])
            }
        }
    }
}
```

> 💡 Подсказка: `O_NONBLOCK` при открытии FIFO — открытие не блокирует даже без writer. Но `read()` вернёт `EAGAIN` если данных нет. Именно для этого мы используем epoll: он разбудит нас только когда данные появятся.

### Задание 4. Edge-triggered vs level-triggered

```go
package main

import (
    "fmt"
    "os"
    "syscall"
)

// Level-triggered (по умолчанию): epoll_wait срабатывает пока данные есть
// Edge-triggered (EPOLLET): срабатывает ТОЛЬКО при новых данных
// При ET нужно читать до EAGAIN!

func demonstrateET() {
    r, w, _ := os.Pipe()
    rfd := int(r.Fd())

    // Переводим в неблокирующий режим
    flags, _, _ := syscall.Syscall(syscall.SYS_FCNTL, uintptr(rfd), syscall.F_GETFL, 0)
    syscall.Syscall(syscall.SYS_FCNTL, uintptr(rfd), syscall.F_SETFL, flags|syscall.O_NONBLOCK)

    epfd, _ := syscall.EpollCreate1(0)
    defer syscall.Close(epfd)

    // Регистрируем с EPOLLET (edge-triggered)
    ev := syscall.EpollEvent{
        Events: syscall.EPOLLIN | syscall.EPOLLET,
        Fd:     int32(rfd),
    }
    syscall.EpollCtl(epfd, syscall.EPOLL_CTL_ADD, rfd, &ev)

    // Пишем данные
    w.WriteString("hello world")
    w.Close()

    events := make([]syscall.EpollEvent, 4)
    buf := make([]byte, 5) // маленький буфер — прочитаем не всё за раз

    fmt.Println("edge-triggered читаем до EAGAIN:")
    for {
        n, _ := syscall.EpollWait(epfd, events, 100)
        if n == 0 {
            fmt.Println("  [timeout, нет новых событий — ET не сработал повторно!]")
            break
        }
        fmt.Printf("  epoll_wait вернул %d событий\n", n)
        // При ET ОБЯЗАНЫ прочитать всё до EAGAIN
        for {
            nread, err := syscall.Read(rfd, buf)
            if nread > 0 {
                fmt.Printf("    read: %q\n", buf[:nread])
            }
            if err == syscall.EAGAIN {
                fmt.Println("    EAGAIN — прочитали всё")
                break
            }
            if nread == 0 || err != nil {
                break
            }
        }
    }
    r.Close()
}

func main() {
    demonstrateET()
}
```

> 💡 Подсказка: Go runtime использует edge-triggered epoll (`EPOLLET`) для максимальной производительности. Именно поэтому Go поллер не блокирует OS thread при ожидании I/O.

### Задание 5. inotify — слежение за файловой системой

```go
package main

import (
    "fmt"
    "os"
    "syscall"
    "unsafe"
)

func main() {
    fd, err := syscall.InotifyInit1(syscall.IN_CLOEXEC | syscall.IN_NONBLOCK)
    if err != nil {
        fmt.Fprintln(os.Stderr, "inotify_init:", err)
        os.Exit(1)
    }
    defer syscall.Close(fd)

    watchDir := "/tmp"
    wd, err := syscall.InotifyAddWatch(fd, watchDir,
        syscall.IN_CREATE|syscall.IN_DELETE|syscall.IN_MODIFY)
    if err != nil {
        fmt.Fprintln(os.Stderr, "inotify_add_watch:", err)
        os.Exit(1)
    }
    fmt.Printf("watching %s (wd=%d)\n", watchDir, wd)

    // Добавим в epoll
    epfd, _ := syscall.EpollCreate1(0)
    defer syscall.Close(epfd)
    ev := syscall.EpollEvent{Events: syscall.EPOLLIN, Fd: int32(fd)}
    syscall.EpollCtl(epfd, syscall.EPOLL_CTL_ADD, fd, &ev)

    events := make([]syscall.EpollEvent, 4)
    buf := make([]byte, 4096)

    fmt.Println("try: touch /tmp/testfile ; rm /tmp/testfile")
    for {
        n, _ := syscall.EpollWait(epfd, events, 5000)
        if n == 0 {
            fmt.Println("[still watching...]")
            continue
        }

        nread, _ := syscall.Read(fd, buf)
        offset := 0
        for offset < nread {
            if offset+syscall.SizeofInotifyEvent > nread {
                break
            }
            event := (*syscall.InotifyEvent)(unsafe.Pointer(&buf[offset]))
            nameLen := int(event.Len)
            name := ""
            if nameLen > 0 && offset+int(syscall.SizeofInotifyEvent)+nameLen <= nread {
                nameBytes := buf[offset+int(syscall.SizeofInotifyEvent):][:nameLen]
                for i, b := range nameBytes {
                    if b == 0 {
                        name = string(nameBytes[:i])
                        break
                    }
                }
            }
            mask := event.Mask
            action := "?"
            switch {
            case mask&syscall.IN_CREATE != 0:
                action = "CREATE"
            case mask&syscall.IN_DELETE != 0:
                action = "DELETE"
            case mask&syscall.IN_MODIFY != 0:
                action = "MODIFY"
            }
            fmt.Printf("  %-8s %s/%s\n", action, watchDir, name)
            offset += int(syscall.SizeofInotifyEvent) + nameLen
        }
    }
}
```

> 💡 Подсказка: inotify — Linux-specific. Для кросс-платформенного слежения используй `github.com/fsnotify/fsnotify`, которая использует inotify на Linux, kqueue на macOS, ReadDirectoryChangesW на Windows.

---

## Чекпоинт

- [ ] Понимаешь как Go runtime использует epoll внутри
- [ ] Level-triggered vs edge-triggered: при ET читаем до EAGAIN
- [ ] `EINTR` от epoll_wait обрабатывается через `continue`
- [ ] `O_NONBLOCK` обязателен при использовании epoll вручную
- [ ] inotify — механизм слежения за ФС в Linux
- [ ] Для production-кода используй абстракции Go: `net.Conn`, `fsnotify`
