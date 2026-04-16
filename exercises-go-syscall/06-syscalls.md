# 06. Системные вызовы

## Цель
Делать системные вызовы напрямую через `syscall` и `golang.org/x/sys/unix`, читать errno, работать с файловыми дескрипторами, получать информацию о процессе и ресурсах.

---

## Теория

### Пакеты для системных вызовов

| Пакет | Когда использовать |
|-------|-------------------|
| `syscall` | стандартная библиотека, стабильный API, но неполный |
| `golang.org/x/sys/unix` | расширенный, платформо-специфичный, предпочтителен для Linux |
| `golang.org/x/sys/windows` | для Windows |

### Как работает syscall

```
Go code → syscall.Syscall(SYS_READ, fd, buf, n)
                    ↓
           регистры: rax=SYS_READ, rdi=fd, rsi=&buf, rdx=n
                    ↓
              syscall инструкция (int 0x80 / syscall)
                    ↓
                  ядро
                    ↓
           возврат: rax=результат, rcx=errno (если < 0)
```

### errno

```go
_, _, errno := syscall.Syscall(syscall.SYS_GETPID, 0, 0, 0)
if errno != 0 {
    return fmt.Errorf("syscall failed: %w", errno)
}
// errno реализует error через Errno.Error()
```

### Установка зависимости

```bash
go get golang.org/x/sys
```

---

## Задания

### Задание 1. Прямой вызов getpid / getppid

```go
package main

import (
    "fmt"
    "syscall"
)

func main() {
    pid, _, _ := syscall.Syscall(syscall.SYS_GETPID, 0, 0, 0)
    ppid, _, _ := syscall.Syscall(syscall.SYS_GETPPID, 0, 0, 0)

    fmt.Printf("PID:  %d (os.Getpid: %d)\n", pid, syscall.Getpid())
    fmt.Printf("PPID: %d\n", ppid)

    // Уровнем выше: обёртки из syscall
    fmt.Printf("uid=%d gid=%d\n", syscall.Getuid(), syscall.Getgid())
    fmt.Printf("euid=%d egid=%d\n", syscall.Geteuid(), syscall.Getegid())
}
```

> 💡 Подсказка: `syscall.SYS_GETPID` — константа с номером системного вызова для текущей платформы. На Linux x86-64 это 39. На другой архитектуре число другое — поэтому номера не хардкодируют вручную.

### Задание 2. Информация о процессе через /proc

Прочитай `/proc/self/status` и извлеки VmRSS (resident set size):

```go
package main

import (
    "bufio"
    "fmt"
    "os"
    "strconv"
    "strings"
)

func getProcStatus(pid int) map[string]string {
    path := fmt.Sprintf("/proc/%d/status", pid)
    f, err := os.Open(path)
    if err != nil {
        return nil
    }
    defer f.Close()

    result := make(map[string]string)
    sc := bufio.NewScanner(f)
    for sc.Scan() {
        parts := strings.SplitN(sc.Text(), ":", 2)
        if len(parts) == 2 {
            result[strings.TrimSpace(parts[0])] = strings.TrimSpace(parts[1])
        }
    }
    return result
}

func main() {
    status := getProcStatus(os.Getpid())
    for _, key := range []string{"Name", "Pid", "VmRSS", "VmPeak", "Threads"} {
        fmt.Printf("%-12s %s\n", key+":", status[key])
    }

    // Парсим VmRSS в байты
    vmrss := status["VmRSS"] // "1234 kB"
    parts := strings.Fields(vmrss)
    if len(parts) == 2 {
        kb, _ := strconv.ParseInt(parts[0], 10, 64)
        fmt.Printf("Memory: %.2f MB\n", float64(kb)/1024)
    }
}
```

> 💡 Подсказка: `/proc/<pid>/maps` — карта виртуальной памяти. `/proc/<pid>/fd/` — символические ссылки на все открытые файловые дескрипторы. `/proc/<pid>/cmdline` — аргументы командной строки (разделённые `\0`).

### Задание 3. getrlimit / setrlimit

Прочитай и измени лимиты ресурсов:

```go
package main

import (
    "fmt"
    "syscall"
)

func printRlimit(resource int, name string) {
    var rl syscall.Rlimit
    if err := syscall.Getrlimit(resource, &rl); err != nil {
        fmt.Printf("%-20s error: %v\n", name, err)
        return
    }
    cur := fmt.Sprintf("%d", rl.Cur)
    if rl.Cur == syscall.RLIM_INFINITY {
        cur = "unlimited"
    }
    max := fmt.Sprintf("%d", rl.Max)
    if rl.Max == syscall.RLIM_INFINITY {
        max = "unlimited"
    }
    fmt.Printf("%-20s cur=%-12s max=%s\n", name, cur, max)
}

func main() {
    printRlimit(syscall.RLIMIT_NOFILE, "RLIMIT_NOFILE")
    printRlimit(syscall.RLIMIT_NPROC,  "RLIMIT_NPROC")
    printRlimit(syscall.RLIMIT_STACK,  "RLIMIT_STACK")
    printRlimit(syscall.RLIMIT_AS,     "RLIMIT_AS")

    // Ограничить число открытых файлов до 256
    if err := syscall.Setrlimit(syscall.RLIMIT_NOFILE, &syscall.Rlimit{
        Cur: 256,
        Max: 256,
    }); err != nil {
        fmt.Println("setrlimit:", err) // нужны права для увеличения Max
    }

    printRlimit(syscall.RLIMIT_NOFILE, "RLIMIT_NOFILE (new)")
}
```

