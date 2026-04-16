# 05. Code Review Language

## Цель
Давать конструктивные review-комментарии на английском; понимать чужие комментарии; отвечать на них правильно — без defensive tone, но и не соглашаясь со всем подряд.

---

## Принципы хорошего review-комментария

1. **Конкретный** — указывает на строку, переменную, паттерн.
2. **Объяснённый** — говорит *почему*, а не просто «плохо».
3. **Тонально нейтральный** — критика кода, не человека.
4. **Маркированный** — указывает уровень: блокирующий / нит / вопрос.

### Префиксы (Conventional Comments)
```
blocking:   обязательно исправить перед merge
suggestion: было бы лучше, но не блокирует
nit:        мелочь по стилю, можно проигнорировать
question:   не уверен — спрашиваю, не требую
praise:     хвалю явно хороший код
thought:    мысль вслух, не требует действий
```

---

## Задания

### Задание 1. Смягчи директивный тон

Переформулируй комментарии так, чтобы они звучали как предложение, а не приказ:

| Директивно | Твой вариант |
|-----------|-------------|
| `Don't use global variables.` | |
| `This is wrong. Fix it.` | |
| `You should use a context here.` | |
| `Bad variable name.` | |
| `This will break in production.` | |

**Эталон:**
- «Global variables make testing harder — consider passing this as a dependency instead.»
- «I think there's a bug here: when X is nil, this will panic. Could you add a nil check?»
- «suggestion: passing a `context.Context` here would let callers cancel long-running operations.»
- «nit: `x` is a bit cryptic — something like `retryCount` would make this easier to read at a glance.»
- «blocking: this will panic in production when `cfg` is nil. We had this exact issue before in #123.»

---

### Задание 2. Напиши review-комментарии

Для каждого фрагмента кода напиши review-комментарий как будто ты reviewer:

**Фрагмент A:**
```go
func GetUser(id string) *User {
    resp, _ := http.Get("https://api.example.com/users/" + id)
    var u User
    json.NewDecoder(resp.Body).Decode(&u)
    return &u
}
```
Напиши 2–3 комментария.

**Эталон A:**
```
blocking: errors from http.Get are silently discarded. If the request fails,
resp will be nil and resp.Body.Decode will panic. Please handle the error.

blocking: resp.Body must be closed after reading to avoid a goroutine/connection
leak. Add `defer resp.Body.Close()` after checking the error.

suggestion: consider passing context.Context as the first argument so callers
can set deadlines or cancel in-flight requests.
```

---

**Фрагмент B:**
```go
time.Sleep(2 * time.Second) // wait for DB to be ready
db.Query("SELECT 1")
```
Напиши комментарий.

**Эталон B:**
```
blocking: sleeping a fixed duration to wait for the database is fragile —
it may be too short on a slow CI runner and too long locally. Consider
a retry loop with exponential backoff until the ping succeeds:

    for i := 0; i < 10; i++ {
        if err := db.PingContext(ctx); err == nil {
            break
        }
        time.Sleep(time.Duration(i+1) * 200 * time.Millisecond)
    }
```

---

**Фрагмент C:**
```go
func ProcessItems(items []Item) {
    for i := 0; i < len(items); i++ {
        go func() {
            process(items[i])
        }()
    }
}
```
Напиши комментарий о классической ошибке.

**Эталон C:**
```
blocking: classic loop variable capture bug. All goroutines share the same `i`,
so by the time they run, `i` will likely be `len(items)` and you'll get an
index out of range panic (or all goroutines will process the last element).

Fix: pass `i` as an argument to the closure, or use Go 1.22+ semantics
where loop variables are scoped per iteration.

    go func(i int) {
        process(items[i])
    }(i)
```

---

**Фрагмент D:**
```go
// very good function that does the thing
func doStuff(a interface{}) interface{} {
    // handle the data
    return a
}
```
Напиши комментарий про документацию и типы.

