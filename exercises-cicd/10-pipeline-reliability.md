# 10. Надёжность пайплайна: флейки, уведомления, наблюдаемость

## Цель

Уметь **диагностировать** падения CI, снижать **флакинг** тестов, настраивать уведомления и понимать, какие метрики конвейера смотрят в зрелых командах.

---

## Задания

### Задание 1. Разбор красной сборки

Возьми реальный или вымышленный лог упавшего job'а. По шагам: как отличить падение **теста** от падения **инфраструктуры** (OOM, таймаут сети, недоступный registry)?

Признаки падения **теста** (логика):
```
--- FAIL: TestUserService_Create (0.12s)
    service_test.go:45: expected status 201, got 400
FAIL    github.com/myorg/app/internal/service
```

Признаки **инфраструктурного** падения:
```
Error response from daemon: pull access denied for myregistry.io/app
# или
dial tcp: lookup myregistry.io: no such host
# или
signal: killed  (OOM — процесс убит ядром)
# или
context deadline exceeded (таймаут при обращении к внешнему сервису)
```

Алгоритм диагностики:
1. Открой лог падения шага, найди строку с `Error` / `FAIL` / `exit code`
2. Если ошибка связана с сетью/docker/registry — вероятно инфраструктура
3. Если ошибка в тесте с чётким assertion — баг в коде или тест
4. Перезапусти job вручную (`Re-run failed jobs`) — если прошёл с первой попытки, флейк или инфра

### Задание 2. Flaky tests

1. Что такое **флейки** и почему они опаснее явно красных тестов?
2. Три типичные причины флаков в интеграционных тестах.

Флейки (flaky tests) — тесты, которые иногда проходят, иногда падают на одном и том же коде. Они опаснее явно красных: команда приучается перезапускать пайплайн вместо исправления, теряя доверие к CI. Настоящие регрессии маскируются привычкой «retry и будет зелёным».

Типичные причины флаков в интеграционных тестах:
1. **Race condition** — тест не ждёт готовности сервиса (`time.Sleep` вместо `health check` поллинга)
2. **Зависимость от порядка** — один тест оставляет данные в БД, которые ломают следующий (нет изоляции через транзакции или truncate)
3. **Таймауты под нагрузкой** — на загруженном раннере запрос занимает больше жёстко заданного таймаута

> 💡 Подсказка: Отличный инструмент для выявления флаков — запустить тест много раз подряд: `go test -count=10 ./...`. Флейк проявится за несколько итераций.

### Задание 3. Повторы в CI

Когда уместно `retry` на уровне шага (например, `docker pull`), а когда повтор теста **маскирует** баг?

**Retry для нестабильных инфраструктурных операций (GitHub Actions):**

```yaml
- name: Pull Docker image (with retry)
  uses: nick-fields/retry@v3
  with:
    timeout_minutes: 5
    max_attempts: 3
    retry_wait_seconds: 10
    command: docker pull ${{ env.IMAGE }}

- name: Deploy to staging
  continue-on-error: false   # падение деплоя не игнорируем
  run: ./scripts/deploy.sh
```

`continue-on-error: true` — шаг может упасть, но job продолжится (только для информативных шагов, например, уведомление в Slack при отключённом токене).

Retry **уместен**: `docker pull` (сетевые сбои), `curl` к внешнему API, `kubectl apply` (временная недоступность API server).

Retry **маскирует** баг: тест, который падает из-за race condition — нужно починить, не ретраить.

### Задание 4. Уведомления

Настрой уведомление о статусе пайплайна: Slack, email или комментарий в PR (в зависимости от платформы). Или опиши по документации, как бы это сделал.

**Уведомление в Slack при падении в GitHub Actions:**

```yaml
jobs:
  notify:
    name: Notify on failure
    runs-on: ubuntu-latest
    needs: [lint, test, build]
    if: failure()             # запускается только при падении предыдущих job'ов

    steps:
      - name: Send Slack notification
        uses: slackapi/slack-github-action@v1
        with:
          channel-id: "C0123456789"   # ID канала #ci-alerts
          payload: |
            {
              "text": ":red_circle: Pipeline failed on `${{ github.ref_name }}`",
              "attachments": [{
                "color": "danger",
                "fields": [
                  {"title": "Repository", "value": "${{ github.repository }}", "short": true},
                  {"title": "Commit", "value": "${{ github.sha }}", "short": true},
                  {"title": "Author", "value": "${{ github.actor }}", "short": true},
                  {"title": "Run URL", "value": "${{ github.server_url }}/${{ github.repository }}/actions/runs/${{ github.run_id }}", "short": false}
                ]
              }]
            }
        env:
          SLACK_BOT_TOKEN: ${{ secrets.SLACK_BOT_TOKEN }}
```

