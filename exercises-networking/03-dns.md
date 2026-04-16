# 03. DNS

## Цель
Делать запросы с `dig`/`drill`, понимать записи A/AAAA/CNAME/MX/NS/TXT, кэширование, TTL, split-horizon.

---

## Задания

### Задание 1. dig

1. `dig example.com A` — ответ, флаги `qr`, `aa`, `ad`.
2. `dig +trace example.com` — цепочка делегирования (может быть длинной).

**Аннотированный вывод `dig example.com A`:**

```bash
$ dig example.com A

; <<>> DiG 9.18.1 <<>> example.com A
;; global options: +cmd

;; Got answer:
;; ->>HEADER<<- opcode: QUERY, status: NOERROR, id: 12345
;;              ^операция  ^результат (NOERROR / NXDOMAIN / SERVFAIL)
;; flags: qr rd ra; QUERY: 1, ANSWER: 1, AUTHORITY: 0, ADDITIONAL: 1
;;        ^флаги:
;;   qr  — Query Response (это ответ, а не запрос)
;;   rd  — Recursion Desired (клиент попросил рекурсию)
;;   ra  — Recursion Available (сервер поддерживает рекурсию)
;;   aa  — Authoritative Answer (отвечает авторитативный сервер — не кэш)
;;   ad  — Authenticated Data (DNSSEC проверен)

;; QUESTION SECTION:          ← что спросили
;example.com.                 IN      A

;; ANSWER SECTION:            ← ответ
example.com.          3600    IN      A       93.184.216.34
;;                    ^TTL    ^класс  ^тип    ^значение
;;                    (секунд, через сколько кэш устаревает)

;; Query time: 45 msec        ← время ответа (если из кэша — < 1 ms)
;; SERVER: 1.1.1.1#53         ← какой DNS-сервер ответил
;; WHEN: Thu Apr 16 12:00:00 UTC 2026
;; MSG SIZE  rcvd: 56         ← размер ответа в байтах
```

> 💡 Подсказка: если TTL уменьшается с каждым запросом — ответ из кэша резолвера. Если всегда одинаковый — скорее всего авторитативный ответ (флаг `aa`).

**Схема процесса DNS-разрешения:**

```
Браузер                Локальный резолвер      Корневые серверы    TLD (.com)     Авторитатив
   |                        |                        |                 |              |
   |--- "example.com?" ---->|                        |                 |              |
   |                        |--- запрос к root ----->|                 |              |
   |                        |<-- "спроси .com NS" ---|                 |              |
   |                        |--- запрос к .com NS ---|---------------->|              |
   |                        |<-- "спроси ns1.example.com NS" ----------|              |
   |                        |--- запрос к ns1.example.com -------------|------------->|
   |                        |<-- "example.com A 93.184.216.34" --------|-------------|
   |<-- 93.184.216.34 ------|                        |                 |              |
   |  (кэшируется на TTL)   |                        |                 |              |
```

### Задание 2. Резолвер

1. Где у тебя резолвер: `/etc/resolv.conf` или systemd-resolved (`resolvectl status`)?
2. Сравни ответы `dig @1.1.1.1` и `dig @8.8.8.8` для одного имени.

**Формат `/etc/resolv.conf`:**

```
# /etc/resolv.conf

# Первичный DNS-сервер (опрашивается первым)
nameserver 1.1.1.1

# Резервный DNS-сервер
nameserver 8.8.8.8

# Домен поиска: при запросе "mail" автодобавляется ".corp.example.com"
search corp.example.com example.com

# Таймаут ожидания ответа от каждого сервера (секунды, по умолчанию 5)
options timeout:2

# Максимальное число попыток на каждый сервер
options attempts:3
```

> 💡 Подсказка: на системах с systemd `/etc/resolv.conf` часто является симлинком на `/run/systemd/resolve/stub-resolv.conf` (указывает на `127.0.0.53` — локальный stub). Проверь: `ls -la /etc/resolv.conf`.

### Задание 3. Типы записей

1. Получи `MX` для домена почты (например `gmail.com`).
2. `TXT` для SPF: `dig txt _spf.google.com` (пример).

