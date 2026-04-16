# 08. Секреты, переменные и окружения

## Цель

Различать **переменные сборки**, **секреты** и **конфигурацию приложения**; понимать маскирование в логах, уровни: dev / staging / production.

---

## Задания

### Задание 1. Классификация

Для каждого пункта укажи: секрет / не секрет / зависит от контекста:

- Строка подключения к БД с паролем.
- Номер HTTP-порта сервера.
- API-ключ к внешнему SaaS.
- Имя базы данных без пароля.

| Значение | Классификация | Пояснение |
|---|---|---|
| `postgres://user:pass@host/db` | **Секрет** | Содержит пароль |
| `8080` (HTTP-порт) | Не секрет | Публичная конфигурация |
| `sk-proj-abc123...` (API-ключ) | **Секрет** | Даёт доступ к платному SaaS |
| `myapp_db` (имя БД без пароля) | Зависит от контекста | В прод — лучше не светить, в dev — ок |

> 💡 Подсказка: Простое правило — секрет всё, что при компрометации даёт злоумышленнику доступ к системе или данным. Сомневаешься — считай секретом.

### Задание 2. Где хранить

Сравни: переменные в GitHub Actions / GitLab CI / Jenkins credentials / HashiCorp Vault (обзор). Когда «достаточно» встроенных секретов CI, а когда нужен Vault?

| Хранилище | Уровень | Плюсы | Когда не хватает |
|---|---|---|---|
| GitHub Secrets | Репо / Org / Environment | Встроен, прост, OIDC | Нет ротации, нет аудита доступа |
| GitLab CI Variables | Проект / Группа | Маскировка, Protected vars | Нет fine-grained lease |
| Jenkins Credentials | Global / Folder | Плагины, RBAC | Требует обслуживания Jenkins |
| HashiCorp Vault | Инфраструктура | Динамические секреты, аудит, ротация | Сложнее настройка и эксплуатация |

Vault нужен, когда: нужна ротация секретов (БД каждые N часов), детальный аудит доступа, dynamic credentials (каждый пайплайн получает уникальный временный пароль).

### Задание 3. Утечки

1. Почему `echo $API_KEY` в логе пайплайна — плохая идея?
2. Что делают **masked variables** и почему маска не абсолютная?

`echo $API_KEY` выводит значение в лог, который: может быть доступен участникам репозитория, хранится в истории CI, может попасть в баг-репорт или скриншот. Даже при маскировании CI-системой вывод `echo` тривиально обходится разбивкой значения на части.

Masked variables работают по принципу строковой замены: CI ищет точное значение секрета в логе и заменяет на `***`. Обход: разбить секрет (`echo ${API_KEY:0:5}; echo ${API_KEY:5}`) — каждая часть не равна полному значению.

> 💡 Подсказка: Никогда не используй `set -x` (shell debug) в скриптах, работающих с секретами — он выводит все переменные и команды в stderr.

### Задание 4. Секреты в git

1. Почему нельзя коммитить `.env` с прод-паролями?
2. Что такое **git-secrets**, pre-commit hook, сканирование репозитория на ключи?

`.env` с паролями в git — фатальная ошибка: история git неизменна, даже `git rm` не удаляет коммит из истории. Утечка означает ротацию всех скомпрометированных секретов.

**Необходимые строки в `.gitignore`:**

```gitignore
# Переменные окружения — никогда не в git
.env
.env.local
.env.*.local
.env.production
.env.staging

# Секреты и сертификаты
*.pem
*.key
secrets/
credentials.json
service-account.json
```

**Установка git-secrets (AWS):**

```bash
# macOS
brew install git-secrets

# Linux
git clone https://github.com/awslabs/git-secrets.git
cd git-secrets && make install

# Добавить AWS-паттерны и хук в репозиторий
git secrets --install
git secrets --register-aws
```

**Альтернатива — gitleaks (более современный инструмент):**

```bash
# Сканирование всей истории репозитория
gitleaks detect --source . --verbose

# В GitHub Actions
- name: Scan for secrets
  uses: gitleaks/gitleaks-action@v2
  env:
    GITHUB_TOKEN: ${{ secrets.GITHUB_TOKEN }}
```

> 💡 Подсказка: Если секрет уже попал в git-историю — недостаточно его удалить. Нужно: немедленно ротировать скомпрометированный секрет, затем очистить историю (`git filter-repo`) и уведомить команду.

### Задание 5. Окружения

Опиши схему: один репозиторий → образ с **одинаковым** билдом → разные **конфиги** для staging/prod.

```
git push tag v1.2.0
       │
       ▼
  [CI: build]
  docker build → image:v1.2.0   # один образ для всех сред
       │
       ├─► deploy staging: image:v1.2.0 + env vars (staging secrets)
       │
       └─► deploy prod:    image:v1.2.0 + env vars (prod secrets)
                                           ↑
                              ConfigMap / Secrets / Vault lease
```

Одинаковый образ гарантирует: то, что протестировано на staging, точно то же самое приходит на прод. Конфигурация (строки подключения, feature flags) инжектируется через переменные окружения или монтируемые файлы в runtime.

**GitHub Actions Environments (с approval для прода):**

```yaml
jobs:
  deploy-prod:
    environment:
      name: production
      url: https://myapp.example.com
    steps:
      - name: Deploy
        env:
          DATABASE_URL: ${{ secrets.PROD_DATABASE_URL }}
          API_KEY: ${{ secrets.PROD_API_KEY }}
        run: ./scripts/deploy.sh
```

В настройках Environment `production` можно включить `Required reviewers` — деплой потребует подтверждения от указанных людей.

### Задание 6. Практика

Создай в CI секрет `DEMO_TOKEN` (фиктивное значение), используй в шаге как переменную окружения, убедись, что значение **не** светится в логе.

**GitHub Actions — использование секрета:**

```yaml
jobs:
  demo:
    runs-on: ubuntu-latest
    steps:
      - name: Use secret
        env:
          TOKEN: ${{ secrets.DEMO_TOKEN }}
        run: |
          echo "Token length: ${#TOKEN}"   # выводим длину, не значение
          curl -H "Authorization: Bearer $TOKEN" https://api.example.com/ping
```

В логе появится `Token length: 32` вместо значения. Если попытаться вывести `echo $TOKEN` — GitHub Actions заменит его на `***`.

---

## Полезные ссылки

- [GitHub Actions — Encrypted secrets](https://docs.github.com/en/actions/security-for-github-actions/security-guides/using-secrets-in-github-actions)
- [GitHub Actions — Environments (с approval)](https://docs.github.com/en/actions/managing-workflow-runs-and-deployments/managing-deployments/managing-environments-for-deployment)
- [gitleaks — сканер секретов в git](https://github.com/gitleaks/gitleaks)
- [HashiCorp Vault — Dynamic Secrets](https://developer.hashicorp.com/vault/tutorials/db-credentials/database-secrets)
- [The Twelve-Factor App — Config](https://12factor.net/config)

---

## Чекпоинты готовности

- [ ] Не кладу секреты в репозиторий и знаю базовые инструменты защиты
- [ ] Различаю build-time и runtime конфигурацию
- [ ] Понимаю ограничения маскирования в логах