**Эталон D:**
```
nit: the comment doesn't tell us what the function actually does.
A godoc comment should describe the behavior, parameters, and
return value concisely. Something like:
    // ProcessPayload validates and normalizes the incoming event payload.
    // Returns the processed payload or an error if validation fails.

suggestion: using `interface{}` (or `any`) as both parameter and return types
loses type safety. If you know the shape of the data, consider using a concrete
type or a generic: `func Process[T any](a T) T`.
```

---

### Задание 3. Принятие и отклонение комментариев

Reviewer написал комментарий. Напиши ответ для каждой ситуации:

**Комментарий:** *"suggestion: I'd use a buffered channel here to avoid blocking the sender."*

1. Ты согласен и уже исправил:
2. Ты согласен, но не успеешь в этом PR — предлагаешь отдельный ticket:
3. Ты вежливо не согласен, потому что блокировка здесь намеренная:

**Эталон:**
1. «Good call — updated in abc1234. Used a buffer of 100 which matches our expected max batch size.»
2. «Agreed, this would be an improvement. I'd prefer to track it separately to keep this PR focused — opened #456 for the buffered channel refactor.»
3. «The blocking here is intentional — we want the caller to wait until the worker picks up the task, so we can be sure it's been accepted before returning. Happy to add a comment explaining this if it's not obvious.»

---

### Задание 4. Хвалить явно

Хороший reviewer хвалит хороший код. Напиши комментарии для следующих ситуаций:

1. Автор написал хорошо структурированный тест с table-driven подходом.
2. Автор добавил benchmark, которого раньше не было.
3. Автор написал понятный godoc для сложной функции.
4. Автор правильно обработал все edge cases, о которых ты и не подумал.

**Эталон:**
1. «praise: clean table-driven test — easy to add new cases and the test names are descriptive. Nice work.»
2. «praise: glad you added the benchmark! Now we have a baseline to track regressions. The numbers look healthy.»
3. «praise: this godoc is excellent — the example clarifies exactly how the edge cases behave. This will save future readers a lot of time.»
4. «praise: I didn't even think about the nil slice and empty string cases — good defensive coding.»

---

### Задание 5. Вопросы vs Требования

Иногда reviewer не знает лучшего решения — просто видит риск. Переформулируй утверждения в вопросы:

| Утверждение | Вопрос |
|-------------|--------|
| «This doesn't handle the case when the list is empty.» | |
| «This approach doesn't scale.» | |
| «This should be in a separate package.» | |
| «The test coverage here is not enough.» | |

**Эталон:**
- «What happens when the list is empty? Will this return a sensible zero value or panic?»
- «How does this behave under high load? I'm wondering if the single mutex becomes a bottleneck at > 1000 RPS.»
- «question: would it make sense to move this to its own package? I'm thinking it might be reusable elsewhere, but I could be wrong.»
- «Are there tests for the case when the token is expired or malformed? These seem like important edge cases.»

---

### Задание 6. Понимай чужие комментарии

Переведи reviewer-сленг на нормальный русский:

| Комментарий | Что это значит |
|-------------|---------------|
| `LGTM` | |
| `nit: s/foo/bar/` | |
| `Can you squash these commits?` | |
| `This looks like it could be extracted.` | |
| `Let's not go down this rabbit hole in this PR.` | |
| `Could you add a test for the happy path?` | |
| `This is a drive-by comment, feel free to ignore.` | |
| `Marking as blocking — this needs to be addressed before merge.` | |
| `Optional: you might want to look into X.` | |
| `Out of curiosity, why did you choose X over Y?` | |

**Эталон:**
- `LGTM` — «Looks Good To Me» — одобрение без замечаний.
- `nit: s/foo/bar/` — мелкое замечание: замени `foo` на `bar` (sed-нотация).
- `Can you squash these commits?` — объедини коммиты в один перед merge.
- `This looks like it could be extracted.` — вынеси это в отдельную функцию/метод.
- `Let's not go down this rabbit hole in this PR.` — это тема для отдельного PR/задачи, сейчас не трогаем.
- `Could you add a test for the happy path?` — добавь тест для нормального сценария (не только edge cases).
- `This is a drive-by comment, feel free to ignore.` — заметил мимоходом, необязательно исправлять сейчас.
- `Marking as blocking` — без исправления этого не merge-ну.
- `Optional: you might want to look into X.` — необязательно, просто FYI.
- `Out of curiosity, why did you choose X over Y?` — объясни архитектурное решение; это вопрос, не требование.