**Таблица типов DNS-записей с примерами:**

| Тип    | Назначение                          | Пример значения                                 |
|--------|-------------------------------------|-------------------------------------------------|
| A      | IPv4-адрес хоста                   | `93.184.216.34`                                 |
| AAAA   | IPv6-адрес хоста                   | `2606:2800:220:1:248:1893:25c8:1946`            |
| CNAME  | Псевдоним (alias) к другому имени  | `www → example.com.`                            |
| MX     | Почтовый сервер (с приоритетом)    | `10 mail.example.com.`                          |
| NS     | Авторитативный сервер зоны         | `ns1.example.com.`                              |
| TXT    | Текстовая запись (SPF, DKIM, verify)| `"v=spf1 include:_spf.google.com ~all"`         |
| PTR    | Обратный DNS (IP → имя)            | `34.216.184.93.in-addr.arpa → example.com.`     |
| SOA    | Start of Authority — параметры зоны| Серийный номер, TTL, email admin                |
| SRV    | Сервис (адрес + порт + приоритет)  | `_http._tcp.example.com 0 5 80 www.example.com.`|
| CAA    | Разрешённые CA для сертификатов    | `0 issue "letsencrypt.org"`                     |

```bash
# MX записи Gmail
$ dig MX gmail.com +short
10 alt1.gmail-smtp-in.l.google.com.
20 alt2.gmail-smtp-in.l.google.com.
30 alt3.gmail-smtp-in.l.google.com.
40 alt4.gmail-smtp-in.l.google.com.
5 gmail-smtp-in.l.google.com.
# Число перед именем — приоритет (меньше = выше приоритет)

# SPF запись
$ dig TXT _spf.google.com +short
"v=spf1 include:_netblocks.google.com include:_netblocks2.google.com ~all"
# v=spf1 — версия SPF
# include: — разрешённые отправители
# ~all — остальные — softfail
```

### Задание 4. Обратный DNS

1. `dig -x <ip>` для публичного IP — что возвращает PTR?

```bash
$ dig -x 1.1.1.1 +short
one.one.one.one.

$ dig -x 8.8.8.8 +short
dns.google.
```

PTR-запись важна для:
- Email-серверов (проверка, что IP соответствует домену отправителя)
- Логирования (имена вместо IP в логах)
- Базовой верификации идентичности сервера

### Задание 5. Кэш и TTL

1. Дважды подряд `dig` с одним и тем же именем — сравни TTL в ответе.
2. Почему низкий TTL усложняет жизнь при смене IP?

```bash
# Первый запрос (с авторитативного сервера):
$ dig example.com +short
93.184.216.34
# Время: 45 ms

# Второй запрос (из кэша резолвера):
$ dig example.com +noall +answer
example.com.    3542    IN  A  93.184.216.34
#               ^TTL уменьшился (3600 → 3542, прошло ~58 секунд)
# Время: 1 ms — из кэша
```

**Почему низкий TTL создаёт проблемы:**
- Высокий TTL (86400 = 1 день): после смены IP старый адрес будет кэшироваться у клиентов сутки
- Низкий TTL (60 секунд): быстрое переключение, но каждые 60 секунд миллионы клиентов делают новый запрос → нагрузка на DNS-серверы
- Практика: за 24–48 часов до миграции снижают TTL до 300–600 секунд, мигрируют, потом поднимают обратно

### Задание 6. DNSSEC (обзор)

1. Флаг `ad` в `dig +dnssec` — что означает?
2. Зачем DNSSEC, если всё равно нужен TLS для конфиденциальности?

```bash
$ dig +dnssec +short cloudflare.com A
104.16.132.229
104.16.133.229
A 13 2 300 ... (RRSIG-подпись)
```

Флаг `ad` (Authenticated Data) означает, что резолвер проверил DNSSEC-подписи и данные подлинны — не были подменены на пути от авторитативного сервера.

**DNSSEC vs TLS:** DNSSEC защищает от **подмены DNS-ответов** (DNS spoofing, cache poisoning). TLS защищает **сами данные** от прослушивания. Они дополняют друг друга: DNSSEC гарантирует, что ты подключаешься к правильному IP, TLS — что соединение зашифровано.

