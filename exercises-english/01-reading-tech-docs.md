# 01. Reading Technical Documentation

## Цель
Читать godoc, RFC, release notes, man-страницы и спецификации без словаря; выделять главное за минуту скимминга; понимать структуру технического текста.

---

## Задания

### Задание 1. Анатомия технического параграфа

Прочитай отрывок из официальной документации Go и ответь на вопросы ниже.

> *"A goroutine is a lightweight thread managed by the Go runtime. If you start goroutine with `go f(s)`, this new goroutine executes concurrently with the calling one. All goroutines in a program share the same address space. Access to shared memory must be synchronized; the `sync` package provides useful primitives, although you won't need them often in Go as there are other primitives."*

**Вопросы — ответь по-английски:**
1. What is a goroutine? (одно предложение)
2. What must be synchronized and why?
3. What does the author imply about the `sync` package usage in Go?

**Эталон:**
1. A goroutine is a lightweight thread managed by the Go runtime that runs concurrently with other goroutines.
2. Access to shared memory must be synchronized because all goroutines share the same address space, which can lead to race conditions.
3. The author implies that `sync` is rarely needed in Go because the language offers other concurrency primitives (channels, etc.).

---

### Задание 2. Словарь технического текста

Переведи термины и составь одно предложение с каждым по-английски (не копируй из словаря — придумай сам).

| Термин | Перевод | Твоё предложение |
|--------|---------|-----------------|
| concurrent | | |
| idempotent | | |
| deterministic | | |
| backpressure | | |
| throughput | | |
| latency | | |
| graceful shutdown | | |
| race condition | | |
| deadlock | | |
| backoff (exponential) | | |

**Эталон предложений (пример):**
- *concurrent* — «The server handles concurrent requests without blocking the main thread.»
- *idempotent* — «A DELETE request should be idempotent: calling it twice has the same effect as calling it once.»
- *backpressure* — «The consumer applies backpressure to slow down the producer when the queue is full.»

---

### Задание 3. Скимминг — найди главное за 60 секунд

Поставь таймер на 60 секунд и прочитай отрывок из Go Release Notes (Go 1.21).

> *"Starting in Go 1.21, the Go toolchain is itself just a normal Go module, with a go line and a toolchain line. You can select a Go toolchain in the same way you select a module dependency. The go line in a go.mod file now specifies the minimum required Go version. If the toolchain running go commands is older than that go line, it will print a warning message. The new toolchain line in go.mod specifies the suggested toolchain to use. If the current toolchain is older than the toolchain line, the go command will try to download and use the specified toolchain.*
>
> *The minimum bootstrap version to build Go from source has been raised from Go 1.17 to Go 1.20. This means that to build Go 1.21 from source you must already have Go 1.20 or later installed.*
>
> *New built-in functions min and max compute the smallest (or largest, for max) value of a fixed number of arguments of ordered types. New built-in function clear deletes all elements from a map or zeroes all elements of a slice.*
>
> *The new log/slog package provides structured logging with levels. Structured log records consist of a message, a level, and a set of key-value pairs."*

После прочтения — без возврата к тексту — ответь:
1. What changed about the Go toolchain in 1.21?
2. Name two new built-in functions (not min/max) and what they do.
3. What does `log/slog` provide?

**Эталон:**
1. The Go toolchain is now treated as a regular Go module; `go.mod` can specify a minimum Go version and a suggested toolchain, which Go will download automatically if needed.
2. `clear` — removes all elements from a map or zeroes a slice. (min/max are also new.)
3. `log/slog` provides structured, leveled logging with key-value pairs.

---

### Задание 4. Паттерны технического письма — структура

В технической документации встречаются устойчивые конструкции. Запомни и переведи их смысл (не дословно):

| Фраза | Что означает на практике |
|-------|--------------------------|
| *"This behavior is unspecified."* | |
| *"The caller is responsible for closing the connection."* | |
| *"This function panics if the argument is nil."* | |
| *"Deprecated: use X instead."* | |
| *"This API is experimental and subject to change."* | |
| *"Returns zero value if the key is not found."* | |
| *"It is safe for concurrent use."* | |
| *"The zero value is ready to use."* | |

**Эталон:**
- *"This behavior is unspecified."* — не рассчитывай на это поведение, оно может измениться.
- *"The caller is responsible for closing the connection."* — ты обязан вызвать Close() сам, иначе утечка ресурсов.
- *"It is safe for concurrent use."* — можно вызывать из нескольких горутин без мьютекса.
- *"The zero value is ready to use."* — не нужен конструктор, `var x T` уже рабочий объект.

---

### Задание 5. RFC — читаем спецификацию

Прочитай отрывок из RFC 9110 (HTTP Semantics) и выдели структуру.

> *"The GET method requests transfer of a current selected representation for the target resource. GET is the primary mechanism of information retrieval and the focus of almost all performance optimizations. Hence, when people speak of retrieving some identifiable information via HTTP, they are generally referring to making a GET request.*
>
> *A client can alter the semantics of GET to be a 'range request', requesting transfer of only some part(s) of the selected representation, by sending a Range header field in the request.*
>
> *A payload within a GET request message has no defined semantics; sending a payload body on a GET request might cause some existing implementations to reject the request."*

**Задания:**
1. Перефразируй первый абзац одним предложением по-английски.
2. Что делает заголовок `Range`? Ответь одним предложением.
3. Почему не стоит отправлять тело в GET-запросе? Переформулируй предупреждение своими словами.

