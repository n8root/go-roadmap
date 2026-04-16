# 07. Память и mmap

## Цель
Отображать файлы в память через `syscall.Mmap`, работать с `unsafe.Pointer` осознанно, понимать escape analysis и взаимодействие с GC.

---

## Теория

### mmap

`mmap` — системный вызов, отображающий файл (или анонимную память) в адресное пространство процесса:

```
[файл на диске]  ←→  [виртуальная страница памяти]
                     ↑
              доступ через обычные указатели
              страница загружается по требованию (page fault)
```

Преимущества перед `read`:
- Нулевое копирование для чтения — страница отображается напрямую из page cache
- Удобно для случайного доступа по большому файлу
- Несколько процессов могут видеть одну область (shared memory)

### unsafe.Pointer

```go
// Правила использования unsafe.Pointer (go vet это проверяет)

// Допустимо: *T → unsafe.Pointer → *U (reinterpret cast)
var x uint32 = 0x01020304
b := (*[4]byte)(unsafe.Pointer(&x))

// Допустимо: uintptr только для арифметики внутри одного выражения
p := unsafe.Pointer(&x)
next := unsafe.Pointer(uintptr(p) + 4) // ОПАСНО! GC может переместить x

// Правильно: используй unsafe.Add (Go 1.17+)
next = unsafe.Add(p, 4)
```

### Escape analysis

```bash
go build -gcflags='-m' ./...
# переменная "escapes to heap" — она будет управляться GC
# "does not escape" — на стеке, без GC overhead
```

---

## Задания

### Задание 1. mmap для чтения файла

Прочитай файл через mmap и сравни скорость с `os.ReadFile` на 100 МБ файле:

```go
package main

import (
    "fmt"
    "os"
    "syscall"
    "time"
)

func mmapRead(path string) ([]byte, func(), error) {
    f, err := os.Open(path)
    if err != nil {
        return nil, nil, err
    }

    info, err := f.Stat()
    if err != nil {
        f.Close()
        return nil, nil, err
    }

    size := int(info.Size())
    if size == 0 {
        f.Close()
        return nil, func() { f.Close() }, nil
    }

    data, err := syscall.Mmap(int(f.Fd()), 0, size,
        syscall.PROT_READ, syscall.MAP_SHARED)
    if err != nil {
        f.Close()
        return nil, nil, err
    }

    cleanup := func() {
        syscall.Munmap(data)
        f.Close()
    }
    return data, cleanup, nil
}

func countNewlines(data []byte) int {
    n := 0
    for _, b := range data {
        if b == '\n' {
            n++
        }
    }
    return n
}

func main() {
    path := "/tmp/big.txt"
    if len(os.Args) > 1 {
        path = os.Args[1]
    }

    // mmap
    start := time.Now()
    data, cleanup, err := mmapRead(path)
    if err != nil {
        fmt.Fprintln(os.Stderr, err)
        os.Exit(1)
    }
    defer cleanup()
    n1 := countNewlines(data)
    fmt.Printf("mmap:    %d lines in %s\n", n1, time.Since(start))

    // ReadFile
    start = time.Now()
    data2, _ := os.ReadFile(path)
    n2 := countNewlines(data2)
    fmt.Printf("ReadFile: %d lines in %s\n", n2, time.Since(start))
}
```

Создай тестовый файл:
```bash
seq 1 5000000 > /tmp/big.txt
go run . /tmp/big.txt
```

> 💡 Подсказка: `mmap` быстрее при повторных чтениях (данные уже в page cache). При первом чтении оба метода делают одинаковое число page fault'ов. Главное преимущество mmap — нулевое копирование из kernel space.

### Задание 2. mmap для записи (shared memory между процессами)

```go
package main

import (
    "fmt"
    "os"
    "syscall"
    "time"
)

func main() {
    path := "/tmp/shared-mmap.bin"

    // Создаём файл нужного размера
    f, err := os.OpenFile(path, os.O_RDWR|os.O_CREATE|os.O_TRUNC, 0600)
    if err != nil {
        fmt.Fprintln(os.Stderr, err)
        os.Exit(1)
    }
    size := 4096
    f.Truncate(int64(size)) // зарезервировать место на диске
    defer f.Close()

    data, err := syscall.Mmap(int(f.Fd()), 0, size,
        syscall.PROT_READ|syscall.PROT_WRITE, syscall.MAP_SHARED)
    if err != nil {
        fmt.Fprintln(os.Stderr, "mmap:", err)
        os.Exit(1)
    }
    defer syscall.Munmap(data)

    // Пишем timestamp
    ts := fmt.Sprintf("written at %s\n", time.Now().Format(time.RFC3339))
    copy(data, ts)

    // Синхронизируем в файл
    _, _, errno := syscall.Syscall(syscall.SYS_MSYNC,
        uintptr(syscall.Pointer(&data[0])), uintptr(size), syscall.MS_SYNC)
    if errno != 0 {
        fmt.Fprintln(os.Stderr, "msync:", errno)
    }

    fmt.Printf("wrote %d bytes to %s\n", len(ts), path)
    fmt.Printf("verify: cat %s\n", path)
}
```

