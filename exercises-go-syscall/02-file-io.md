# 02. Файлы и директории

## Цель
Работать с файловой системой на уровне `os`, `io`, `io/fs` и `path/filepath`: открытие, создание, права, обход директорий, атомарная запись.

---

## Теория

### Открытие файлов

```go
// Только чтение
f, err := os.Open(path)

// Чтение + запись с созданием (стандартный способ)
f, err := os.OpenFile(path, os.O_RDWR|os.O_CREATE|os.O_TRUNC, 0644)

// Флаги:
// O_RDONLY  — только чтение
// O_WRONLY  — только запись
// O_RDWR    — чтение и запись
// O_CREATE  — создать, если нет
// O_EXCL    — ошибка, если файл уже есть (атомарно с O_CREATE)
// O_TRUNC   — обрезать до 0 при открытии
// O_APPEND  — писать только в конец
// O_SYNC    — fsync на каждой записи (медленно, но надёжно)
```

### FileInfo и права

```go
info, err := os.Stat(path)       // следует симлинкам
info, err := os.Lstat(path)      // информация о самом симлинке

info.Name()     // имя файла
info.Size()     // размер в байтах
info.Mode()     // os.FileMode (биты прав + тип)
info.ModTime()  // time.Time
info.IsDir()    // bool

// Проверить тип
info.Mode().IsRegular()
info.Mode()&os.ModeSymlink != 0
```

### Атомарная запись

Безопасный способ записи: пишем во временный файл в той же FS, затем `os.Rename`:

```go
func writeAtomic(path string, data []byte) error {
    dir := filepath.Dir(path)
    tmp, err := os.CreateTemp(dir, ".tmp-*")
    if err != nil {
        return err
    }
    tmpName := tmp.Name()
    defer func() {
        tmp.Close()
        os.Remove(tmpName) // удалим если Rename не случился
    }()

    if _, err = tmp.Write(data); err != nil {
        return err
    }
    if err = tmp.Sync(); err != nil { // flush на диск
        return err
    }
    tmp.Close()
    return os.Rename(tmpName, path) // атомарная операция (POSIX)
}
```

---

## Задания

### Задание 1. Чтение и запись файла

Скопируй файл побайтово через буфер 32 КБ без `io.Copy`:

```go
package main

import (
    "fmt"
    "os"
)

func copyFile(src, dst string) error {
    in, err := os.Open(src)
    if err != nil {
        return err
    }
    defer in.Close()

    out, err := os.OpenFile(dst, os.O_WRONLY|os.O_CREATE|os.O_TRUNC, 0644)
    if err != nil {
        return err
    }
    defer out.Close()

    buf := make([]byte, 32*1024)
    for {
        n, err := in.Read(buf)
        if n > 0 {
            if _, werr := out.Write(buf[:n]); werr != nil {
                return werr
            }
        }
        if err != nil {
            if err.Error() == "EOF" {
                break
            }
            return err
        }
    }
    return out.Sync()
}

func main() {
    if err := copyFile("/etc/hostname", "/tmp/hostname.copy"); err != nil {
        fmt.Fprintln(os.Stderr, err)
        os.Exit(1)
    }
    fmt.Println("done")
}
```

Затем замени ручной цикл на `io.Copy` и убедись, что результат идентичен:
```bash
diff /etc/hostname /tmp/hostname.copy
```

> 💡 Подсказка: `io.Copy` использует внутренний буфер 32 КБ. Для копирования файлов на Linux эффективнее `syscall.Sendfile` (нулевое копирование).

### Задание 2. Права доступа и `chmod`

```go
package main

import (
    "fmt"
    "os"
)

func main() {
    path := "/tmp/secret.txt"
    os.WriteFile(path, []byte("top secret\n"), 0644)

    // Сделать файл нечитаемым для group и other
    if err := os.Chmod(path, 0600); err != nil {
        fmt.Fprintln(os.Stderr, err)
        os.Exit(1)
    }

    info, _ := os.Stat(path)
    fmt.Printf("mode: %s\n", info.Mode())  // -rw-------

    // Попробовать открыть от другого пользователя:
    // sudo -u nobody cat /tmp/secret.txt   -> Permission denied
}
```

Задание:
1. Создай файл с правами `0777`.
2. Прочитай его `FileInfo.Mode()` — выведи в восьмеричном виде.
3. Смени права на `0400` (read-only для владельца).
4. Попробуй открыть на запись — поймай ошибку `os.ErrPermission`.

```go
_, err := os.OpenFile(path, os.O_WRONLY, 0)
if os.IsPermission(err) {
    fmt.Println("permission denied, as expected")
}
```

