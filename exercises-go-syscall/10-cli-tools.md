# 10. Сборка CLI-инструментов

## Цель
Собирать production-ready CLI-утилиты: подкоманды, правильные коды выхода, обработка stdin/stdout/stderr, TTY-detection, прогресс-бары, кросс-компиляция.

---

## Теория

### Архитектура CLI

```
main()
  └─ parseArgs / cobra.Execute
       ├─ cmd: version  → вывод версии, exit 0
       ├─ cmd: run      → основная логика
       │    ├─ валидация аргументов → exit 2 при ошибке
       │    ├─ I/O через os.Stdin/Stdout/Stderr
       │    ├─ graceful shutdown (сигналы)
       │    └─ exit 0 (успех) / exit 1 (ошибка)
       └─ cmd: help     → авто-генерация
```

### Коды выхода (конвенция)

| Код | Значение |
|-----|----------|
| 0 | успех |
| 1 | общая ошибка |
| 2 | неверный вызов / аргументы |
| 126 | нет прав на выполнение |
| 127 | команда не найдена |
| 130 | завершён по Ctrl+C (SIGINT) |

### Детектирование TTY

```go
import "golang.org/x/term"

if term.IsTerminal(int(os.Stdout.Fd())) {
    // stdout — терминал: цвет, прогресс-бар OK
} else {
    // stdout → файл или пайп: только plain text
}
```

---

## Задания

### Задание 1. Multi-command CLI со стандартным `flag`

Реализуй утилиту `gotool` с подкомандами `count` и `upper` без внешних зависимостей:

```go
package main

import (
    "bufio"
    "flag"
    "fmt"
    "os"
    "strings"
)

func cmdCount(args []string) int {
    fs := flag.NewFlagSet("count", flag.ExitOnError)
    words := fs.Bool("w", false, "count words instead of lines")
    fs.Parse(args)

    sc := bufio.NewScanner(os.Stdin)
    sc.Split(func() bufio.SplitFunc {
        if *words {
            return bufio.ScanWords
        }
        return bufio.ScanLines
    }())
    n := 0
    for sc.Scan() {
        n++
    }
    fmt.Println(n)
    return 0
}

func cmdUpper(args []string) int {
    fs := flag.NewFlagSet("upper", flag.ExitOnError)
    fs.Parse(args)

    sc := bufio.NewScanner(os.Stdin)
    for sc.Scan() {
        fmt.Println(strings.ToUpper(sc.Text()))
    }
    return 0
}

func usage() {
    fmt.Fprintln(os.Stderr, "usage: gotool <command> [flags]")
    fmt.Fprintln(os.Stderr, "commands:")
    fmt.Fprintln(os.Stderr, "  count [-w]  count lines (or words with -w)")
    fmt.Fprintln(os.Stderr, "  upper       convert stdin to uppercase")
    os.Exit(2)
}

func main() {
    if len(os.Args) < 2 {
        usage()
    }
    var code int
    switch os.Args[1] {
    case "count":
        code = cmdCount(os.Args[2:])
    case "upper":
        code = cmdUpper(os.Args[2:])
    case "help", "-h", "--help":
        usage()
    default:
        fmt.Fprintf(os.Stderr, "unknown command: %s\n", os.Args[1])
        usage()
    }
    os.Exit(code)
}
```

Проверь:
```bash
go build -o gotool .
echo -e "hello world\nfoo bar" | ./gotool count
echo -e "hello world\nfoo bar" | ./gotool count -w
echo "hello world" | ./gotool upper
echo $?
```

> 💡 Подсказка: каждая подкоманда имеет свой `flag.NewFlagSet` — это позволяет иметь одинаковые имена флагов в разных командах без конфликтов.

### Задание 2. Версия и Build Info

Встраивай версию и время сборки через `-ldflags`:

```go
package main

import (
    "fmt"
    "os"
    "runtime"
    "runtime/debug"
)

// Заполняются через go build -ldflags
var (
    version   = "dev"
    buildTime = "unknown"
    gitCommit = "none"
)

func printVersion() {
    fmt.Printf("version:   %s\n", version)
    fmt.Printf("commit:    %s\n", gitCommit)
    fmt.Printf("built:     %s\n", buildTime)
    fmt.Printf("go:        %s\n", runtime.Version())
    fmt.Printf("os/arch:   %s/%s\n", runtime.GOOS, runtime.GOARCH)

    // build info из модуля
    if info, ok := debug.ReadBuildInfo(); ok {
        fmt.Printf("module:    %s\n", info.Main.Path)
        for _, s := range info.Settings {
            if s.Key == "vcs.revision" || s.Key == "vcs.time" {
                fmt.Printf("  %s: %s\n", s.Key, s.Value)
            }
        }
    }
}

func main() {
    if len(os.Args) > 1 && (os.Args[1] == "version" || os.Args[1] == "-v") {
        printVersion()
        return
    }
    fmt.Println("gotool v2 — use 'version' subcommand")
}
```

