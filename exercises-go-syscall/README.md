# Упражнения: системное программирование на Go

Практика взаимодействия Go-программы с операционной системой: процессы, файлы, сигналы, сокеты, системные вызовы, память, IPC.

## Требования

- Go 1.21+
- Linux (рекомендуется Ubuntu 22.04 / Debian 12)
- Часть заданий требует `root` или `CAP_SYS_ADMIN`

```bash
go version   # >= 1.21
uname -s     # Linux
```

## Структура

| #  | Тема | Пакеты / API |
|----|------|--------------|
| 01 | Аргументы, окружение, stdio | `os`, `bufio`, `flag` |
| 02 | Файлы и директории | `os`, `io`, `io/fs`, `path/filepath` |
| 03 | Запуск процессов | `os/exec`, `os.Process` |
| 04 | Сигналы | `os/signal`, `syscall` |
| 05 | Сокеты низкого уровня | `net`, `syscall`, Unix-domain sockets |
| 06 | Системные вызовы | `syscall`, `golang.org/x/sys/unix` |
| 07 | Память и mmap | `unsafe`, `syscall.Mmap` |
| 08 | Пайпы и IPC | `os.Pipe`, именованные пайпы, FIFO |
| 09 | Неблокирующий I/O и epoll | `syscall.EpollCreate1`, `poll`-loop |
| 10 | CLI-инструменты | `flag`, `cobra`, exit-коды, stdin/stdout/stderr |

Каждый файл содержит теорию, задания с нарастающей сложностью и чекпоинты.

## Связь с другими модулями

- Горутины и планировщик: `../exercises-go-runtime/`
- Linux: процессы, сигналы, пайпы: `../exercises-linux/`
- Сетевой стек: `../exercises-networking/`
- Тестирование: `../exercises-go-testing/`
