# 07. HTTP(S), заголовки, TLS, curl

## Цель
Отлаживать HTTP-клиенты и API через `curl`, читать коды ответов, заголовки, цепочку TLS, редиректы.

---

## Задания

### Задание 1. Базовый curl

1. `curl -v https://example.com` — статус, заголовки, тело.
2. `curl -o /dev/null -s -w '%{http_code}\n' URL` — только код.

**Аннотированный вывод `curl -v https://example.com`:**

```bash
$ curl -v https://example.com 2>&1

*   Trying 93.184.216.34:443...         ← DNS уже разрешён, подключаемся
* Connected to example.com (93.184.216.34) port 443 (#0)  ← TCP соединение
* ALPN: offers h2,http/1.1             ← предлагаем HTTP/2 или 1.1
* TLSv1.3 (OUT), TLS handshake, Client hello (1):  ← начало TLS handshake
* TLSv1.3 (IN), TLS handshake, Server hello (2):   ← сервер ответил
* TLSv1.3 (IN), TLS handshake, Encrypted Extensions (8):
* TLSv1.3 (IN), TLS handshake, Certificate (11):   ← сервер прислал сертификат
* TLSv1.3 (IN), TLS handshake, CERT verify (15):   ← проверка подписи сертификата
* TLSv1.3 (IN), TLS handshake, Finished (20):      ← TLS установлен
* TLSv1.3 (OUT), TLS change cipher, Change cipher spec (1):
* SSL connection using TLSv1.3 / TLS_AES_256_GCM_SHA384  ← версия и cipher
* ALPN: server accepted h2              ← сервер согласился на HTTP/2
* Server certificate:
*  subject: C=US; ST=California; L=Los Angeles; O=Internet Corporation for Assigned Names and Numbers; CN=www.example.org
*  start date: Jan 30 00:00:00 2024 GMT  ← дата начала действия сертификата
*  expire date: Mar  1 23:59:59 2025 GMT  ← дата окончания (ВАЖНО мониторить!)
*  subjectAltName: host "example.com" matched cert's "example.com"  ← имя совпадает
*  issuer: C=US; O=DigiCert Inc; CN=DigiCert Global G2 TLS RSA SHA256 2020 CA1  ← CA
*  SSL certificate verify ok.           ← сертификат действителен и доверен
> GET / HTTP/2                          ← HTTP запрос (> = исходящие заголовки)
> Host: example.com
> User-Agent: curl/7.88.1
> Accept: */*
>
< HTTP/2 200                            ← HTTP ответ (< = входящие заголовки)
< content-type: text/html; charset=UTF-8
< content-length: 1256
< cache-control: max-age=604800         ← кэш на 7 дней
< date: Thu, 16 Apr 2026 12:00:00 GMT
< etag: "3147526947"
<
<!doctype html>                         ← тело ответа
<html>...
```

**Шпаргалка опций curl:**

| Опция                        | Назначение                                           |
|------------------------------|------------------------------------------------------|
| `-v`                         | Verbose: заголовки + TLS handshake                  |
| `-I`                         | HEAD-запрос (только заголовки, без тела)            |
| `-L`                         | Следовать редиректам (301, 302)                     |
| `-s`                         | Silent: без прогресс-бара                           |
| `-o /dev/null`               | Отбросить тело ответа                               |
| `-w '%{http_code}'`          | Вывести код ответа после запроса                    |
| `-H 'Key: Value'`            | Добавить заголовок запроса                          |
| `-X POST`                    | Указать HTTP-метод                                  |
| `-d 'data'`                  | Тело запроса (для POST/PUT)                         |
| `--data-raw 'json'`          | Тело без экранирования `@`                          |
| `-u user:pass`               | Basic Auth                                          |
| `--connect-timeout 5`        | Таймаут TCP-соединения (секунды)                    |
| `--max-time 30`              | Максимальное время всего запроса                    |
| `-k` / `--insecure`          | Игнорировать ошибки сертификата (только для отладки!)|
| `--resolve host:port:ip`     | Принудительно указать IP для хоста                  |
| `--http2`                    | Принудительно HTTP/2                                |
| `--http1.1`                  | Принудительно HTTP/1.1                              |
| `-c cookies.txt -b cookies.txt` | Сохранять и отправлять куки                     |
| `-x http://proxy:8080`       | Использовать прокси                                 |
| `--cacert /path/to/ca.pem`   | Указать корневой CA для проверки                   |

### Задание 2. Методы и тело

1. `curl -X POST -d '{"a":1}' -H 'Content-Type: application/json' URL` (используй httpbin.org или локальный mock).

```bash
# POST с JSON телом
$ curl -s -X POST https://httpbin.org/post \
  -H 'Content-Type: application/json' \
  -d '{"name": "test", "value": 42}'

# PUT для обновления
$ curl -s -X PUT https://httpbin.org/put \
  -H 'Authorization: Bearer my-token' \
  -H 'Content-Type: application/json' \
  -d '{"status": "active"}'

# DELETE
$ curl -s -X DELETE https://httpbin.org/delete \
  -H 'Authorization: Bearer my-token'

# Измерение времени компонентов запроса
$ curl -s -o /dev/null -w "
dns:        %{time_namelookup}s
tcp:        %{time_connect}s
tls:        %{time_appconnect}s
first_byte: %{time_starttransfer}s
total:      %{time_total}s
size:       %{size_download} bytes
" https://example.com
```