Сборка:
```bash
go build \
  -ldflags="-X main.version=1.2.3 \
             -X main.buildTime=$(date -u +%Y-%m-%dT%H:%M:%SZ) \
             -X main.gitCommit=$(git rev-parse --short HEAD)" \
  -o gotool .
./gotool version
```

> 💡 Подсказка: `debug.ReadBuildInfo()` возвращает информацию из `go.mod` и VCS даже без ldflags — если бинарь собран через `go build` с VCS (не в `/tmp`).

### Задание 3. TTY-detection и цветной вывод

```go
package main

import (
    "fmt"
    "os"

    "golang.org/x/term"
)

const (
    colorReset  = "\033[0m"
    colorRed    = "\033[31m"
    colorGreen  = "\033[32m"
    colorYellow = "\033[33m"
    colorBold   = "\033[1m"
)

type Printer struct {
    color bool
}

func NewPrinter() *Printer {
    return &Printer{
        color: term.IsTerminal(int(os.Stdout.Fd())),
    }
}

func (p *Printer) Success(msg string) {
    if p.color {
        fmt.Printf("%s%s✓%s %s\n", colorBold, colorGreen, colorReset, msg)
    } else {
        fmt.Printf("OK: %s\n", msg)
    }
}

func (p *Printer) Error(msg string) {
    if p.color {
        fmt.Fprintf(os.Stderr, "%s%s✗%s %s\n", colorBold, colorRed, colorReset, msg)
    } else {
        fmt.Fprintf(os.Stderr, "ERROR: %s\n", msg)
    }
}

func (p *Printer) Warn(msg string) {
    if p.color {
        fmt.Printf("%s!%s %s\n", colorYellow, colorReset, msg)
    } else {
        fmt.Printf("WARN: %s\n", msg)
    }
}

func main() {
    p := NewPrinter()
    p.Success("connection established")
    p.Warn("using default configuration")
    p.Error("database not reachable")

    fmt.Println("\npiped output (no color):")
    fmt.Println("./mytool | cat  # попробуй")
}
```

Установи зависимость:
```bash
go get golang.org/x/term
```

Проверь:
```bash
go run .            # с цветом
go run . | cat      # без цвета (не TTY)
```

> 💡 Подсказка: никогда не проверяй цвет через `os.Getenv("TERM")` — используй `term.IsTerminal`. Дополнительно уважай `NO_COLOR` env var (спецификация nocolor.org).

### Задание 4. Прогресс-бар без библиотек

```go
package main

import (
    "fmt"
    "os"
    "strings"
    "time"

    "golang.org/x/term"
)

type Progress struct {
    total   int
    current int
    isTTY   bool
    width   int
}

func NewProgress(total int) *Progress {
    w, _, _ := term.GetSize(int(os.Stderr.Fd()))
    if w <= 0 {
        w = 80
    }
    return &Progress{
        total: total,
        isTTY: term.IsTerminal(int(os.Stderr.Fd())),
        width: w,
    }
}

func (p *Progress) Update(n int) {
    p.current = n
    if !p.isTTY {
        return
    }
    pct := float64(n) / float64(p.total)
    barWidth := p.width - 20
    filled := int(pct * float64(barWidth))
    bar := strings.Repeat("█", filled) + strings.Repeat("░", barWidth-filled)
    fmt.Fprintf(os.Stderr, "\r[%s] %3.0f%% (%d/%d)", bar, pct*100, n, p.total)
}

func (p *Progress) Done() {
    if p.isTTY {
        fmt.Fprintln(os.Stderr)
    }
}

func main() {
    total := 50
    pg := NewProgress(total)

    for i := 0; i <= total; i++ {
        pg.Update(i)
        time.Sleep(50 * time.Millisecond)
    }
    pg.Done()
    fmt.Println("done!")
}
```

> 💡 Подсказка: прогресс-бар пишет в `os.Stderr` — так stdout остаётся чистым для данных. `\r` (carriage return) перемещает курсор в начало строки без новой строки. `term.GetSize` возвращает текущую ширину терминала.

### Задание 5. Кросс-компиляция и размер бинаря

```bash
# Текущая платформа
go build -o mytool .
ls -lh mytool

# Убрать debug info (уменьшить размер)
go build -ldflags="-s -w" -o mytool-stripped .
ls -lh mytool-stripped

# Кросс-компиляция
GOOS=linux  GOARCH=amd64  go build -o mytool-linux-amd64  .
GOOS=linux  GOARCH=arm64  go build -o mytool-linux-arm64  .
GOOS=darwin GOARCH=arm64  go build -o mytool-darwin-arm64 .
GOOS=windows GOARCH=amd64 go build -o mytool-windows-amd64.exe .

ls -lh mytool-*

# Дополнительное сжатие с upx (если установлен)
which upx && upx --best mytool-stripped
```

