# 07. Покрытие кода и CI

## Цель
Снимать покрытие `-cover`, агрегировать по пакетам, встраивать в GitHub Actions/GitLab CI, задавать разумные пороги.

---

## Задания

### Задание 1. Локальное покрытие

```bash
go test -cover ./...
```

Пример вывода:
```
ok      mymodule/calc     coverage: 87.5% of statements
ok      mymodule/repo     coverage: 62.3% of statements
ok      mymodule/service  coverage: 91.0% of statements
FAIL    mymodule/handler  [no test files]
```

> 💡 Подсказка: пакеты без тест-файлов показывают `[no test files]`. Это не означает 0% покрытия — они просто не участвуют в подсчёте.

### Задание 2. HTML профиль покрытия

Профиль покрытия — файл с детальной информацией по каждой строке.

```bash
# Генерируем профиль
go test -coverprofile=cover.out ./...

# Открываем HTML отчёт в браузере
go tool cover -html=cover.out

# Или сохраняем в файл
go tool cover -html=cover.out -o coverage.html
```

В HTML-отчёте:
- **Зелёный** — строка покрыта тестами
- **Красный** — строка не покрыта
- **Серый** — не исполняемый код (например, комментарии)

```bash
# Вывод в текстовом формате (по функциям)
go tool cover -func=cover.out
```

Пример вывода:
```
mymodule/calc/add.go:5:    Add         100.0%
mymodule/calc/div.go:8:    Div         75.0%
mymodule/calc/div.go:15:   divSafe     0.0%
total:                     (statements) 83.3%
```

### Задание 3. Межпакетное покрытие с -coverpkg

Без `-coverpkg` каждый пакет считает покрытие только своего кода. При вызове `service` → `repo` покрытие `repo` из тестов `service` не учитывается.

```bash
# Единый профиль для всего модуля
go test -coverprofile=cover.out -coverpkg=./... ./...

# Только для выбранных пакетов
go test -coverprofile=cover.out \
  -coverpkg=mymodule/repo,mymodule/service \
  ./mymodule/service/...
```

> 💡 Подсказка: `-coverpkg=./...` полезен для интеграционных тестов — они вызывают код через несколько пакетов, и их покрытие должно учитываться во всех задействованных пакетах.

### Задание 4. Исключение сгенерированного кода

Сгенерированный код (protobuf, mockgen) искажает метрику покрытия:

```bash
# Исключить из профиля файлы с паттерном
grep -v "mock_\|\.pb\.go" cover.out > cover_filtered.out
go tool cover -html=cover_filtered.out

# Или через generate tag
//go:build !coverage_exclude
```

Альтернатива — использовать `//go:build ignore` или исключать директории при запуске тестов:

```bash
go test -coverprofile=cover.out \
  $(go list ./... | grep -v /generated/ | grep -v /mocks/)
```

### Задание 5. Порог покрытия в CI

```bash
#!/bin/bash
# scripts/check_coverage.sh

set -e

THRESHOLD=${1:-80}  # порог по умолчанию 80%

go test -coverprofile=cover.out ./... 2>/dev/null

# Извлекаем итоговый процент покрытия
COVERAGE=$(go tool cover -func=cover.out | grep "^total:" | awk '{print $3}' | tr -d '%')

echo "Coverage: ${COVERAGE}%"
echo "Threshold: ${THRESHOLD}%"

# Сравниваем с порогом (используем awk для float сравнения)
PASS=$(awk "BEGIN { print (${COVERAGE} >= ${THRESHOLD}) ? \"yes\" : \"no\" }")

if [ "$PASS" = "no" ]; then
    echo "❌ Coverage ${COVERAGE}% is below threshold ${THRESHOLD}%"
    exit 1
fi

echo "✅ Coverage check passed"
```

Использование:
```bash
chmod +x scripts/check_coverage.sh
./scripts/check_coverage.sh 80   # минимум 80%
./scripts/check_coverage.sh 90   # минимум 90%
```

> 💡 Подсказка: высокий процент покрытия не гарантирует качество тестов. Можно достичь 100% покрытия тестами, которые ничего не проверяют (вызывают функции без `assert`). Следи за **качеством** ассертов, а не только за цифрой.

### Задание 6. GitHub Actions с покрытием

