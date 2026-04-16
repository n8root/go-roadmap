# 06. Async Chat Communication (Slack / Discord / Teams)

## Цель
Писать в рабочий чат чётко, по делу, без потери информации при асинхронном общении; уметь сообщать об инцидентах, задавать вопросы, давать обновления статуса.

---

## Принципы асинхронного чата

1. **Весь контекст в одном сообщении** — получатель не должен спрашивать «а что за задача?»
2. **Один тред — одна тема** — не смешивай инцидент и feature request
3. **Указывай action items явно** — кто, что, к какому сроку
4. **Сигнализируй уровень срочности** — не всё URGENT
5. **Thread > канал** — обсуждение в треде, итог в канале

---

## Задания

### Задание 1. Переведи бытовые фразы в рабочий чат

Эти фразы типичны для русского чата, но на английском звучат либо грубо, либо непонятно. Найди правильный эквивалент:

| Русская фраза | Плохой дословный перевод | Правильный вариант |
|---------------|--------------------------|-------------------|
| «Смотри в тред» | «Look in thread» | |
| «Сделал, проверь» | «I did, check» | |
| «Не работает» | «Not working» | |
| «Кто знает как это починить?» | «Who knows how to fix this?» | |
| «Ждём тебя» | «We wait you» | |
| «Всё, сдаюсь» | «All, I give up» | |
| «Сейчас гляну» | «Now look» | |

**Эталон:**
- «Смотри в тред» → «Context in the thread above 👆»
- «Сделал, проверь» → «Done — can you take a look when you get a chance?»
- «Не работает» → «Seeing an issue with X — details below»
- «Кто знает как это починить?» → «Anyone familiar with Y? Running into an issue with Z»
- «Ждём тебя» → «We're waiting on your input to proceed. No rush, just flagging.»
- «Всё, сдаюсь» → «I'm stuck on this — would appreciate a second pair of eyes»
- «Сейчас гляну» → «On it» / «Looking into it now»

---

### Задание 2. Структурированное сообщение об инциденте

При инциденте в production важно быстро донести факты. Шаблон:

```
🚨 [INCIDENT] <одна строка что случилось>

**Status:** investigating / identified / resolving / resolved
**Impact:** <кто и как затронут>
**Started:** <когда>
**Root cause:** <если известно>
**Next update:** <через сколько минут>
```

**Ситуация:** В 14:32 упал сервис оплаты. Все запросы на `POST /payments` возвращают 503. Затронуто ~200 пользователей в минуту. Ты ещё выясняешь причину.

Напиши Slack-сообщение:

**Эталон:**
```
🚨 [INCIDENT] Payment service is down — POST /payments returning 503

**Status:** Investigating
**Impact:** ~200 payment attempts/min are failing; no successful charges since 14:32
**Started:** 14:32 UTC
**Root cause:** Unknown — checking DB connections and upstream gateway logs
**Next update:** in 15 min or when root cause is identified

CC: @oncall @payments-team
```

---

### Задание 3. Обновление статуса инцидента

Напиши follow-up сообщения для того же инцидента:

**Через 15 минут:** выяснилось, что PostgreSQL-пул подключений исчерпан из-за не закрытых транзакций. Деплой фикса займёт ещё 10 минут.

**Эталон:**
```
🟡 [UPDATE] Root cause identified — deploying fix

**Root cause:** Connection pool exhausted due to unclosed transactions in the
payment handler (introduced in deploy at 14:15). All new requests are queuing.
**Fix:** Patching the transaction lifecycle; deploying now (ETA: ~10 min)
**Next update:** after deploy or in 10 min
```

**После деплоя:** всё работает, 503 прекратились. Нужно сделать post-mortem.

**Эталон:**
```
✅ [RESOLVED] Payment service is back to normal

**Timeline:**
- 14:32 — service started returning 503
- 14:47 — root cause identified (connection pool exhaustion)
- 14:58 — fix deployed, errors stopped

**Impact:** ~1,560 failed payment attempts over 26 minutes
**Next steps:** Post-mortem scheduled for tomorrow 10:00 UTC. Draft: <link>
```

---

### Задание 4. Задать вопрос правильно

Плохой вопрос заставляет отвечающего задавать уточняющие вопросы. Переформулируй:

**Плохо:**
> «Hey, do you have a moment?»

**Почему плохо:** человек должен ответить «yes/no» перед тем, как узнает зачем — два round trip вместо одного.

**Переформулируй следующие вопросы:**

1. «Hey @bob, quick question»
2. «Does anyone know how Redis works?»
3. «I have a problem with the deploy»
4. «Can someone help me?»

**Эталон:**
1. «Hey @bob — quick question about the rate limiter you implemented last month. Is there a way to configure a per-user limit instead of a global one? I checked the README but didn't see it there.»
2. «I'm trying to understand how Redis Streams differ from Pub/Sub for our use case (reliable delivery with consumer groups). Anyone have experience with this or know a good resource?»
3. «Running into an issue with the staging deploy — `kubectl rollout status` hangs after the new pods come up. All pods show as Running. Logs: <paste>. Anyone seen this before?»
4. «Stuck on a goroutine leak — the count keeps growing even after requests finish. Profiled with pprof and see goroutines blocked in `(*http.response).finishRequest`. Anyone know what causes this?»

---

### Задание 5. Уровни срочности — сообщай правильно

