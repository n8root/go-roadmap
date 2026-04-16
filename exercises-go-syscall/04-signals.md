# 04. Сигналы

## Цель
Перехватывать UNIX-сигналы, реализовывать graceful shutdown, пересылать сигналы дочерним процессам и понимать, какие сигналы нельзя перехватить.

---

## Теория

### Сигналы и их значения

| Сигнал | Значение | Действие по умолчанию | Перехватываем? |
|--------|----------|----------------------|----------------|
| SIGINT | 2 | завершение | да (Ctrl+C) |
| SIGTERM | 15 | завершение | да |
| SIGKILL | 9 | немедленное убийство | **нет** |
| SIGSTOP | 19 | пауза | **нет** |
| SIGHUP | 1 | перезагрузка конфига (договорённость) | да |
| SIGPIPE | 13 | запись в закрытый pipe | да |
| SIGUSR1/2 | 10/12 | пользовательские | да |

### Базовый перехват

```go
import (
    "os"
    "os/signal"
    "syscall"
)

sigs := make(chan os.Signal, 1)
signal.Notify(sigs, syscall.SIGTERM, syscall.SIGINT)

go func() {
    sig := <-sigs
    fmt.Println("received:", sig)
    // cleanup...
    os.Exit(0)
}()
```

### signal.NotifyContext (Go 1.16+)

```go
ctx, stop := signal.NotifyContext(context.Background(), syscall.SIGTERM, syscall.SIGINT)
defer stop()

// ctx отменяется при получении сигнала
<-ctx.Done()
fmt.Println("shutting down:", ctx.Err())
```

---

## Задания

### Задание 1. Graceful shutdown HTTP-сервера

Реализуй сервер, который корректно завершает работу по SIGTERM/SIGINT, дожидаясь обработки текущих запросов:

```go
package main

import (
    "context"
    "fmt"
    "net/http"
    "os"
    "os/signal"
    "syscall"
    "time"
)

func main() {
    mux := http.NewServeMux()
    mux.HandleFunc("/", func(w http.ResponseWriter, r *http.Request) {
        time.Sleep(2 * time.Second) // имитация долгого запроса
        fmt.Fprintln(w, "hello")
    })

    srv := &http.Server{Addr: ":8080", Handler: mux}

    // Запускаем сервер в фоне
    go func() {
        fmt.Println("listening on :8080")
        if err := srv.ListenAndServe(); err != http.ErrServerClosed {
            fmt.Fprintln(os.Stderr, "server error:", err)
            os.Exit(1)
        }
    }()

    // Ждём сигнала
    ctx, stop := signal.NotifyContext(context.Background(), syscall.SIGTERM, syscall.SIGINT)
    defer stop()
    <-ctx.Done()

    fmt.Println("shutting down...")
    shutdownCtx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
    defer cancel()

    if err := srv.Shutdown(shutdownCtx); err != nil {
        fmt.Fprintln(os.Stderr, "shutdown error:", err)
        os.Exit(1)
    }
    fmt.Println("server stopped gracefully")
}
```

Тест:
```bash
go run . &
curl http://localhost:8080/ &   # запрос в фоне
kill -TERM $(pgrep -f 'go run') # посылаем SIGTERM
# сервер дожидается завершения запроса
```

> 💡 Подсказка: `http.Server.Shutdown` закрывает idle-соединения немедленно, а активным даёт завершиться. Это идиоматичный паттерн graceful shutdown в Go.

### Задание 2. Перезагрузка конфига по SIGHUP

```go
package main

import (
    "fmt"
    "os"
    "os/signal"
    "sync/atomic"
    "syscall"
    "time"
    "unsafe"
)

type Config struct {
    LogLevel string
}

var currentConfig atomic.Pointer[Config]

func loadConfig() *Config {
    // В реальности — читаем файл
    return &Config{LogLevel: fmt.Sprintf("level-%d", time.Now().Unix()%3)}
}

func main() {
    currentConfig.Store(loadConfig())
    fmt.Println("loaded:", currentConfig.Load().LogLevel)

    sigs := make(chan os.Signal, 1)
    signal.Notify(sigs, syscall.SIGHUP)

    go func() {
        for range sigs {
            cfg := loadConfig()
            currentConfig.Store(cfg)
            fmt.Println("reloaded config:", cfg.LogLevel)
        }
    }()

    // Рабочий цикл
    for i := 0; i < 30; i++ {
        fmt.Printf("using config: %s\n", currentConfig.Load().LogLevel)
        time.Sleep(time.Second)
    }
    _ = unsafe.Sizeof(0) // подавить предупреждение
}
```

