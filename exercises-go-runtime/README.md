# Упражнения: планировщик Go, горутины, память выполнения

Глубокое понимание модели concurrency в Go: G/P/M, work stealing, блокировки, preemption, `GOMAXPROCS`, каналы, примитивы синхронизации, инструменты `pprof` и `trace`.

## Требования

- Go 1.21+.
- Установленный `graphviz` опционально (для визуализации `pprof`).

```bash
go version
go env GOMAXPROCS
```

## Структура

| #  | Тема | Фокус |
|----|------|-------|
| 01 | Горутины и стоимость | стек, переключение vs поток ОС |
| 02 | Планировщик G/P/M | очереди, глобальная и локальная run queue |
| 03 | Work stealing и блокировки | syscall, network poller |
| 04 | Каналы | семантика, закрытие, паттерны |
| 05 | sync: Mutex, RWMutex, WaitGroup, Pool | когда что применять |
| 06 | Атомики и once | lock-free основы в Go |
| 07 | Preemption, STW, GC (обзор) | влияние на латентность |
| 08 | pprof, trace, race | доказательная отладка поведения |

## Связь с модулями

- Тестирование и `-race`: `../exercises-go-testing/`
- Паттерны конкурентности: `../exercises-go-patterns/`
