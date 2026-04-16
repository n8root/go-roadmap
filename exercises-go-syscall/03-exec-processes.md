# 03. Запуск процессов

## Цель
Запускать внешние процессы через `os/exec`, захватывать их stdin/stdout/stderr, управлять окружением и жизненным циклом, использовать `os.Process` для низкоуровневого контроля.

---

## Теория

### exec.Command

```go
import "os/exec"

cmd := exec.Command("ls", "-la", "/tmp")

// Захватить вывод целиком
out, err := cmd.Output()      // stdout; stderr идёт в /dev/null
out, err := cmd.CombinedOutput() // stdout + stderr вместе

// Только запустить (без захвата)
err := cmd.Run()
```

### Потоки ввода/вывода

```go
cmd := exec.Command("grep", "error")
cmd.Stdin  = strings.NewReader("no error here\nerror: something\n")
cmd.Stdout = os.Stdout
cmd.Stderr = os.Stderr
cmd.Run()
```

### Окружение процесса

```go
cmd := exec.Command("env")
cmd.Env = []string{"FOO=bar", "HOME=/tmp"} // заменяет всё окружение

// Унаследовать + добавить переменную:
cmd.Env = append(os.Environ(), "MY_VAR=hello")
```

### Асинхронный запуск

```go
cmd := exec.Command("sleep", "5")
cmd.Start()          // запускает без ожидания

// позже:
err := cmd.Wait()    // ждём завершения
```

### Контекст и таймаут

```go
ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
defer cancel()

cmd := exec.CommandContext(ctx, "sleep", "10")
err := cmd.Run()
// err == context.DeadlineExceeded после 5 секунд
```

---

## Задания

### Задание 1. Захват вывода команды

Запусти `git log --oneline -5` и выведи каждый коммит с нумерацией:

```go
package main

import (
    "fmt"
    "os"
    "os/exec"
    "strings"
)

func main() {
    cmd := exec.Command("git", "log", "--oneline", "-5")
    out, err := cmd.Output()
    if err != nil {
        // ExitError содержит stderr от git
        if exitErr, ok := err.(*exec.ExitError); ok {
            fmt.Fprintf(os.Stderr, "git error: %s\n", exitErr.Stderr)
        }
        os.Exit(1)
    }

    lines := strings.Split(strings.TrimSpace(string(out)), "\n")
    for i, line := range lines {
        fmt.Printf("%d: %s\n", i+1, line)
    }
}
```

> 💡 Подсказка: `exec.ErrNotFound` возвращается, если команда не найдена в `$PATH`. Проверяй через `errors.Is(err, exec.ErrNotFound)`.

### Задание 2. Пайп между командами

Реализуй аналог `ps aux | grep go` на Go, не используя shell:

```go
package main

import (
    "fmt"
    "os"
    "os/exec"
)

func main() {
    ps   := exec.Command("ps", "aux")
    grep := exec.Command("grep", "go")

    // Соединяем stdout ps → stdin grep
    pipe, err := ps.StdoutPipe()
    if err != nil {
        fmt.Fprintln(os.Stderr, err)
        os.Exit(1)
    }
    grep.Stdin  = pipe
    grep.Stdout = os.Stdout
    grep.Stderr = os.Stderr

    ps.Start()
    grep.Start()

    ps.Wait()
    grep.Wait()
}
```

> 💡 Подсказка: при передаче вывода через пайп важна последовательность: сначала `Start()` второй команды, потом `Wait()` первой. Иначе возможен дедлок при заполнении буфера пайпа.

### Задание 3. Таймаут с контекстом

Напиши функцию `runWithTimeout(timeout time.Duration, name string, args ...string) ([]byte, error)`:

```go
package main

import (
    "context"
    "fmt"
    "os"
    "time"
    "os/exec"
)

func runWithTimeout(timeout time.Duration, name string, args ...string) ([]byte, error) {
    ctx, cancel := context.WithTimeout(context.Background(), timeout)
    defer cancel()

    cmd := exec.CommandContext(ctx, name, args...)
    out, err := cmd.Output()
    if ctx.Err() == context.DeadlineExceeded {
        return nil, fmt.Errorf("command timed out after %s", timeout)
    }
    return out, err
}

func main() {
    out, err := runWithTimeout(2*time.Second, "sleep", "1")
    fmt.Printf("sleep 1s: out=%q err=%v\n", out, err)

    out, err = runWithTimeout(1*time.Second, "sleep", "5")
    fmt.Printf("sleep 5s: out=%q err=%v\n", out, err)

    _ = os.Stdout
}
```