Тест:
```bash
go run . &
kill -HUP $!   # перезагрузить конфиг
kill -HUP $!   # ещё раз
kill $!
```

> 💡 Подсказка: `atomic.Pointer[T]` (Go 1.19+) — lock-free замена `sync.RWMutex` для указателей на неизменяемые структуры. Пишем один раз целиком, читаем без блокировок.

### Задание 3. Пересылка сигналов дочернему процессу

При получении SIGINT родитель должен послать SIGTERM дочернему процессу (а не SIGKILL):

```go
package main

import (
    "fmt"
    "os"
    "os/exec"
    "os/signal"
    "syscall"
    "time"
)

func main() {
    cmd := exec.Command("bash", "-c", `
        trap 'echo "child: caught SIGTERM, cleaning up..."; sleep 1; echo "child: done"' TERM
        echo "child started, PID $$"
        sleep 60
    `)
    cmd.Stdout = os.Stdout
    cmd.Stderr = os.Stderr

    if err := cmd.Start(); err != nil {
        fmt.Fprintln(os.Stderr, err)
        os.Exit(1)
    }
    fmt.Printf("parent: child PID = %d\n", cmd.Process.Pid)

    sigs := make(chan os.Signal, 1)
    signal.Notify(sigs, syscall.SIGINT, syscall.SIGTERM)

    go func() {
        sig := <-sigs
        fmt.Printf("parent: got %s, forwarding SIGTERM to child\n", sig)
        cmd.Process.Signal(syscall.SIGTERM)
    }()

    if err := cmd.Wait(); err != nil {
        fmt.Println("parent: child exited:", err)
    }
    time.Sleep(100 * time.Millisecond)
    fmt.Println("parent: done")
}
```

> 💡 Подсказка: если дочерний процесс запускает собственные дочерние процессы, правильнее посылать сигнал группе процессов: `syscall.Kill(-cmd.Process.Pid, syscall.SIGTERM)`. Для этого установи `cmd.SysProcAttr = &syscall.SysProcAttr{Setpgid: true}`.

### Задание 4. Игнорирование и восстановление сигнала

```go
package main

import (
    "fmt"
    "os"
    "os/signal"
    "syscall"
    "time"
)

func main() {
    // Игнорируем SIGINT на 3 секунды
    signal.Ignore(syscall.SIGINT)
    fmt.Println("SIGINT ignored for 3 seconds, try Ctrl+C")
    time.Sleep(3 * time.Second)

    // Восстанавливаем поведение по умолчанию
    signal.Reset(syscall.SIGINT)

    // Регистрируем обработчик
    sigs := make(chan os.Signal, 1)
    signal.Notify(sigs, syscall.SIGINT)

    fmt.Println("now listening for SIGINT, press Ctrl+C")
    sig := <-sigs
    fmt.Printf("received: %v\n", sig)
    os.Exit(0)
}
```

> 💡 Подсказка: `signal.Ignore` устанавливает `SIG_IGN`, `signal.Reset` — `SIG_DFL`. Никогда не игнорируй SIGCHLD в серьёзных программах — это сломает `cmd.Wait()`.

### Задание 5. Self-pipe trick и select

Объединяй сигналы с другими каналами через `select`, используя буферизованный канал:

```go
package main

import (
    "fmt"
    "os"
    "os/signal"
    "syscall"
    "time"
)

func main() {
    sigs   := make(chan os.Signal, 1)
    ticker := time.NewTicker(time.Second)
    done   := make(chan struct{})

    signal.Notify(sigs, syscall.SIGINT, syscall.SIGTERM)

    go func() {
        defer close(done)
        for {
            select {
            case t := <-ticker.C:
                fmt.Println("tick:", t.Format(time.TimeOnly))
            case sig := <-sigs:
                fmt.Printf("\nreceived %s, stopping\n", sig)
                ticker.Stop()
                return
            }
        }
    }()

    <-done
    // Здесь можно делать cleanup
    fmt.Println("cleanup done")
    os.Exit(0)
}
```

> 💡 Подсказка: буфер канала `make(chan os.Signal, 1)` обязателен. Если сигнал придёт в момент, когда горутина не готова читать, рантайм Go **не будет** блокировать отправку — он просто потеряет сигнал без буфера.

---

## Чекпоинт

- [ ] `signal.Notify` вызван с буферизованным каналом
- [ ] `signal.NotifyContext` используется для интеграции с `context`
- [ ] Graceful shutdown ждёт завершения текущих запросов
- [ ] SIGHUP используется для перезагрузки конфигурации без рестарта
- [ ] Сигналы дочерним процессам посылаются через `cmd.Process.Signal`
- [ ] SIGKILL (9) и SIGSTOP (19) нельзя перехватить