```yaml
# .github/workflows/test.yml
name: Tests

on:
  push:
    branches: [main, develop]
  pull_request:
    branches: [main]

jobs:
  test:
    runs-on: ubuntu-latest

    steps:
      - uses: actions/checkout@v4

      - name: Set up Go
        uses: actions/setup-go@v5
        with:
          go-version: '1.22'
          cache: true

      - name: Run tests with coverage and race detector
        run: |
          go test -race -coverprofile=cover.out -covermode=atomic ./...

      - name: Check coverage threshold
        run: |
          COVERAGE=$(go tool cover -func=cover.out | grep "^total:" | awk '{print $3}' | tr -d '%')
          echo "Total coverage: ${COVERAGE}%"
          awk "BEGIN { if (${COVERAGE} < 80) { print \"Coverage below 80%\"; exit 1 } }"

      - name: Upload coverage to Codecov
        uses: codecov/codecov-action@v4
        with:
          file: ./cover.out
          fail_ci_if_error: false
          token: ${{ secrets.CODECOV_TOKEN }}

      - name: Upload coverage HTML report
        uses: actions/upload-artifact@v4
        if: always()
        with:
          name: coverage-report
          path: cover.out
```

> 💡 Подсказка: используй `-covermode=atomic` вместо `-covermode=count` при запуске с `-race`. Режим `count` не является thread-safe, `atomic` — корректен при параллельных тестах.

### Задание 7. Качество vs процент

Метрика покрытия — необходимое, но недостаточное условие качества тестов.

Что важнее высокого покрытия:

| Вместо... | Лучше... |
|---|---|
| Тест просто вызывает функцию | Тест проверяет возвращаемое значение |
| Тест только позитивный путь | Тест проверяет ошибочные пути |
| Тест с магическими числами | Тест с говорящими именами случаев |
| 100% покрытия без ассертов | 70% покрытия с полными ассертами |

```go
// ❌ 100% покрытие, но ничего не проверяет
func TestAdd_NoCoverage(t *testing.T) {
    Add(1, 2) // вызвали — покрытие есть, смысла нет
}

// ✅ Реальная проверка инварианта
func TestAdd_CorrectResult(t *testing.T) {
    if got := Add(1, 2); got != 3 {
        t.Errorf("Add(1, 2) = %d, want 3", got)
    }
}

// ✅ Граничные значения
func TestAdd_Overflow(t *testing.T) {
    got := Add(math.MaxInt64, 1)
    // Проверяем что переполнение обработано корректно
    if got >= 0 {
        t.Errorf("Add(MaxInt64, 1) = %d, expected negative (overflow)", got)
    }
}
```

### Задание 8. Объединение покрытия unit + integration

```bash
# Запускаем unit тесты
go test -coverprofile=unit.out -covermode=atomic ./...

# Запускаем integration тесты с тем же -coverpkg
DATABASE_URL="..." go test -tags=integration \
  -coverprofile=integration.out \
  -covermode=atomic \
  -coverpkg=./... \
  ./...

# Объединяем профили (gocovmerge)
go install github.com/wadey/gocovmerge@latest
gocovmerge unit.out integration.out > combined.out

# Отчёт по объединённому профилю
go tool cover -func=combined.out | tail -1
```

### Задание 9. Лучшие практики ревью тестов

Чеклист при ревью тестов:
- [ ] Есть тест для каждого ошибочного пути (`if err != nil`)
- [ ] Есть тест для граничных значений (0, nil, пустая строка, max)
- [ ] Ошибки проверяются через `errors.Is` / `errors.As`
- [ ] Нет тестов, которые проверяют только что код «не паникует»
- [ ] Имена тестов объясняют что именно проверяется

### Задание 10. Политика команды

Пример политики покрытия:

```
## Testing Policy

### Coverage Thresholds
- Critical packages (auth, payments): minimum 90%
- Business logic packages: minimum 80%  
- Infrastructure packages (adapters, handlers): minimum 70%
- Generated code: excluded from coverage

### Required for all PRs
- go test -race must pass
- Coverage must not decrease by more than 2%
- New code must have coverage > 80%

### CI Enforcement
- coverage check runs on every PR
- Coverage report uploaded as artifact
- Codecov comment on PR showing delta
```

---

## Полезные ссылки

- [go tool cover — официальная документация](https://pkg.go.dev/cmd/cover)
- [Codecov — сервис для отслеживания покрытия](https://codecov.io/)
- [gocovmerge — объединение профилей покрытия](https://github.com/wadey/gocovmerge)
- [Go Blog: The cover story](https://go.dev/blog/cover)
- [GitHub Actions: codecov-action](https://github.com/codecov/codecov-action)

---

## Чекпоинты готовности

- [ ] Снимаю и читаю HTML coverage
- [ ] Настраиваю CI с покрытием и race
- [ ] Понимаю ловушки метрики покрытия
- [ ] Умею `-coverpkg` для межпакетных вызовов
- [ ] Связываю coverage с качеством assert