---

### Задание 7. Напиши review целиком

Представь, что ты делаешь review этого PR (вымышленный Go-код). Напиши 4–6 комментариев разного уровня:

```go
// UserService handles user operations.
type UserService struct {
    db *sql.DB
}

func (s *UserService) GetUserByEmail(email string) (*User, error) {
    rows, err := s.db.Query("SELECT * FROM users WHERE email = '" + email + "'")
    if err != nil {
        return nil, err
    }
    var u User
    for rows.Next() {
        rows.Scan(&u.ID, &u.Email, &u.Name)
    }
    return &u, nil
}

func (s *UserService) DeleteUser(id int) {
    s.db.Exec("DELETE FROM users WHERE id = ?", id)
}
```

**Напиши review:**

**Эталон:**
```
blocking (line 8): SQL injection vulnerability. Building a query by
concatenating user input directly allows an attacker to execute arbitrary SQL.
Use a parameterized query:
    rows, err := s.db.QueryContext(ctx, "SELECT * FROM users WHERE email = ?", email)

blocking (line 11): rows must be closed after use to release the DB connection.
Add `defer rows.Close()` right after the error check.

blocking (line 12): Scan errors are silently ignored. If the column count doesn't
match, you'll get a zero-value User with no indication something went wrong.
Please check and return the error from rows.Scan.

suggestion: consider passing `context.Context` as the first argument to both
methods so callers can set query deadlines.

blocking (line 17): errors from DeleteUser are silently discarded. If the DELETE
fails (e.g., DB is down), the caller has no way to know. Please return an error.

nit (line 17): the method name DeleteUser doesn't follow the convention for
methods that can fail — it would be more idiomatic to return `error`.
```

---

### Задание 8. Тренировка скорости

Поставь таймер на 10 минут. Напиши review для следующего кода — минимум 5 комментариев с правильными префиксами:

```go
package main

import (
    "fmt"
    "io/ioutil"
    "log"
    "net/http"
    "os"
)

var apiKey = "sk-12345-secret-key"

func fetchData(url string) string {
    resp, _ := http.Get(url)
    body, _ := ioutil.ReadAll(resp.Body)
    return string(body)
}

func main() {
    data := fetchData(os.Args[1])
    fmt.Println(data)
    log.Println("done")
}
```

---

## Полезные фразы

| Ситуация | Фраза |
|----------|-------|
| Согласен с комментарием | «Good point — fixed in latest commit.» |
| Исправил и объяснил | «Updated — I went with X because Y.» |
| Вежливое несогласие | «I see where you're coming from, but here I intentionally...» |
| Просишь уточнить | «Could you clarify what you mean by X? I want to make sure I address the right thing.» |
| Предлагаешь отдельный ticket | «Agreed — I'll track this in a separate issue to keep this PR focused.» |
| Критикуешь сложный код | «This is hard for me to follow — could we add a comment explaining the invariant?» |
| Замечаешь дубликат | «This looks similar to what we have in `util/x.go` — can we reuse that?» |

---

## Полезные ссылки

- [Conventional Comments](https://conventionalcomments.org/)
- [Google Engineering Practices: How to do a code review](https://google.github.io/eng-practices/review/reviewer/)
- [Google Engineering Practices: The CL author's guide to getting through code review](https://google.github.io/eng-practices/review/developer/)

---

## Чекпоинты готовности

- [ ] Знаю префиксы: blocking / suggestion / nit / question / praise
- [ ] Пишу комментарий с объяснением «почему», а не только «что»
- [ ] Отвечаю на чужой review без defensive tone
- [ ] Умею вежливо не соглашаться с reviewer
- [ ] Понимаю reviewer-сленг (LGTM, nit, squash, drive-by, etc.)
