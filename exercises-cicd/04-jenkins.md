# 04. Jenkins

## Цель

Понимать архитектуру **Jenkins** (controller + agents), **Pipeline as Code** (`Jenkinsfile`), отличия **Declarative** и **Scripted** pipeline, роль плагинов и типичный поток: SCM → сборка → тесты → публикация.

---

## Задания

### Задание 1. Компоненты

1. Что делает **controller** (раньше «master»), что — **agent** / **executor**?
2. Зачем несколько агентов с разными метками (`labels`) — пример из практики (Linux vs Windows, GPU, Docker).

Controller — управляющий узел: хранит конфигурацию, планирует job'ы, хранит артефакты и историю сборок. Сам controller не выполняет сборку в production-установках из соображений безопасности.

Agent (node) — рабочий узел, где реально выполняются шаги pipeline. Labels позволяют направить job на нужный агент: `agent { label 'docker' }` отправит сборку только на агенты с установленным Docker.

Пример: `agent { label 'linux && amd64' }` — сборка только на Linux x86-64; `agent { label 'gpu' }` — для ML-задач с CUDA.

### Задание 2. Установка (обзор)

Выбери один вариант для эксперимента (не обязательно все):

- Официальный Docker-образ Jenkins LTS.
- Пакет в Linux (из репозитория проекта).
- Облачный managed Jenkins (если есть доступ).

**Быстрый старт с Docker:**

```bash
docker run -d \
  --name jenkins \
  -p 8080:8080 -p 50000:50000 \
  -v jenkins_home:/var/jenkins_home \
  jenkins/jenkins:lts-jdk21
```

Запиши: версия LTS, URL веб-UI (`http://localhost:8080`), как создал первого admin-пользователя (пароль в `/var/jenkins_home/secrets/initialAdminPassword`).

> 💡 Подсказка: Порт `50000` — для входящих подключений агентов (JNLP-протокол). Если агент не нужен, его можно не публиковать.

### Задание 3. Плагины

1. Какие плагины чаще всего ставят для: Git, Pipeline, credentials, Docker agent?
2. Почему «слишком много плагинов» — риск для стабильности?

Типовой набор плагинов:

| Назначение | Плагин |
|---|---|
| SCM | `git` |
| Pipeline as Code | `workflow-aggregator` (включает Blue Ocean) |
| Credentials | `credentials-binding` |
| Docker-агент | `docker-workflow` |
| Уведомления Slack | `slack` |

Риск избыточных плагинов: каждый плагин добавляет зависимости и обновляется независимо. Конфликт версий плагинов — частая причина падения Jenkins после обновления.

### Задание 4. Declarative Pipeline

Создай **Multibranch Pipeline** или обычный Pipeline job из репозитория с `Jenkinsfile` в корне.

**Минимальный Declarative Jenkinsfile для Go-проекта:**

```groovy
pipeline {
    agent {
        docker {
            image 'golang:1.22-alpine'
            args '-u root'
        }
    }

    environment {
        CGO_ENABLED = '0'
        GOFLAGS     = '-mod=readonly'
    }

    stages {
        stage('Checkout') {
            steps {
                checkout scm
            }
        }

        stage('Lint') {
            steps {
                sh 'go vet ./...'
            }
        }

        stage('Test') {
            steps {
                sh 'go test -race -count=1 ./...'
            }
        }

        stage('Build') {
            steps {
                sh 'go build -o dist/app ./cmd/server'
                archiveArtifacts artifacts: 'dist/app', fingerprint: true
            }
        }
    }

    post {
        failure {
            echo "Pipeline failed on branch ${env.BRANCH_NAME}. Check the logs above."
        }
        always {
            cleanWs()
        }
    }
}
```

> 💡 Подсказка: `checkout scm` — стандартный способ клонирования в Declarative pipeline. Он автоматически использует URL репозитория из настроек job'а.

### Задание 5. Credentials

1. Где в Jenkins хранятся **credentials** (типы: username/password, secret text, SSH key)?
2. Как безопасно передать секрет в шаг pipeline (binding, `withCredentials`, не логировать значение)?

Credentials хранятся в Jenkins Credential Store: `Manage Jenkins → Credentials`. Типы:
- `Username with password` — логин/пароль (например, для Docker registry)
- `Secret text` — API-ключи, токены
- `SSH Username with private key` — ключ для доступа к серверам

**Пример `withCredentials` для Docker push:**

```groovy
stage('Push Docker Image') {
    steps {
        withCredentials([usernamePassword(
            credentialsId: 'dockerhub-creds',
            usernameVariable: 'DOCKER_USER',
            passwordVariable: 'DOCKER_PASS'
        )]) {
            sh '''
                echo "$DOCKER_PASS" | docker login -u "$DOCKER_USER" --password-stdin
                docker push myorg/myapp:${GIT_COMMIT}
            '''
        }
    }
}
```

> 💡 Подсказка: Jenkins автоматически маскирует значения переменных из `withCredentials` в логах, заменяя их на `****`. Никогда не используй `echo $DOCKER_PASS` — даже с маскировкой это плохая практика.

### Задание 6. Отличия от GitHub Actions

**Сравнение Jenkins и GitHub Actions:**

| Критерий | Jenkins | GitHub Actions |
|---|---|---|
| Конфигурация | `Jenkinsfile` (Groovy) в репо + UI | `.github/workflows/*.yml` только в репо |
| Self-hosted runners | Нативно, давно | Поддерживается, проще настройка |
| Экосистема | 1800+ плагинов, зрелая | Marketplace actions, быстро растёт |
| Обслуживание | Требует своей инфраструктуры | Managed (GitHub берёт на себя) |
| OIDC / cloud auth | Через плагины | Нативно (AWS, GCP, Azure) |
| Стоимость | Бесплатно (self-hosted), платно (инфра) | Бесплатно для публичных репо |

### Задание 7. (Опционально) Jenkins в Docker

Подними Jenkins в Docker, смонтируй `jenkins_home` в volume. Объясни, зачем персистентный volume для данных Jenkins.

Volume `jenkins_home` хранит: конфигурацию job'ов, credential store, историю сборок, установленные плагины. Без volume при перезапуске контейнера всё это теряется. Для production используют PVC (Kubernetes) или named volume с регулярным бэкапом.

---

## Полезные ссылки

- [Jenkins — Pipeline Syntax](https://www.jenkins.io/doc/book/pipeline/syntax/)
- [Jenkins — Using credentials](https://www.jenkins.io/doc/book/using/using-credentials/)
- [Jenkins — Docker Pipeline plugin](https://plugins.jenkins.io/docker-workflow/)
- [Jenkins LTS Changelog](https://www.jenkins.io/changelog-stable/)
- [Jenkins vs GitHub Actions — сравнение подходов](https://docs.github.com/en/actions/migrating-to-github-actions/manually-migrating-to-github-actions/migrating-from-jenkins-to-github-actions)

---

## Чекпоинты готовности

- [ ] Объясняю controller vs agent и зачем labels
- [ ] Есть рабочий минимальный `Jenkinsfile` с стадиями
- [ ] Знаю, где в UI смотреть логи шага и артефакты
- [ ] Понимаю, как подключать credentials без утечки в лог