> 💡 Подсказка: `exec.CommandContext` посылает `SIGKILL` процессу по истечению контекста. Чтобы послать `SIGTERM` и дать процессу корректно завершиться, используй `cmd.WaitDelay` (Go 1.20+) или отправляй сигнал вручную через `cmd.Process.Signal`.

### Задание 4. Кастомное окружение и рабочая директория

```go
package main

import (
    "fmt"
    "os"
    "os/exec"
)

func main() {
    cmd := exec.Command("bash", "-c", `echo "CWD=$PWD, USER=$USER, CUSTOM=$CUSTOM"`)
    cmd.Dir = "/tmp"
    cmd.Env = []string{
        "USER=testuser",
        "CUSTOM=hello-from-go",
        "HOME=/tmp",
        "PATH=/usr/bin:/bin",
    }
    cmd.Stdout = os.Stdout
    cmd.Stderr = os.Stderr

    if err := cmd.Run(); err != nil {
        fmt.Fprintln(os.Stderr, err)
        os.Exit(1)
    }
}
```

Задание: измени пример так, чтобы наследовать окружение родительского процесса, но добавить одну переменную `APP_MODE=production`.

> 💡 Подсказка: `cmd.Dir` устанавливает рабочую директорию дочернего процесса. Если не задан — наследуется от родителя (`os.Getwd()`).

### Задание 5. Мониторинг дочернего процесса

Запусти долгоживущий процесс, читай его stdout построчно и обнаруживай завершение:

```go
package main

import (
    "bufio"
    "fmt"
    "os"
    "os/exec"
    "time"
)

func main() {
    cmd := exec.Command("bash", "-c", `
        for i in 1 2 3; do
            echo "tick $i"
            sleep 0.5
        done
    `)

    stdout, err := cmd.StdoutPipe()
    if err != nil {
        fmt.Fprintln(os.Stderr, err)
        os.Exit(1)
    }

    start := time.Now()
    if err := cmd.Start(); err != nil {
        fmt.Fprintln(os.Stderr, err)
        os.Exit(1)
    }
    fmt.Printf("started PID %d\n", cmd.Process.Pid)

    scanner := bufio.NewScanner(stdout)
    for scanner.Scan() {
        fmt.Printf("[%5.2fs] %s\n", time.Since(start).Seconds(), scanner.Text())
    }

    if err := cmd.Wait(); err != nil {
        fmt.Fprintf(os.Stderr, "process exited: %v\n", err)
        os.Exit(1)
    }
    fmt.Printf("process finished in %s\n", time.Since(start).Round(time.Millisecond))
}
```

> 💡 Подсказка: `cmd.Process.Pid` доступен после `cmd.Start()`. Используй `cmd.ProcessState.ExitCode()` после `cmd.Wait()` для получения кода возврата.

### Задание 6. exec.LookPath и проверка наличия команды

```go
package main

import (
    "fmt"
    "os/exec"
)

func mustHave(tools ...string) {
    for _, t := range tools {
        path, err := exec.LookPath(t)
        if err != nil {
            fmt.Printf("MISSING: %s (not found in PATH)\n", t)
        } else {
            fmt.Printf("OK:      %s -> %s\n", t, path)
        }
    }
}

func main() {
    mustHave("git", "docker", "kubectl", "nonexistent-tool")
}
```

> 💡 Подсказка: `exec.LookPath` обходит директории из `$PATH`. Это тот же механизм, что shell использует при выполнении команды без полного пути.

---

## Чекпоинт

- [ ] Различаешь `cmd.Run()`, `cmd.Output()`, `cmd.Start()` + `cmd.Wait()`
- [ ] Перехватываешь `*exec.ExitError` для чтения stderr и кода возврата
- [ ] Знаешь, как соединить stdout одной команды со stdin другой
- [ ] Используешь `exec.CommandContext` для таймаутов
- [ ] Понимаешь, что `cmd.Env = nil` наследует окружение родителя