> 💡 Подсказка: `MAP_SHARED` — изменения видны другим процессам и сохраняются в файл. `MAP_PRIVATE` — copy-on-write: изменения видны только текущему процессу.

### Задание 3. unsafe.Pointer — reinterpret cast

Прочитай структуру из бинарного буфера без `encoding/binary`:

```go
package main

import (
    "fmt"
    "unsafe"
)

// FileHeader — заголовок бинарного формата (little-endian)
type FileHeader struct {
    Magic   [4]byte
    Version uint16
    Flags   uint16
    Size    uint32
}

func main() {
    // Симулируем бинарный буфер
    raw := []byte{
        0x47, 0x4F, 0x42, 0x00, // "GOB\0"
        0x02, 0x00,             // version = 2
        0x01, 0x00,             // flags = 1
        0x00, 0x10, 0x00, 0x00, // size = 4096
    }

    if len(raw) < int(unsafe.Sizeof(FileHeader{})) {
        fmt.Println("buffer too small")
        return
    }

    // Reinterpret: []byte → *FileHeader
    hdr := (*FileHeader)(unsafe.Pointer(&raw[0]))

    fmt.Printf("Magic:   %q\n", hdr.Magic[:3])
    fmt.Printf("Version: %d\n", hdr.Version)
    fmt.Printf("Flags:   0x%04x\n", hdr.Flags)
    fmt.Printf("Size:    %d bytes\n", hdr.Size)
}
```

> 💡 Подсказка: этот приём работает только если выравнивание структуры совпадает с буфером. На архитектурах с требованиями к выравниванию (ARM) или при Big-endian данных используй `encoding/binary.Read` — это безопаснее.

### Задание 4. Escape analysis

```go
package main

import "fmt"

type Point struct{ X, Y int }

func onStack() *Point {
    p := Point{1, 2}
    return &p // компилятор решает: escape to heap!
}

func noEscape() Point {
    p := Point{3, 4}
    return p // копия на стек — нет heap allocation
}

func withSlice(n int) []int {
    s := make([]int, n) // heap если n не константа, или n > 64KB
    for i := range s {
        s[i] = i
    }
    return s
}

func main() {
    p1 := onStack()
    p2 := noEscape()
    s  := withSlice(10)
    fmt.Println(p1, p2, s)
}
```

Запусти анализ:
```bash
go build -gcflags='-m=2' . 2>&1 | grep -E "(escapes|does not escape|moved to heap)"
```

Задание:
1. Найди все переменные, уходящие в heap.
2. Перепиши `withSlice` используя массив `[10]int` — проверь, что теперь нет heap allocation.
3. Добавь `//go:noescape` директиву и убедись, что это ошибка компилятора без asm-реализации.

> 💡 Подсказка: передача `interface{}` почти всегда вызывает escape. `fmt.Println(p)` — типичный источник heap allocations в hot path. Используй `fmt.Fprintf(io.Discard, ...)` в бенчмарках или конкретные форматтеры.

### Задание 5. Пул буферов с sync.Pool

Демонстрация разницы GC pressure с пулом и без:

```go
package main

import (
    "fmt"
    "runtime"
    "sync"
    "time"
)

var bufPool = sync.Pool{
    New: func() any {
        b := make([]byte, 64*1024)
        return &b
    },
}

func withPool(n int) {
    for i := 0; i < n; i++ {
        buf := bufPool.Get().(*[]byte)
        (*buf)[0] = byte(i)
        bufPool.Put(buf)
    }
}

func withoutPool(n int) {
    for i := 0; i < n; i++ {
        buf := make([]byte, 64*1024)
        buf[0] = byte(i)
        _ = buf
    }
}

func gcStats() (uint32, uint64) {
    var m runtime.MemStats
    runtime.ReadMemStats(&m)
    return m.NumGC, m.TotalAlloc
}

func main() {
    const N = 10_000

    runtime.GC()
    gc1, alloc1 := gcStats()
    start := time.Now()
    withPool(N)
    dur1 := time.Since(start)
    gc2, alloc2 := gcStats()
    fmt.Printf("with pool:    %s, GC runs: %d, alloc: %d KB\n",
        dur1, gc2-gc1, (alloc2-alloc1)/1024)

    runtime.GC()
    gc1, alloc1 = gcStats()
    start = time.Now()
    withoutPool(N)
    dur2 := time.Since(start)
    gc2, alloc2 = gcStats()
    fmt.Printf("without pool: %s, GC runs: %d, alloc: %d KB\n",
        dur2, gc2-gc1, (alloc2-alloc1)/1024)
}
```

> 💡 Подсказка: `sync.Pool` сбрасывается при каждом GC. Объекты в пуле должны быть сбрасываемыми (clear before use). Не храни в пуле объекты с ссылками на другие объекты.

---

## Чекпоинт

- [ ] `syscall.Mmap` / `syscall.Munmap` вызываются парно
- [ ] `MAP_SHARED` vs `MAP_PRIVATE` — разница в видимости изменений
- [ ] `unsafe.Pointer` используется только по правилам Go spec
- [ ] `unsafe.Add` вместо `uintptr` арифметики для передвижения по памяти
- [ ] Escape analysis помогает найти нежелательные heap allocations
- [ ] `sync.Pool` снижает GC pressure в hot path
