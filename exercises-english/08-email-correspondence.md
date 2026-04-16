# 08. Technical Email & Correspondence

## Цель
Писать технические письма и переписку: запросы к вендорам, сообщения об инцидентах клиентам, follow-up после встречи, отчёты о статусе — без ошибок вежливости и с нужным уровнем формальности.

---

## Уровни формальности

```
Внутренняя переписка      Внешняя переписка        Официальная переписка
(Slack/internal email)    (вендоры, партнёры)      (support, legal, SLA)

Hi John,                  Hi / Hello John,          Dear Mr. Smith,
...                       ...                        ...
Cheers / Thanks           Best regards              Sincerely / Yours faithfully
```

**Ориентир:** в IT большинство переписки — полуформальная. «Hi» вместо «Dear», «Thanks» вместо «Sincerely».

---

## Структура технического письма

```
Subject: [ACTION NEEDED] / [FYI] / [URGENT] <краткая суть>

Greeting

Context (1–2 предложения — зачем пишешь)

Body (суть — факты, вопросы, запросы)

Action items (кто, что, к какому сроку)

Closing (что будет дальше)

Sign-off
```

---

## Задания

### Задание 1. Subject lines — первое что читают

Напиши subject для каждой ситуации:

1. Просишь вендора продлить trial-период
2. Уведомляешь клиента о плановом maintenance в воскресенье
3. Нужен ответ от коллеги до конца пятницы по контракту
4. Отправляешь post-mortem после инцидента
5. Запрашиваешь доступ к production логам для диагностики

**Эталон:**
1. `Request: Trial Extension for [Product Name]`
2. `[Scheduled Maintenance] Service downtime Sunday April 20, 02:00–04:00 UTC`
3. `[ACTION NEEDED by Friday] Contract renewal — pending your approval`
4. `Post-mortem: Payment service outage April 16, 14:32–14:58 UTC`
5. `Access request: production logs for incident #445 investigation`

---

### Задание 2. Письмо вендору — баг в production

**Ситуация:** Ты используешь платный сервис для обработки платежей (вымышленный — «PayGate»). Обнаружил, что их SDK v2.3.0 иногда возвращает пустой `transaction_id` при успешном платеже, что ломает вашу логику сверки. Нужно попросить поддержку исправить это или дать workaround.

Напиши письмо в support:

**Эталон:**
```
Subject: Bug report: empty transaction_id on successful payment (SDK v2.3.0)

Hi PayGate Support Team,

We are experiencing an issue with the PayGate Go SDK v2.3.0 in our production
environment. Occasionally, a successful payment response returns an empty
`transaction_id` field, which breaks our reconciliation logic.

**Details:**
- SDK version: go-paygate v2.3.0
- Environment: Production
- Frequency: ~0.3% of successful transactions
- First observed: April 14, 2026 at 11:20 UTC

**Steps to reproduce:**
We have not been able to reproduce this deterministically, but the issue
appears most often under concurrent load (> 50 requests/sec).

**Impact:**
Affected transactions cannot be reconciled, requiring manual review.
Approximately 15–20 transactions per day are affected.

**Request:**
1. Could you confirm whether this is a known issue in v2.3.0?
2. Is there a patched version or a workaround we can apply in the meantime?
3. If you need additional logs or request IDs, I can share them — please let
   me know what format is most useful.

We are attaching a sample response that shows the empty field (PII redacted).

Thank you for your help.

Best regards,
Kirill Ivanov
Senior Engineer, Acme Corp
kirill@acme.com
```

---

### Задание 3. Уведомление клиентов о maintenance

**Ситуация:** Плановое обслуживание — замена дисков на основной БД. Окно: воскресенье 20 апреля, 02:00–04:00 UTC. Сервис будет недоступен. Все данные сохранятся.

Напиши уведомление для клиентов:

**Эталон:**
```
Subject: [Scheduled Maintenance] Service downtime — Sunday April 20, 02:00–04:00 UTC

Dear [Customer Name],

We are writing to inform you of a scheduled maintenance window that will
affect service availability.

**What:** Database storage upgrade (disk replacement)
**When:** Sunday, April 20, 2026, 02:00–04:00 UTC (2 hours)
**Impact:** The service will be unavailable during this window.
All data will be preserved and no action is required on your part.

**What you should do:**
Please plan accordingly and avoid scheduling automated jobs or
critical operations during this window.

We will notify you immediately if the maintenance completes early
or if the window needs to be extended.

If you have any questions, please reply to this email or contact us
at support@acme.com.

Thank you for your patience.

Best regards,
The Acme Engineering Team
```