### Задание 3. Редиректы

1. `curl -L` — следовать редиректам; `-I` — только заголовки.

```bash
# Без -L: видим редирект
$ curl -I http://example.com
HTTP/1.1 301 Moved Permanently
Location: https://example.com/    ← куда редиректит
Content-Length: 0

# С -L: следуем по цепочке
$ curl -L -v http://example.com 2>&1 | grep -E "^[<>*].*HTTP|Location"
> GET / HTTP/1.1
< HTTP/1.1 301 Moved Permanently
< Location: https://example.com/
* Issue another request to this URL: 'https://example.com/'
> GET / HTTP/2
< HTTP/2 200

# Максимальное число редиректов (по умолчанию 30)
$ curl -L --max-redirs 5 URL
```

### Задание 4. TLS

1. `curl -vI https://example.com 2>&1 | grep -i ssl` — версия протокола, cipher.
2. `openssl s_client -connect example.com:443 -servername example.com` — цепочка сертификатов, OCSP staple (если есть).

**Аннотированный вывод `openssl s_client`:**

```bash
$ openssl s_client -connect example.com:443 -servername example.com
CONNECTED(00000003)
depth=2 C=US, O=DigiCert Inc, OU=www.digicert.com, CN=DigiCert Global Root G2
verify return:1
depth=1 C=US, O=DigiCert Inc, CN=DigiCert Global G2 TLS RSA SHA256 2020 CA1
verify return:1
depth=0 C=US, ..., CN=www.example.org
verify return:1
---
Certificate chain                    ← цепочка сертификатов (leaf → intermediate → root)
 0 s:C=US, ..., CN=www.example.org  ← leaf-сертификат (сайта)
   i:C=US, ..., CN=DigiCert Global G2 TLS RSA SHA256 2020 CA1  ← кто подписал
 1 s:C=US, ..., CN=DigiCert Global G2 TLS RSA SHA256 2020 CA1  ← intermediate CA
   i:C=US, ..., CN=DigiCert Global Root G2  ← root CA
---
Server certificate
-----BEGIN CERTIFICATE-----
MIIHaDCCBVCgAwIBAgIQA...  ← PEM-encoded сертификат
-----END CERTIFICATE-----
subject=C=US, ..., CN=www.example.org
issuer=C=US, ..., CN=DigiCert Global G2 TLS RSA SHA256 2020 CA1
---
No client certificate CA names sent
Peer signing digest: SHA256
Peer signature type: RSA-PSS
Server Temp Key: X25519, 253 bits    ← ключ ECDH для Perfect Forward Secrecy
---
SSL handshake has read 4384 bytes and written 395 bytes
Verification: OK                     ← сертификат проверен успешно
---
New, TLSv1.3, Cipher is TLS_AES_256_GCM_SHA384  ← версия TLS и cipher
Server public key is 2048 bit        ← размер RSA ключа
Secure Renegotiation IS NOT supported
Compression: NONE
Expansion: NONE
No ALPN negotiated
Early data was not sent
Verify return code: 0 (ok)           ← 0 = всё хорошо
---
```

```bash
# Проверить дату истечения сертификата
$ echo | openssl s_client -connect example.com:443 2>/dev/null | \
  openssl x509 -noout -dates
notBefore=Jan 30 00:00:00 2024 GMT
notAfter=Mar  1 23:59:59 2025 GMT    ← сюда смотреть!

# Проверить все домены в сертификате (SAN)
$ echo | openssl s_client -connect example.com:443 2>/dev/null | \
  openssl x509 -noout -text | grep -A1 "Subject Alternative Name"
```

### Задание 5. SNI

1. Почему на одном IP может быть много разных сертификатов?

**SNI (Server Name Indication)** — расширение TLS, в котором клиент в ClientHello указывает имя хоста. Это позволяет серверу выбрать правильный сертификат до установки шифрования.

```
Клиент → ClientHello: server_name = "blog.example.com"
Сервер → выбирает сертификат для "blog.example.com"
```

Без SNI один IP может иметь только один сертификат. С SNI — тысячи виртуальных хостов на одном IP (как у shared hosting, CDN, nginx с несколькими `server { ... }` блоками).

### Задание 6. HTTP/2

1. `curl --http2 -v https://google.com` — признак h2 в выводе.

```bash
$ curl --http2 -v https://google.com 2>&1 | head -30
* ALPN: offers h2,http/1.1
...
* ALPN: server accepted h2       ← согласовано HTTP/2
* Using HTTP2, server supports multiplexing
...
> GET / HTTP/2                   ← запрос по HTTP/2
...
< HTTP/2 200                     ← ответ по HTTP/2
```

HTTP/2 преимущества: мультиплексирование (много запросов по одному соединению), сжатие заголовков (HPACK), server push.