| Уровень | Когда | Как начать |
|---------|-------|-----------|
| 🚨 Critical | Prod down / data loss | `🚨 [INCIDENT]` + @oncall |
| 🟡 Warning | Деградация / риск | `⚠️ Heads up:` + детали |
| 📌 FYI | Информация без действий | `FYI:` + ссылка |
| ❓ Question | Нужна помощь / мнение | Конкретный вопрос |
| ✅ Done | Завершение задачи | `Done:` + что сделано |

Напиши сообщения для каждого уровня по одному:

1. Production: API latency выросла до 3 секунд (норма 50ms). Происходит последние 5 минут.
2. Стейджинг: новая версия libpq работает нестабильно, лучше подождать с обновлением.
3. Деплой в staging прошёл успешно.
4. Спрашиваешь команду: нужно ли добавить rate limiting до релиза или после?
5. Прочитал интересную статью про Go memory model.

**Эталон:**
1. `🚨 [INCIDENT] API latency spiked to ~3s (normal: 50ms) — started ~5 min ago CC @oncall`
2. `⚠️ Heads up: libpq v15.3 is showing instability on staging. Recommend holding the upgrade until we investigate. Details in 🧵`
3. `✅ Staging deploy complete — v2.4.1 is live. All health checks passing.`
4. `❓ Quick poll: should we add rate limiting before the release next week or ship without and add it in v2.5? @team`
5. `FYI: good writeup on Go memory model and happens-before guarantees — useful if you're working with atomics: <link>`

---

### Задание 6. Thread etiquette

Прочитай ситуацию и напиши правильный ответ в тред:

**Ситуация:** В канале `#incidents` открыт инцидент про uptime. Коллега в треде спрашивает: *«Does this affect the EU region too or just US?»*

Ты проверил: затронуты оба региона, но EU менее критично (latency выросла, но сервис доступен).

**Напиши ответ в тред:**

**Эталон:**
```
Both regions are affected:
- US: full outage (5xx on all requests)
- EU: degraded performance only (~500ms extra latency, service is up)

Adding this to the main incident message now.
```

---

### Задание 7. Status updates — ежедневные / standup-замена

В async-командах standup заменяют письменным апдейтом. Напиши по шаблону:

```
**Yesterday:** что сделал
**Today:** что планируешь
**Blockers:** что мешает (или None)
```

**Ситуация:** Вчера дебажил медленные запросы к Redis, нашёл проблему (неправильный индекс), написал PR. Сегодня хочешь его задеплоить и начать работу над новым endpoint. Блокеров нет.

**Твой standup:**

**Эталон:**
```
**Yesterday:** Debugged slow Redis queries — found a missing index on the
`user_sessions` key pattern. Fix is in PR #234 (ready for review).
**Today:** Deploy #234 after approval, then start on the `/reports/export` endpoint.
**Blockers:** None
```

---

### Задание 8. Попросить помощь без потери времени

Формат: **Context → Problem → What I've tried → Specific ask**

**Ситуация:** Ты три часа борешься с тем, что `go test -race` находит data race в твоём коде, но только в CI (на M1 Mac не воспроизводится). Race detector указывает на map в пакете `cache`. Ты уже добавил мьютекс на запись, но race всё ещё есть.

**Напиши сообщение в `#go-help`:**

**Эталон:**
```
Hey #go-help — hitting a race condition that only shows up in CI, not locally (M1 Mac).

**Context:** The race detector flags concurrent access to a map in `cache/store.go`.
**What I've tried:** Added a write lock around all map writes — but the race persists.
**Suspicion:** I might be missing a read path that's not locked. The read side uses RLock.

Race output from CI:
```
DATA RACE
Write at 0x... by goroutine 12:
  (*Store).Set()
      cache/store.go:47
Read at 0x... by goroutine 9:
  (*Store).evict()
      cache/store.go:83
```

The `evict()` method reads the map without holding a lock — I think that's the culprit.
Am I right, or is there something else I'm missing?
```

---

### Задание 9. Финальный тренажёр — 5 сообщений за 10 минут

Придумай вымышленный рабочий день. Напиши 5 сообщений для разных ситуаций:
1. Утренний standup update
2. Вопрос коллеге о технической детали
3. FYI о полезном инструменте
4. Сообщение об ошибке в staging
5. Сообщение «PR готов к review»

После — оцени каждое:
- [ ] Весь контекст в одном сообщении?
- [ ] Уровень срочности ясен?
- [ ] Action item (если есть) указан явно?

---

## Полезные фразы

| Ситуация | Фраза |
|----------|-------|
| Скоро буду | «On it» / «Looking into it» |
| Нужно время | «Give me a few minutes to check» |
| Не знаю, перенаправляю | «Not sure — @alice might know» |
| Согласен | «+1» / «Makes sense» / «Agreed» |
| Не согласен (мягко) | «I see it differently — [reason]» |
| Задача выполнена | «Done» / «Wrapped up» / «Shipped» |
| Нужна помощь | «Could use a hand with X» |
| Обновление позже | «Will update when I know more» |
| Напоминание | «Friendly reminder: X is due Y» |
| OOO | «OOO until [date], back on [date]. For urgent: @backup» |

---

## Чекпоинты готовности

- [ ] Сообщение об инциденте пишу за 30 секунд по шаблону
- [ ] Вопросы содержат контекст с первого сообщения
- [ ] Различаю уровни срочности и сигнализирую правильно
- [ ] Standup-апдейт пишу за минуту
- [ ] Не пишу «hey, do you have a moment?» без контекста