> 💡 Подсказка: `os.IsPermission(err)` проверяет `EACCES`/`EPERM`. Используй `errors.Is(err, fs.ErrPermission)` в новом коде.

### Задание 3. Обход директории с `filepath.WalkDir`

Напиши утилиту, выводящую все `.go` файлы в дереве каталогов с их размером:

```go
package main

import (
    "fmt"
    "io/fs"
    "os"
    "path/filepath"
)

func main() {
    root := "."
    if len(os.Args) > 1 {
        root = os.Args[1]
    }

    err := filepath.WalkDir(root, func(path string, d fs.DirEntry, err error) error {
        if err != nil {
            fmt.Fprintf(os.Stderr, "skip %s: %v\n", path, err)
            return nil // продолжаем обход
        }
        if d.IsDir() {
            if d.Name() == ".git" || d.Name() == "vendor" {
                return filepath.SkipDir // не заходим в .git и vendor
            }
            return nil
        }
        if filepath.Ext(path) != ".go" {
            return nil
        }
        info, _ := d.Info()
        fmt.Printf("%8d  %s\n", info.Size(), path)
        return nil
    })
    if err != nil {
        fmt.Fprintln(os.Stderr, err)
        os.Exit(1)
    }
}
```

> 💡 Подсказка: `WalkDir` эффективнее `Walk` — использует `fs.DirEntry` без лишних `Stat` вызовов. Для параллельного обхода смотри `golang.org/x/tools/godoc/util` или напиши воркер-пул самостоятельно.

### Задание 4. Атомарная запись конфигурации

Реализуй сохранение JSON-конфига так, чтобы при сбое питания старый файл не был повреждён:

```go
package main

import (
    "encoding/json"
    "fmt"
    "os"
    "path/filepath"
)

type Config struct {
    Host string `json:"host"`
    Port int    `json:"port"`
}

func saveConfig(path string, cfg Config) error {
    data, err := json.MarshalIndent(cfg, "", "  ")
    if err != nil {
        return err
    }

    dir := filepath.Dir(path)
    tmp, err := os.CreateTemp(dir, ".cfg-*.tmp")
    if err != nil {
        return err
    }
    tmpName := tmp.Name()
    defer os.Remove(tmpName)

    if _, err = tmp.Write(data); err != nil {
        tmp.Close()
        return err
    }
    if err = tmp.Sync(); err != nil {
        tmp.Close()
        return err
    }
    tmp.Close()

    return os.Rename(tmpName, path)
}

func main() {
    cfg := Config{Host: "localhost", Port: 8080}
    if err := saveConfig("/tmp/app.json", cfg); err != nil {
        fmt.Fprintln(os.Stderr, err)
        os.Exit(1)
    }
    fmt.Println("config saved")
}
```

> 💡 Подсказка: `os.Rename` атомарна только если `src` и `dst` находятся на одном разделе. Поэтому временный файл создаётся в той же директории, что и целевой.

### Задание 5. Слежение за изменениями (polling)

Напиши простой «watcher», который раз в секунду проверяет `ModTime` файла и сообщает об изменениях (без сторонних библиотек):

```go
package main

import (
    "fmt"
    "os"
    "time"
)

func watchFile(path string, interval time.Duration) {
    var lastMod time.Time

    info, err := os.Stat(path)
    if err == nil {
        lastMod = info.ModTime()
    }

    for {
        time.Sleep(interval)
        info, err := os.Stat(path)
        if err != nil {
            fmt.Fprintf(os.Stderr, "stat error: %v\n", err)
            continue
        }
        if t := info.ModTime(); t != lastMod {
            fmt.Printf("[%s] file changed (mtime: %s)\n", time.Now().Format(time.TimeOnly), t.Format(time.RFC3339))
            lastMod = t
        }
    }
}

func main() {
    if len(os.Args) < 2 {
        fmt.Fprintln(os.Stderr, "usage: watch <file>")
        os.Exit(2)
    }
    watchFile(os.Args[1], time.Second)
}
```

Проверь в отдельном терминале:
```bash
go run . /tmp/watched.txt &
echo "change 1" >> /tmp/watched.txt
echo "change 2" >> /tmp/watched.txt
```

> 💡 Подсказка: polling — простое решение, но неэффективное при большом числе файлов. В продакшне используй `inotify` через `golang.org/x/sys/unix` или библиотеку `fsnotify`.

---

## Чекпоинт

- [ ] Знаешь разницу между `os.Open` и `os.OpenFile` с флагами
- [ ] `defer f.Close()` всегда вызывается после успешного открытия
- [ ] Атомарная запись через `CreateTemp` + `Rename`
- [ ] `WalkDir` умеет пропускать директории через `filepath.SkipDir`
- [ ] Ошибки различаются через `os.IsPermission`, `os.IsNotExist`
