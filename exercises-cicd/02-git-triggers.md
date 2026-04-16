# 02. Git, ветки и триггеры пайплайна

## Цель

Понимать, **когда** запускается CI: push, pull request, тег, расписание; как ветвление влияет на политику сборок и релизов.

---

## Задания

### Задание 1. События

Для типичного SaaS-проекта перечисли события Git, которые могут запускать пайплайн (например: `push` в `main`, `pull_request` из форка, создание тега `v*`).

**Пример секции `on:` в GitHub Actions с полным набором триггеров:**

```yaml
on:
  push:
    branches:
      - main
      - "release/**"
    tags:
      - "v*.*.*"
  pull_request:
    branches:
      - main
    types: [opened, synchronize, reopened]
  schedule:
    - cron: "0 3 * * 1-5"   # каждый будний день в 03:00 UTC
  workflow_dispatch:          # ручной запуск из UI
```

**Таблица: событие → что запускается:**

| Событие Git | Типичный workflow | Цель |
|---|---|---|
| `push` в `main` | `ci.yml` (lint + test + build) | Проверка после мержа |
| `pull_request` | `ci.yml` (lint + test) | Проверка до мержа |
| `push` тега `v*` | `release.yml` (build + publish) | Публикация релиза |
| `schedule` (cron) | `nightly.yml` (e2e, security scan) | Длинные проверки ночью |
| `workflow_dispatch` | любой | Ручной деплой на staging |

> 💡 Подсказка: Фильтр `types: [opened, synchronize, reopened]` для `pull_request` гарантирует запуск CI при каждом новом коммите в PR, а не только при его открытии.

### Задание 2. Защищённые ветки

Что такое **branch protection** (в GitHub/GitLab): какие проверки часто делают обязательными до мержа?

**Типичные правила защиты ветки `main` в GitHub:**

- **Require status checks to pass** — CI должен быть зелёным (указываются конкретные job'ы: `lint`, `test`)
- **Require pull request reviews** — минимум 1–2 аппрувала от ревьюеров
- **Dismiss stale reviews** — новый коммит сбрасывает старые аппрувалы
- **Require branches to be up to date** — PR должен быть актуализирован относительно `main` перед мержем
- **Restrict pushes** — только через PR, прямой `git push main` запрещён

> 💡 Подсказка: В GitHub правила задаются через `Settings → Branches → Branch protection rules`. В GitLab аналог — `Settings → Repository → Protected branches`.

### Задание 3. Теги и релизы

1. Зачем ставить **semver**-теги (`v1.2.0`)?
2. Как тег может триггерить отдельный «релизный» workflow (сборка бинарника, публикация в registry)?

Semver-тег служит неизменяемой точкой в истории: именно на него ссылается changelog, именно этот коммит упакован в Docker-образ с тегом `:v1.2.0`. Это позволяет воспроизводить любую версию без угадывания коммита.

**Пример релизного workflow, запускаемого тегом:**

```yaml
on:
  push:
    tags:
      - "v*.*.*"

jobs:
  release:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-go@v5
        with:
          go-version: "1.22"
      - name: Build binary
        run: |
          GOOS=linux GOARCH=amd64 go build -ldflags="-X main.version=${{ github.ref_name }}" \
            -o dist/app-linux-amd64 ./cmd/server
      - name: Create GitHub Release
        uses: softprops/action-gh-release@v2
        with:
          files: dist/app-linux-amd64
```

> 💡 Подсказка: `github.ref_name` содержит имя тега (например, `v1.2.0`). Через `-ldflags` можно вшить версию прямо в бинарник.

### Задание 4. Monorepo vs polyrepo (обзор)

Как в monorepo часто решают, какие сервисы пересобирать при изменении пути? (Достаточно общей идеи: path filters / affected.)

В GitHub Actions для monorepo используют `paths` фильтры в триггере:

```yaml
on:
  push:
    paths:
      - "services/auth/**"
      - "shared/pkg/**"
```

Таким образом workflow `auth-service.yml` запускается только при изменении файлов в `services/auth/` или общих пакетах. Для более сложных случаев (Nx, Turborepo, Bazel) используют специализированные инструменты «affected» — они вычисляют граф зависимостей и запускают только то, что реально изменилось.

### Задание 5. Практика

1. Создай тестовую ветку `feature/ci-lab`, сделай коммит, открой PR/MR в свой репозиторий (или опиши шаги, если репо локальное).
2. Зафиксируй, какие проверки ты ожидаешь увидеть в интерфейсе CI до мержа.

```bash
git checkout -b feature/ci-lab
echo "# CI Lab" >> NOTES.md
git add NOTES.md
git commit -m "chore: add ci lab notes"
git push -u origin feature/ci-lab
# Затем открыть PR через GitHub UI или gh pr create
```

Ожидаемые проверки в PR: статус job'ов `lint` и `test` в секции «Checks», кнопка «Merge» неактивна до их завершения.

### Задание 6. Rebase vs merge

Кратко: когда уместен **rebase** перед мержем, а когда — merge commit? Как это влияет на историю и на повторные прогоны CI?

**Rebase** уместен для feature-веток до мержа: история линейная, `git bisect` работает предсказуемо. После `rebase` CI перезапускается с новым SHA коммита.

**Merge commit** уместен при слиянии долгоживущих веток (release → main) — сохраняет контекст «откуда пришли изменения». CI запускается на merge-коммите, который отличается от tip ветки.

> 💡 Подсказка: GitHub предлагает три варианта: «Create a merge commit», «Squash and merge», «Rebase and merge». В большинстве проектов предпочитают **Squash** для фичей (один чистый коммит) и **Merge commit** для релизных веток.

---

## Полезные ссылки

- [GitHub Actions — Events that trigger workflows](https://docs.github.com/en/actions/writing-workflows/choosing-when-your-workflow-runs/events-that-trigger-workflows)
- [GitHub — Branch protection rules](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/managing-protected-branches/about-protected-branches)
- [Semantic Versioning 2.0.0](https://semver.org/)
- [Monorepo CI с path filters — GitHub Blog](https://github.blog/changelog/2021-10-20-github-actions-filter-pattern-cheat-sheet/)
- [Conventional Commits](https://www.conventionalcommits.org/)

---

## Чекпоинты готовности

- [ ] Понимаю разницу между проверкой на PR и сборкой на `main`
- [ ] Знаю, зачем теги и защита веток
- [ ] Могу объяснить, почему «только push в main» — неполная картина для команды