---

### Задание 4. Post-mortem email

После инцидента из Задания 3 (06-slack-chat.md) нужно отправить post-mortem клиентам. Напиши письмо:

**Данные:**
- Инцидент: сервис платежей был недоступен 26 минут
- Причина: истощение пула соединений из-за незакрытых транзакций
- Затронуто: ~1560 платёжных попыток
- Исправлено: патч задеплоен

**Эталон:**
```
Subject: Post-mortem: Payment service outage — April 16, 14:32–14:58 UTC

Dear [Customer Name],

We want to provide a full account of the payment service outage that occurred
on April 16, 2026 and the steps we have taken to prevent recurrence.

**Summary**
The payment service was unavailable for 26 minutes (14:32–14:58 UTC).
Approximately 1,560 payment attempts failed during this period.
No payment data was lost or corrupted.

**Root cause**
A deploy at 14:15 UTC introduced a bug in the payment handler that caused
database transactions to remain open after the request completed. This
gradually exhausted the database connection pool, causing all new payment
requests to fail with a 503 error.

**Timeline**
- 14:15 — Deploy with the faulty transaction handling
- 14:32 — First 503 errors observed; on-call alert triggered
- 14:47 — Root cause identified
- 14:58 — Patch deployed; service restored

**Remediation**
The faulty code has been patched and deployed. We have added:
1. An automated test that detects unclosed transactions in CI
2. A connection pool saturation alert (triggers at 80% utilization)
3. A review of all database transaction handling across the codebase

**What this means for you**
Any payment attempted between 14:32 and 14:58 UTC will have received an
error response. If your system retried automatically, the payment likely
succeeded after 14:58. We recommend checking your payment logs for that
period and reaching out to us if you identify any discrepancies.

We sincerely apologize for the disruption. Please reply to this email
or contact support@acme.com if you have any questions.

Regards,
The Acme Engineering Team
```

---

### Задание 5. Follow-up после встречи

**Ситуация:** После технической встречи с партнёром (обсуждали интеграцию через webhooks). Договорились: они пришлют спецификацию событий до среды, ты к пятнице сделаешь PoC, следующая встреча — через 2 недели.

Напиши follow-up email:

**Эталон:**
```
Subject: Follow-up: Webhook integration meeting — April 16

Hi [Name],

Thanks for the productive call today. Here's a summary of what we discussed
and the next steps we agreed on.

**Summary**
We aligned on using webhooks for real-time event delivery from your platform
to ours. The integration will use HMAC-SHA256 signature verification
and support retry logic with exponential backoff.

**Action items**

| Who | What | By |
|-----|------|----|
| Your team | Send event schema and payload examples | Wednesday, April 19 |
| Kirill (Acme) | Build a PoC webhook receiver | Friday, April 21 |

**Next meeting**
Tentatively scheduled for **Wednesday, April 30**. I'll send a calendar invite
once I confirm availability on our end.

Let me know if I missed anything or if the action items look different on
your side.

Best,
Kirill
```

---

### Задание 6. Запрос доступа / разрешения

**Ситуация:** Тебе нужен read-only доступ к production CloudWatch logs для расследования медленных запросов. Пишешь security-команде.

Напиши запрос:

**Эталон:**
```
Subject: Access request: read-only CloudWatch logs (production) — incident #445

Hi Security Team,

I'm requesting temporary read-only access to production CloudWatch logs
for incident investigation.

**Justification:**
We are investigating intermittent latency spikes (> 3s) on the payment API
that occur under load. The issue is not reproducible in staging.
Production log access is needed to correlate slow requests with DB query times.

**Scope:**
- Log group: `/ecs/payment-service`
- Access level: Read-only
- Duration: 7 days (April 16–23, 2026)

**Requester:** Kirill Ivanov, Senior Engineer (payments team)
**Manager approval:** @alice (CC'd)
**Incident ticket:** INC-445

Please let me know if you need any additional information.

Thank you,
Kirill
```

---

### Задание 7. Отказ / «нет» без конфликта

**Ситуация:** Менеджер просит тебя взять ещё одну задачу на этой неделе, когда ты уже полностью загружен критическим дедлайном. Напиши ответ.

**Эталон:**
```
Hi [Name],

Thanks for thinking of me for this. I want to be upfront: my plate is full
this week with the payment refactor (#445), which is blocking the April 21
release.

If I take on X as well, I'm likely to miss the release deadline or ship
something untested — neither is a good outcome.

A couple of options:
1. I pick up X next week once the release is out.
2. Someone else takes X now, and I can provide context / review.

Happy to discuss priorities if the timeline for X is more critical than I
realize. What would work best for you?

Thanks,
Kirill
```