**Эталон:**
1. GET is the main HTTP method for retrieving a resource's current representation and is the foundation of most HTTP performance work.
2. The `Range` header lets a client request only a portion of the resource instead of the full representation.
3. Sending a body with GET is undefined behavior — many servers will reject or ignore it.

---

### Задание 6. Переведи godoc на русский — осмысленно

Переведи следующий godoc-комментарий на русский, сохраняя точность:

```
// Dial connects to the address on the named network.
// Known networks are "tcp", "tcp4" (IPv4-only), "tcp6" (IPv6-only),
// "udp", "udp4" (IPv4-only), "udp6" (IPv6-only), "ip", "ip4"
// (IPv4-only), "ip6" (IPv6-only), "unix", "unixgram" and "unixpacket".
// For TCP and UDP networks, the address has the form "host:port".
// The host must be a literal IP address, or a host name that can be
// resolved to IP addresses. The port must be a literal port number
// or a service name. If the host is a literal IPv6 address it must
// be enclosed in square brackets, as in "[2001:db8::1]:80" or
// "[fe80::1%lo0]:80". The zone identifier %lo0 shown here is optional.
// For Unix networks, the address must be a file system path.
```

**Критерий:** твой перевод должен быть понятен разработчику, который никогда не видел этот код.

---

### Задание 7. Man-страница — найди нужное

Прочитай фрагмент из `man curl` и ответь на вопросы:

> *`-d, --data <data>`*
> *(HTTP) Sends the specified data in a POST request to the HTTP server, in the same way that a browser does when a user has filled in an HTML form and presses the submit button. This will cause curl to pass the data to the server using the content-type `application/x-www-form-urlencoded`. Compare to `-F, --form`.*
>
> *`--data` can be used multiple times in a command line.*
>
> *If you start the data with the letter `@`, the rest should be a file name to read the data from, or `-` if you want curl to read the data from stdin. Multiple files can also be specified. Posting data from a file named 'foobar' would thus be done with `--data @foobar`. When `--data` is told to read from a file like that, carriage returns and newlines will be stripped out. If you don't want the `@` character to have a special meaning, use `--data-raw` instead.*

1. Как передать тело запроса из файла `payload.json`?
2. Какой Content-Type выставляет curl при использовании `-d`?
3. Чем `--data-raw` отличается от `--data`?

**Эталон:**
1. `curl --data @payload.json https://example.com/api`
2. `application/x-www-form-urlencoded`
3. `--data-raw` treats the `@` character literally instead of as a file reference.

---

### Задание 8. Release Notes — что ломает совместимость?

Прочитай следующий (реальный) фрагмент release notes и выпиши только **breaking changes**:

> *Go 1.22 makes two changes to "for" loops.*
> *First, each iteration of a for loop now creates new loop variables, instead of the variables being created once and reused. This change eliminates a common source of bugs in Go programs.*
> *Second, "for" loops may now range over integers.*
>
> *The new math/rand/v2 package provides a cleaner API with improved algorithms. The existing math/rand package is unchanged and will continue to work.*
>
> *The net/http package now rejects HTTP/1.1 requests with both a Content-Length and a Transfer-Encoding: chunked header, matching the HTTP/1.1 specification.*

**Задание:** какие из изменений требуют правок в существующем коде? Почему?

**Эталон:**
- **For loop variable semantics** — это breaking change для кода, который опирается на то, что loop variable одна для всех итераций (паттерн с замыканием `go func() { ... i ... }()` теперь работает правильно, но если код явно полагался на старое поведение — нужна проверка).
- **net/http rejection of ambiguous headers** — если сервер или клиент отправлял Content-Length + Transfer-Encoding, запросы теперь будут отклонены.
- `math/rand/v2` — не ломает; это новый пакет.

---

### Задание 9. Синтез — напиши TL;DR

Прочитай любую страницу официальной документации на свой выбор (godoc, RFC, спецификацию). Напиши **TL;DR на английском** в 3–5 предложениях так, чтобы коллега понял суть без чтения оригинала.

Формат:
```
Source: <URL или название>
TL;DR:
<твои 3–5 предложений>
```

---

### Задание 10. Словарный тренажёр — «технический» vs «обычный» английский

Одна и та же идея в технической документации и в разговоре звучит по-разному. Заполни таблицу:

| Техническая фраза | Разговорный эквивалент |
|-------------------|----------------------|
| *"The operation is O(1) amortized."* | |
| *"Ensure the mutex is unlocked before calling this function."* | |
| *"The behavior is undefined when the slice is nil."* | |
| *"This endpoint is idempotent."* | |
| *"Avoid calling this in a hot path."* | |

**Эталон:**
- *"The operation is O(1) amortized."* → "It's basically instant, even if it's occasionally slow."
- *"Ensure the mutex is unlocked before calling this function."* → "Don't call this while you're holding the lock."
- *"Avoid calling this in a hot path."* → "Don't put this in code that runs a million times per second."

---

## Полезные ссылки

- [Go Documentation](https://pkg.go.dev/)
- [RFC 9110 — HTTP Semantics](https://www.rfc-editor.org/rfc/rfc9110)
- [Go Release Notes](https://go.dev/doc/devel/release)
- [The Go Programming Language Specification](https://go.dev/ref/spec)
- [Effective Go](https://go.dev/doc/effective_go)

---

## Чекпоинты готовности

- [ ] Читаю godoc страницу и понимаю её за 2 минуты
- [ ] Нахожу breaking changes в release notes с первого чтения
- [ ] Пишу TL;DR чужой документации понятным языком
- [ ] Знаю 30+ технических терминов без словаря
- [ ] Понимаю RFC-стиль письма («MUST», «SHOULD», «MAY»)