### Задание 7. Проблемы

1. Симптомы: «работает по IP, не работает по имени» — план отладки в 5 шагов.
2. `systemd-resolve --status` или `resolvectl query` — локальные симптомы.

**5 шагов отладки DNS:**

```bash
# Шаг 1: проверить, что резолвер настроен
cat /etc/resolv.conf

# Шаг 2: прямой запрос к публичному DNS (исключить локальный резолвер)
dig @8.8.8.8 example.com A

# Шаг 3: проверить через системный резолвер
dig example.com A

# Шаг 4: проверить доступность DNS-сервера
ping -c 3 $(grep nameserver /etc/resolv.conf | head -1 | awk '{print $2}')

# Шаг 5: проверить через systemd-resolved (если используется)
resolvectl query example.com
resolvectl status
```

### Задание 8. Split DNS

1. Объясни кейс: внутри корпоративной сети имя `intranet.corp` резолвится иначе, чем из интернета.

**Схема Split DNS:**

```
Из корпоративной сети:                   Из интернета:
[PC] → [внутренний DNS 10.0.0.53]       [PC] → [8.8.8.8]
         ↓                                         ↓
  app.corp → 10.0.1.50 (внутренний IP)   app.corp → NXDOMAIN (не существует)
  api.example.com → 10.0.2.100           api.example.com → 203.0.113.50 (публичный)
```

Используется для:
- Внутренних сервисов, недоступных снаружи (`intranet.corp`)
- Оптимизации: внутри сети → внутренний IP (без NAT), снаружи → публичный IP
- Безопасности: не раскрывать внутреннюю топологию

### Задание 9. DoH/DoT (концепция)

1. Чем DNS-over-HTTPS отличается от классического UDP 53 с точки зрения провайдера и приватности?

| Протокол | Порт | Шифрование | Видно провайдеру |
|----------|------|------------|-----------------|
| DNS UDP  | 53   | Нет        | Все запросы (имена сайтов) |
| DNS TCP  | 53   | Нет        | Все запросы |
| DoT      | 853  | TLS        | Только факт DNS-запроса (зашифровано) |
| DoH      | 443  | HTTPS      | Неотличим от обычного HTTPS-трафика |

DoH наиболее приватен: провайдер видит только HTTPS-трафик к IP резолвера (например, `1.1.1.1:443`), но не видит конкретные запрошенные имена.

### Задание 10. Практика

1. Составь шпаргалку из 5 команд `dig` для A, AAAA, MX, NS, trace.

```bash
# A-запись (IPv4)
dig example.com A +short

# AAAA-запись (IPv6)
dig example.com AAAA +short

# MX-записи почтовых серверов
dig example.com MX +short

# NS-записи (авторитативные серверы зоны)
dig example.com NS +short

# Трассировка делегирования от корневых серверов
dig +trace example.com

# Бонус: запрос к конкретному серверу
dig @1.1.1.1 example.com A

# Бонус: обратный DNS
dig -x 93.184.216.34 +short
```

---

## Полезные ссылки

- [DNS Lookup Tool (MXToolbox)](https://mxtoolbox.com/DNSLookup.aspx) — онлайн-проверка DNS-записей
- [RFC 1035 — Domain Names](https://www.rfc-editor.org/rfc/rfc1035) — основная спецификация DNS
- [Cloudflare: What is DNS?](https://www.cloudflare.com/learning/dns/what-is-dns/) — понятное введение в DNS
- [dnsviz.net](https://dnsviz.net/) — визуализация DNS-цепочки и DNSSEC
- [Julia Evans — DNS разобрана](https://jvns.ca/blog/2022/01/11/how-to-find-a-domains-authoritative-nameserver/) — практические советы по отладке

---

## Чекпоинты готовности

- [ ] Уверенно пользуюсь `dig` и читаю секцию ANSWER
- [ ] Знаю основные типы записей и назначение TTL
- [ ] Понимаю роль резолвера на хосте
- [ ] Могу отличить проблему DNS от проблемы маршрута
- [ ] Знаю основы DNSSEC и DoH на уровне «зачем»