> 💡 Подсказка: Soft limit (`Cur`) — текущий лимит для процесса. Hard limit (`Max`) — потолок, выше которого Soft не поднять без root. `ulimit -n` в bash изменяет Soft limit.

### Задание 4. Файловые дескрипторы и fcntl

Получи флаги файлового дескриптора и установи `O_NONBLOCK`:

```go
package main

import (
    "fmt"
    "os"
    "syscall"
)

func getFlags(fd uintptr) (int, error) {
    flags, _, errno := syscall.Syscall(syscall.SYS_FCNTL, fd, syscall.F_GETFL, 0)
    if errno != 0 {
        return 0, errno
    }
    return int(flags), nil
}

func setNonblocking(fd uintptr) error {
    flags, err := getFlags(fd)
    if err != nil {
        return err
    }
    _, _, errno := syscall.Syscall(syscall.SYS_FCNTL, fd, syscall.F_SETFL,
        uintptr(flags|syscall.O_NONBLOCK))
    if errno != 0 {
        return errno
    }
    return nil
}

func main() {
    f, _ := os.Open("/etc/hostname")
    defer f.Close()

    fd := f.Fd()
    flags, _ := getFlags(fd)
    fmt.Printf("fd=%d flags before: %04o\n", fd, flags)

    setNonblocking(fd)

    flags, _ = getFlags(fd)
    fmt.Printf("fd=%d flags after:  %04o (O_NONBLOCK=%04o)\n", fd, flags, syscall.O_NONBLOCK)
}
```

> 💡 Подсказка: `f.Fd()` переводит файл в блокирующий режим на Go — рантайм больше не будет использовать poller для этого fd. Вместо `f.Fd()` для системных вызовов лучше открывать файл через `syscall.Open`.

### Задание 5. uname — информация о системе

```go
package main

import (
    "fmt"
    "syscall"
    "unsafe"
)

func charsToString(chars []int8) string {
    b := make([]byte, 0, len(chars))
    for _, c := range chars {
        if c == 0 {
            break
        }
        b = append(b, byte(c))
    }
    return string(b)
}

func main() {
    var buf syscall.Utsname
    if err := syscall.Uname(&buf); err != nil {
        fmt.Println("uname:", err)
        return
    }

    _ = unsafe.Sizeof(buf) // убеждаемся что импорт нужен

    fmt.Printf("Sysname:  %s\n", charsToString(buf.Sysname[:]))
    fmt.Printf("Nodename: %s\n", charsToString(buf.Nodename[:]))
    fmt.Printf("Release:  %s\n", charsToString(buf.Release[:]))
    fmt.Printf("Machine:  %s\n", charsToString(buf.Machine[:]))
}
```

> 💡 Подсказка: `syscall.Utsname` содержит поля типа `[65]int8` или `[65]byte` в зависимости от платформы. Для кросс-платформенного кода используй `golang.org/x/sys/unix.Uname`.

### Задание 6. Мониторинг дескрипторов через /proc/self/fd

```go
package main

import (
    "fmt"
    "os"
    "path/filepath"
    "syscall"
)

func openFDs() []string {
    dir := "/proc/self/fd"
    entries, err := os.ReadDir(dir)
    if err != nil {
        return nil
    }
    var result []string
    for _, e := range entries {
        target, err := os.Readlink(filepath.Join(dir, e.Name()))
        if err != nil {
            continue
        }
        result = append(result, fmt.Sprintf("fd%s -> %s", e.Name(), target))
    }
    return result
}

func main() {
    fmt.Println("=== before open ===")
    for _, fd := range openFDs() {
        fmt.Println(" ", fd)
    }

    f1, _ := os.Open("/etc/hostname")
    f2, _ := os.Open("/etc/os-release")
    defer f1.Close()
    defer f2.Close()

    fmt.Println("\n=== after open 2 files ===")
    for _, fd := range openFDs() {
        fmt.Println(" ", fd)
    }

    // Проверяем лимит
    var rl syscall.Rlimit
    syscall.Getrlimit(syscall.RLIMIT_NOFILE, &rl)
    fmt.Printf("\nRLIMIT_NOFILE: %d\n", rl.Cur)
}
```

> 💡 Подсказка: утечка файловых дескрипторов — классическая ошибка. Следи чтобы каждый `os.Open` имел соответствующий `defer f.Close()`. Мониторить можно через `ls /proc/<pid>/fd | wc -l`.

---

## Чекпоинт

- [ ] Понимаешь разницу между `syscall` и `golang.org/x/sys/unix`
- [ ] Умеешь читать errno из возврата `syscall.Syscall`
- [ ] Знаешь как читать и изменять rlimit
- [ ] Понимаешь что `f.Fd()` переводит файл в блокирующий режим
- [ ] `/proc/self/` — основной источник информации о текущем процессе
- [ ] fcntl с `F_GETFL` / `F_SETFL` управляет флагами дескриптора