Задание — добавь Makefile:

```makefile
VERSION   := $(shell git describe --tags --always --dirty 2>/dev/null || echo dev)
BUILD_TIME := $(shell date -u +%Y-%m-%dT%H:%M:%SZ)
COMMIT    := $(shell git rev-parse --short HEAD 2>/dev/null || echo none)
LDFLAGS   := -ldflags "-s -w \
              -X main.version=$(VERSION) \
              -X main.buildTime=$(BUILD_TIME) \
              -X main.gitCommit=$(COMMIT)"

.PHONY: build build-all clean

build:
	go build $(LDFLAGS) -o dist/mytool .

build-all:
	GOOS=linux  GOARCH=amd64  go build $(LDFLAGS) -o dist/mytool-linux-amd64 .
	GOOS=linux  GOARCH=arm64  go build $(LDFLAGS) -o dist/mytool-linux-arm64 .
	GOOS=darwin GOARCH=arm64  go build $(LDFLAGS) -o dist/mytool-darwin-arm64 .

clean:
	rm -rf dist/
```

> 💡 Подсказка: `-s` убирает symbol table, `-w` — DWARF debug info. Итоговый бинарь уменьшается на 25–30%. Флаг `-trimpath` убирает пути к исходникам из бинаря (хорошо для воспроизводимых сборок).

### Задание 6. Читать конфиг из XDG директорий

```go
package main

import (
    "encoding/json"
    "fmt"
    "os"
    "path/filepath"
)

type AppConfig struct {
    APIEndpoint string `json:"api_endpoint"`
    Timeout     int    `json:"timeout_seconds"`
    Debug       bool   `json:"debug"`
}

func configPath(app string) string {
    // XDG Base Directory Specification
    if xdg := os.Getenv("XDG_CONFIG_HOME"); xdg != "" {
        return filepath.Join(xdg, app, "config.json")
    }
    home, _ := os.UserHomeDir()
    return filepath.Join(home, ".config", app, "config.json")
}

func loadConfig(app string) (*AppConfig, error) {
    path := configPath(app)
    data, err := os.ReadFile(path)
    if os.IsNotExist(err) {
        return &AppConfig{
            APIEndpoint: "https://api.example.com",
            Timeout:     30,
        }, nil
    }
    if err != nil {
        return nil, fmt.Errorf("read config %s: %w", path, err)
    }
    var cfg AppConfig
    if err := json.Unmarshal(data, &cfg); err != nil {
        return nil, fmt.Errorf("parse config: %w", err)
    }
    return &cfg, nil
}

func saveConfig(app string, cfg *AppConfig) error {
    path := configPath(app)
    if err := os.MkdirAll(filepath.Dir(path), 0700); err != nil {
        return err
    }
    data, err := json.MarshalIndent(cfg, "", "  ")
    if err != nil {
        return err
    }
    return os.WriteFile(path, data, 0600)
}

func main() {
    cfg, err := loadConfig("mytool")
    if err != nil {
        fmt.Fprintln(os.Stderr, err)
        os.Exit(1)
    }
    fmt.Printf("config path: %s\n", configPath("mytool"))
    fmt.Printf("endpoint:    %s\n", cfg.APIEndpoint)
    fmt.Printf("timeout:     %ds\n", cfg.Timeout)

    // Сохраним с изменением
    cfg.Debug = true
    if err := saveConfig("mytool", cfg); err != nil {
        fmt.Fprintln(os.Stderr, "save:", err)
        os.Exit(1)
    }
    fmt.Println("config saved")
}
```

> 💡 Подсказка: XDG Base Directory Spec — стандарт Linux для конфигов (`~/.config`), данных (`~/.local/share`), кеша (`~/.cache`). Используй `os.UserConfigDir()` (Go 1.13+) вместо ручного вычисления пути.

---

## Чекпоинт

- [ ] Подкоманды реализованы через `flag.NewFlagSet` или cobra
- [ ] Ошибки пишутся в stderr, данные — в stdout
- [ ] Коды выхода: 0 — успех, 1 — ошибка, 2 — неверный вызов
- [ ] `term.IsTerminal` определяет нужен ли цвет / прогресс-бар
- [ ] Версия встраивается через `-ldflags "-X main.version=..."`
- [ ] Кросс-компиляция через `GOOS`/`GOARCH` без CGo
- [ ] Конфиги хранятся в XDG-совместимых директориях