> 💡 Подсказка: `if: failure()` в секции `needs` требует указания зависимых job'ов — иначе notify запустится независимо. Комбинация `needs: [test] && if: failure()` — уведомление только если test упал.

### Задание 5. Время пайплайна

1. Какие метрики полезны: **lead time** от коммита до merge, **duration** пайплайна, **MTTR** при инциденте?
2. Где в GitHub/GitLab смотреть статистику workflow?

**Ключевые метрики конвейера:**

| Метрика | Что измеряет | Хорошее значение | Как улучшить |
|---|---|---|---|
| **Lead Time** | Время от коммита до деплоя на прод | < 1 дня (elite) | Меньше ревью-очередей, автоматизация |
| **Deployment Frequency** | Как часто деплоим | Несколько раз в день (elite) | Trunk-based dev, feature flags |
| **Pipeline Duration** | Время прогона CI | < 10 мин желательно | Параллелизм, кэш, шардинг |
| **MTTR** (Mean Time to Recovery) | Среднее время восстановления после инцидента | < 1 часа | Быстрый откат, on-call процесс |
| **Change Failure Rate** | % деплоев, вызвавших инцидент | < 15% | Тесты, canary, мониторинг |

Источник метрик (DORA): [dora.dev](https://dora.dev/research/).

В GitHub: `Actions → Insights` — время выполнения workflow по дням, успешность. В GitLab: `CI/CD → Analytics → Pipeline analytics`.

### Задание 6. Self-hosted runners

Плюсы и минусы **своих** runner'ов (GitHub, GitLab) vs облачных: безопасность, кэш Docker, обслуживание.

| Критерий | Self-hosted | Managed (GitHub-hosted) |
|---|---|---|
| Стоимость | Своя инфра, 0 минут CI | Платишь за минуты (private repo) |
| Docker layer cache | Сохраняется между прогонами | Сбрасывается каждый раз |
| Безопасность | Код и секреты на твоих машинах | Изолированные VM, сбрасываются |
| Обслуживание | Обновление, патчи, мониторинг | Нет |
| Форк-уязвимость | Риск: PR из форка может запустить код на раннере | Меньше риск (изолированная VM) |

> 💡 Подсказка: Для публичных репозиториев **не рекомендуется** использовать self-hosted runners — PR из форка может запустить произвольный код на твоей машине. GitHub-hosted runners запускаются в чистой изолированной VM для каждого job'а.

### Задание 7. Документация

Добавь в README репозитория раздел **«CI»**: как запускать локально те же команды, что в пайплайне (`make ci` или список команд). Зачем это новому разработчику?

**Пример секции CI в README:**

```markdown
## CI/CD

Пайплайн запускается автоматически при каждом push и pull_request в `main`.

### Запуск CI локально

Те же команды, что выполняет CI:

\```bash
# Линтер
golangci-lint run ./...

# Тесты с гонками
go test -race -count=1 ./...

# Интеграционные тесты (требует запущенного Docker)
docker compose -f docker-compose.test.yml up -d
go test -tags=integration -count=1 ./...
docker compose -f docker-compose.test.yml down

# Или всё сразу:
make ci
\```
```

Новый разработчик может воспроизвести падение CI локально без ожидания прогона — это ускоряет отладку и снижает время на «подождать результат CI».

---

## Полезные ссылки

- [DORA — DevOps Research & Assessment метрики](https://dora.dev/research/)
- [GitHub Actions — Re-run failed jobs](https://docs.github.com/en/actions/managing-workflow-runs-and-deployments/managing-workflow-runs/re-running-workflows-and-jobs)
- [slackapi/slack-github-action](https://github.com/slackapi/slack-github-action)
- [nick-fields/retry action](https://github.com/nick-fields/retry)
- [GitHub Actions — Self-hosted runners security](https://docs.github.com/en/actions/security-for-github-actions/security-guides/security-hardening-for-github-actions#hardening-for-self-hosted-runners)

---

## Чекпоинты готовности

- [ ] Умею читать лог и локализовать шаг с ошибкой
- [ ] Объясняю флейки и не злоупотребляю retry
- [ ] Понимаю компромисс self-hosted vs managed runners
- [ ] Документировал локальный повтор CI-команд