### Задание 7. Куки и сессии

1. `curl -c cookies.txt -b cookies.txt` — сохранение сессии.

```bash
# Шаг 1: логин (сохранить куку сессии)
$ curl -s -c session.txt -X POST https://example.com/login \
  -d 'user=admin&pass=secret'

# Шаг 2: использовать сессию (отправить куку)
$ curl -s -b session.txt https://example.com/profile

# Просмотр cookies.txt (формат Netscape)
$ cat session.txt
# Netscape HTTP Cookie File
example.com  FALSE  /  TRUE  0  session_id  abc123xyz
```

### Задание 8. Таймауты

1. `--connect-timeout`, `--max-time` — зачем в скриптах и healthcheck.

```bash
# Healthcheck скрипт с таймаутами
#!/bin/bash
HTTP_CODE=$(curl -s \
  --connect-timeout 3 \   # TCP handshake должен занять < 3 сек
  --max-time 10 \          # весь запрос < 10 сек (включая TLS + HTTP)
  -o /dev/null \
  -w '%{http_code}' \
  https://my-service/health)

if [ "$HTTP_CODE" -eq 200 ]; then
  echo "OK"
else
  echo "FAIL: HTTP $HTTP_CODE"
  exit 1
fi
```

Без таймаутов curl может зависнуть навсегда при зависшем TCP-соединении (например, если сервер упал, но TCP RST не пришёл — firewall просто дропает пакеты без ответа).

### Задание 9. Прокси

1. `curl -x http://proxy:8080 URL` — когда нужен корпоративный прокси.

```bash
# Явный прокси
$ curl -x http://squid.corp.example.com:3128 https://api.external.com/data

# Через переменные окружения (подхватываются curl автоматически)
$ export http_proxy=http://proxy:8080
$ export https_proxy=http://proxy:8080
$ export no_proxy=localhost,127.0.0.1,*.corp.example.com  # не проксировать

# Прокси с авторизацией
$ curl -x http://user:pass@proxy:8080 https://example.com
```

### Задание 10. Практика

1. Воспроизведи ошибку API: неверный заголовок `Accept`, неверный метод — задокументируй, что вернул сервер (4xx) и как исправил.

**Справочник HTTP-кодов ответов:**

| Код  | Значение                  | Типичная причина                                     |
|------|---------------------------|------------------------------------------------------|
| 200  | OK                        | Успех                                                |
| 201  | Created                   | Ресурс создан (POST)                                 |
| 204  | No Content                | Успех, тела нет (DELETE)                             |
| 301  | Moved Permanently         | Перманентный редирект                                |
| 302  | Found (временный)         | Временный редирект                                   |
| 400  | Bad Request               | Ошибка в запросе клиента (синтаксис, валидация)      |
| 401  | Unauthorized              | Нет аутентификации (нужен Bearer token, Basic Auth)  |
| 403  | Forbidden                 | Аутентифицирован, но нет прав                        |
| 404  | Not Found                 | Ресурс не найден                                     |
| 405  | Method Not Allowed        | Метод не поддерживается (GET вместо POST)            |
| 406  | Not Acceptable            | Сервер не может вернуть в запрошенном `Accept` формате|
| 408  | Request Timeout           | Клиент не успел отправить запрос                     |
| 409  | Conflict                  | Конфликт состояния (дубликат)                        |
| 429  | Too Many Requests         | Rate limiting                                        |
| 500  | Internal Server Error     | Ошибка на стороне сервера                            |
| 502  | Bad Gateway               | Прокси/LB получил ошибку от upstream                |
| 503  | Service Unavailable       | Сервис недоступен (перегрузка, деплой)               |
| 504  | Gateway Timeout           | Прокси не получил ответ от upstream вовремя          |

```bash
# Воспроизведение ошибок:

# 405 Method Not Allowed
$ curl -s -o /dev/null -w '%{http_code}' -X DELETE https://httpbin.org/get
405

# 406 Not Acceptable  
$ curl -s -o /dev/null -w '%{http_code}' \
  -H 'Accept: application/xml' https://api.example.com/data
406

# Исправление: указать правильный Accept
$ curl -s -H 'Accept: application/json' https://api.example.com/data
{"result": "ok"}
```

---

## Полезные ссылки

- [curl man page](https://curl.se/docs/manpage.html) — полная документация curl
- [httpbin.org](https://httpbin.org/) — HTTP тест-сервис для практики curl
- [Mozilla HTTP Status Codes](https://developer.mozilla.org/ru/docs/Web/HTTP/Status) — справочник кодов с объяснениями на русском
- [Everything curl](https://everything.curl.dev/) — книга о curl (бесплатная)
- [SSL Labs Server Test](https://www.ssllabs.com/ssltest/) — онлайн анализ TLS конфигурации сервера

---

## Чекпоинты готовности

- [ ] Уверенно использую `curl -v` для отладки
- [ ] Понимаю редиректы, методы, JSON-тело
- [ ] Могу просмотреть TLS через `openssl s_client`
- [ ] Знаю роль SNI и HTTP/2 признаки
- [ ] Настраиваю таймауты и прокси