---

### Задание 8. Эскалация

**Ситуация:** Ты уже дважды писал вендору о критическом баге, прошло 5 дней, ответа нет. Нужно эскалировать — написать снова, но с более явным давлением и указанием последствий.

**Эталон:**
```
Subject: [ESCALATION] Bug report: empty transaction_id — no response after 5 days

Hi [Vendor Support / Account Manager],

I am following up on my bug report submitted on April 11 (ticket #9821)
regarding empty `transaction_id` values in successful payment responses.

Despite two follow-up messages, we have not received a response or
acknowledgement in 5 business days. This issue is actively impacting
our production environment, requiring manual intervention for ~15–20
transactions daily.

If we do not receive an update or workaround by **EOD April 18**, we will
need to evaluate alternative solutions, including rolling back to SDK v2.2.1
and reassessing our vendor relationship.

I understand support queues can be busy, but this is a production-impacting
bug with a clear workaround path (return a non-empty transaction_id).
A brief acknowledgement and ETA for a fix would be sufficient for now.

Please escalate internally if needed.

Best regards,
Kirill Ivanov
kirill@acme.com | +7 999 000 00 00
```

---

### Задание 9. Ответ на чужое письмо

Прочитай письмо и напиши ответ:

**Входящее письмо:**
> *Subject: Question: rate limiting on your API*
>
> *Hi,*
>
> *We're integrating with your API and noticed we're hitting 429 errors during our import jobs. Could you clarify what the rate limits are and whether there's a way to get a higher limit for batch operations?*
>
> *Thanks,*
> *Alex*

**Напиши ответ:**

**Эталон:**
```
Subject: Re: Question: rate limiting on your API

Hi Alex,

Thanks for reaching out.

Our current rate limits are:
- Standard tier: 100 requests/minute per API key
- Batch endpoints (/import, /export): 10 requests/minute

For bulk import jobs, we recommend:
1. Adding a delay between requests (e.g., 1 request per 600ms)
2. Using our batch endpoint POST /v1/import/bulk, which accepts up to
   500 records per request and counts as a single API call

If these limits don't fit your use case, we offer a higher-tier plan with
1,000 requests/minute. I can connect you with our sales team if that's
of interest.

Let me know if you have any other questions.

Best,
Kirill
Developer Relations, Acme Corp
```

---

### Задание 10. Тренировка — напиши 3 письма за 20 минут

Придумай вымышленный сценарий (например, ты Lead Engineer в стартапе). Напиши:

1. Уведомление команды о смене архитектурного решения
2. Запрос к партнёру на техническую интеграцию
3. Status update менеджеру о ходе квартального проекта

После — оцени каждое письмо:
- [ ] Subject информативен
- [ ] Context объясняет зачем пишешь
- [ ] Action items конкретны (кто, что, когда)
- [ ] Тон соответствует аудитории

---

## Полезные фразы

### Открыть письмо
| Ситуация | Фраза |
|----------|-------|
| Нейтрально | «I'm writing to...» |
| Follow-up | «Following up on our conversation / meeting...» |
| Напоминание | «Just a quick reminder about...» |
| В ответ | «Thank you for reaching out about...» |

### Action items
| | |
|-|-|
| Просишь что-то сделать | «Could you please [do X] by [date]?» |
| Обещаешь сделать | «I will [do X] by [date].» |
| Нужен ответ | «Please let me know by [date] whether...» |
| Дедлайн мягкий | «Whenever you get a chance...» |

### Закрыть письмо
| Формальность | Фраза |
|-------------|-------|
| Профессиональное | «Best regards» / «Kind regards» |
| Нейтральное | «Best» / «Thanks» |
| Команда | «Cheers» / «Talk soon» |
| Ожидаешь ответа | «Looking forward to your response.» |

---

## Полезные ссылки

- [Grammarly Business Writing Guide](https://www.grammarly.com/business/learn/professional-email/)
- [Hemingway App — проверка читаемости](https://hemingwayapp.com/)
- [Write the Docs — Technical writing resources](https://www.writethedocs.org/)

---

## Чекпоинты готовности

- [ ] Пишу subject line правильно с первого раза
- [ ] Знаю разницу в тоне: внутренние vs внешние письма
- [ ] Умею написать post-mortem email
- [ ] Могу написать эскалацию без агрессии
- [ ] Action items в письме всегда конкретные: кто / что / когда
