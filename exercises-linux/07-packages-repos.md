# 07. Пакеты и репозитории (apt)

## Цель
Устанавливать и удалять пакеты, разрешать зависимости, понимать репозитории и pinning; аккуратно обновлять систему.

---

## Теория

### Архитектура APT

```
Пользователь
    │ apt / apt-get
    ▼
APT (Advanced Package Tool)
    │  читает индексы, разрешает зависимости
    ▼
dpkg (Debian Package Manager)
    │  распаковывает .deb, запускает скрипты install/postinst
    ▼
Файловая система
```

### Структура .deb пакета

```
.deb
├── control.tar.gz    ← метаданные: имя, версия, зависимости, скрипты
│   ├── control       ← Package, Version, Architecture, Depends, Description
│   ├── preinst       ← скрипт до установки
│   ├── postinst      ← скрипт после установки
│   ├── prerm         ← скрипт до удаления
│   └── postrm        ← скрипт после удаления
└── data.tar.gz       ← реальные файлы (распаковываются в /)
```

### Жизненный цикл обновления системы

```
apt update
    │ обновляет /var/lib/apt/lists/ (индексы пакетов из репозиториев)
    ▼
apt upgrade
    │ устанавливает новые версии уже установленных пакетов
    │ НЕ удаляет и НЕ добавляет пакеты
    ▼
apt full-upgrade (dist-upgrade)
    │ может удалить пакеты если нужно для разрешения зависимостей
    │ устанавливает новые пакеты-зависимости
    ▼
apt autoremove
    └ удаляет пакеты, которые больше не нужны как зависимости
```

---

## Задания

### Задание 1. apt update и upgrade

1. Обновление индексов:
   ```bash
   sudo apt update
   # Вывод: Hit (без изменений), Get (скачано обновление), Err (ошибка)
   # В конце: "X packages can be upgraded"
   ```

2. Просмотр доступных обновлений без установки:
   ```bash
   apt list --upgradable
   apt list --upgradable 2>/dev/null | wc -l   # количество
   ```

3. Типы upgrade:
   ```bash
   # apt upgrade — безопасный: не удаляет, не добавляет пакеты
   sudo apt upgrade --dry-run   # симуляция (без изменений)

   # apt full-upgrade — может удалять конфликтующие пакеты
   sudo apt full-upgrade --dry-run

   # Обновить только конкретный пакет
   sudo apt install --only-upgrade nginx
   ```

4. Разница:

   | Команда | Устанавливает новые | Удаляет конфликтующие |
   |---------|--------------------|-----------------------|
   | `upgrade` | Нет | Нет |
   | `full-upgrade` | Да | Да |

### Задание 2. Поиск, информация, история

1. Поиск пакета:
   ```bash
   apt search htop                     # поиск по имени и описанию
   apt-cache search "process monitor"  # только в кэше (быстрее)
   apt-cache pkgnames | grep -i "http" # все пакеты с "http" в имени
   ```

2. Подробная информация:
   ```bash
   apt show htop
   # Package: htop
   # Version: 3.2.2-1
   # Depends: libc6, libncursesw6, libnl-3-200...
   # Description: interactive processes viewer
   apt-cache showpkg htop   # обратные зависимости тоже
   ```

3. История операций:
   ```bash
   cat /var/log/dpkg.log | grep "install\|remove" | tail -20
   cat /var/log/apt/history.log | tail -50   # читаемый формат
   grep "^Start-Date\|^Commandline" /var/log/apt/history.log | tail -20
   ```

4. Список установленных:
   ```bash
   apt list --installed 2>/dev/null | wc -l       # сколько всего
   apt list --installed 2>/dev/null | grep nginx  # конкретный
   dpkg -l | grep "^ii"   # ii = installed, rc = removed (конфиги остались)
   ```

### Задание 3. dpkg — низкоуровневый инструмент

1. Информация о пакете:
   ```bash
   dpkg -s bash                    # статус и метаданные установленного пакета
   dpkg -l 'lib*' | head -20       # список (можно с glob)
   ```

2. Файлы пакета:
   ```bash
   dpkg -L htop                    # список файлов установленного пакета
   dpkg -L bash | grep bin         # только исполняемые файлы
   ```

3. Принадлежность файла пакету:
   ```bash
   dpkg -S /bin/bash               # какой пакет владеет файлом
   dpkg -S /usr/bin/grep
   dpkg -S $(which curl)           # через which
   ```

4. Прямая установка .deb файла:
   ```bash
   # Скачай .deb вручную (например curl из репозитория)
   # sudo dpkg -i package.deb

   # Если есть неразрешённые зависимости:
   # sudo apt-get install -f   # fix broken dependencies
   ```

5. Состояния пакетов в `dpkg -l`:
   ```
   ii — installed (desired=install, status=installed)
   rc — removed but config files remain (можно purge)
   un — unknown / not installed
   hi — hold (заблокирован от обновления)
   ```

### Задание 4. Зависимости

1. Просмотр зависимостей:
   ```bash
   apt-cache depends curl          # что нужно curl
   apt-cache rdepends curl         # что зависит от curl (обратные)
   apt-cache depends --recurse curl 2>/dev/null | head -30  # рекурсивно
   ```

2. Симуляция установки (dry-run):
   ```bash
   apt install -s nginx            # что будет установлено/удалено
   apt remove -s nginx             # что будет удалено
   apt full-upgrade -s             # симуляция полного обновления
   ```

3. Граф зависимостей (если установлен debtree):
   ```bash
   sudo apt install debtree graphviz
   debtree nginx | dot -Tpng -o /tmp/nginx-deps.png
   ```

4. Почему важно понимать зависимости:
   - `apt remove` может потянуть удаление нужных пакетов
   - Установка из третьего репозитория может сломать зависимости системы
   - Circular dependencies могут зациклить обновление

### Задание 5. Репозитории

1. Просмотр источников:
   ```bash
   cat /etc/apt/sources.list
   ls /etc/apt/sources.list.d/
   cat /etc/apt/sources.list.d/*.list 2>/dev/null
   ```

2. Формат sources.list:
   ```
   deb [arch=amd64 signed-by=/usr/share/keyrings/nginx.gpg] https://nginx.org/packages/ubuntu focal nginx
   ^^^  ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^   ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ ^^^^^ ^^^^^
   тип  опции                                                URL                              дистр компонент
   ```
   - `deb` — бинарные пакеты
   - `deb-src` — исходные коды
   - Компоненты Ubuntu: `main`, `restricted`, `universe`, `multiverse`
   - Компоненты Debian: `main`, `contrib`, `non-free`

3. Добавление репозитория (правильный способ):
   ```bash
   # 1. Скачать и сохранить GPG-ключ в keyring
   curl -fsSL https://nginx.org/keys/nginx_signing.key | \
     sudo gpg --dearmor -o /usr/share/keyrings/nginx-archive-keyring.gpg

   # 2. Добавить репозиторий с указанием ключа
   echo "deb [signed-by=/usr/share/keyrings/nginx-archive-keyring.gpg] \
     http://nginx.org/packages/ubuntu $(lsb_release -cs) nginx" | \
     sudo tee /etc/apt/sources.list.d/nginx.list

   # 3. Обновить и установить
   sudo apt update
   sudo apt install nginx
   ```

4. Таблица компонентов Ubuntu:

   | Компонент | Описание |
   |-----------|---------|
   | `main` | Официально поддерживаемое свободное ПО |
   | `restricted` | Проприетарные драйверы (поддерживается) |
   | `universe` | Community-поддержка, свободное ПО |
   | `multiverse` | Несвободное ПО, community-поддержка |

### Задание 6. GPG и безопасность репозиториев

1. Почему подписываются репозитории:
   - Защита от man-in-the-middle атак
   - Проверка что пакет создан именно этим разработчиком
   - Без подписи `apt` выдаёт предупреждение

2. Просмотр ключей:
   ```bash
   ls /etc/apt/trusted.gpg.d/
   ls /usr/share/keyrings/

   # Устаревший формат (один файл всех ключей):
   sudo apt-key list 2>/dev/null   # deprecated, но работает
   ```

3. Проверка подписи пакета:
   ```bash
   # apt проверяет автоматически при скачивании
   # Если ключ не найден: "NO_PUBKEY XXXXXXXXX"
   # Решение: добавить ключ через keyring
   ```

4. **Никогда** не добавляй репозитории с `apt-key add -` + `curl` без проверки источника!
   ```bash
   # ПЛОХО (deprecated и небезопасно):
   curl -fsSL http://example.com/key.gpg | sudo apt-key add -

   # ХОРОШО: ключ в отдельный файл keyring, привязан к конкретному репо
   curl -fsSL http://example.com/key.gpg | \
     sudo gpg --dearmor -o /usr/share/keyrings/example.gpg
   ```

### Задание 7. Pinning — управление версиями

1. Зачем нужен pinning:
   - Зафиксировать конкретную версию пакета (не обновлять)
   - Установить пакет из backports при сохранении stable системы
   - Запретить нежелательный пакет

2. Формат `/etc/apt/preferences` (или `/etc/apt/preferences.d/*.pref`):
   ```
   Package: nginx
   Pin: version 1.24.*
   Pin-Priority: 1001   # > 1000 = установить, даже если уже новее

   Package: *
   Pin: release a=stable
   Pin-Priority: 900

   Package: nodejs
   Pin: release a=backports
   Pin-Priority: 500
   ```

3. Уровни приоритетов:
   ```
   > 1000  — установить/обновить даже если это "downgrade"
   990     — installed package (текущий)
   500     — не installed (стандартный candidate)
   100     — installed (не candidate)
   < 0     — запрет установки
   ```

4. Просмотр и проверка:
   ```bash
   apt-cache policy nginx          # текущий приоритет и версии
   apt-cache policy               # все репозитории и их приоритеты
   ```

5. Hold — временная блокировка конкретного пакета:
   ```bash
   sudo apt-mark hold nginx       # заблокировать обновление
   sudo apt-mark unhold nginx     # разблокировать
   apt-mark showhold              # список заблокированных
   dpkg -l nginx | grep ^h        # статус 'h' = on hold
   ```

### Задание 8. Удаление пакетов

1. Варианты удаления:
   ```bash
   sudo apt remove nginx          # удалить пакет, сохранить конфиги
   sudo apt purge nginx           # удалить пакет + все конфиги
   sudo dpkg --purge nginx        # то же через dpkg

   # Найти пакеты с оставшимися конфигами (rc)
   dpkg -l | grep "^rc"
   dpkg -l | grep "^rc" | awk '{print $2}' | sudo xargs apt purge -y
   ```

2. `autoremove` — удалить сироты:
   ```bash
   sudo apt autoremove            # удалить пакеты, ставшиеся без reverse-depends
   sudo apt autoremove --purge    # + удалить конфиги
   ```

3. Когда нужен purge vs remove:
   - `remove` — временно отключить сервис, сохранив конфигурацию
   - `purge` — полное удаление (переезд, замена на другой сервис)

4. Очистка кэша:
   ```bash
   du -sh /var/cache/apt/archives/    # размер кэша .deb файлов
   sudo apt clean                     # удалить всё из кэша
   sudo apt autoclean                 # удалить только устаревшие версии
   ```

### Задание 9. Безопасность обновлений

1. `unattended-upgrades` — автоматические security-обновления:
   ```bash
   sudo apt install unattended-upgrades
   cat /etc/apt/apt.conf.d/50unattended-upgrades | grep -v "^//" | grep -v "^$"

   # Статус: что было обновлено автоматически
   cat /var/log/unattended-upgrades/unattended-upgrades.log | tail -30
   ```

2. Проверка security-обновлений вручную:
   ```bash
   sudo apt list --upgradable 2>/dev/null | grep -i security
   # или:
   sudo unattended-upgrades --dry-run --debug 2>&1 | grep "Packages that will be upgraded"
   ```

3. Настройка unattended-upgrades:
   ```bash
   # Разрешить только security
   # В /etc/apt/apt.conf.d/50unattended-upgrades:
   # Unattended-Upgrade::Allowed-Origins {
   #     "${distro_id}:${distro_codename}-security";
   # };
   # Unattended-Upgrade::AutoFixInterruptedDpkg "true";
   # Unattended-Upgrade::Remove-Unused-Dependencies "true";
   ```

4. Мониторинг:
   ```bash
   # Когда последний раз обновлялась система
   ls -la /var/lib/apt/periodic/
   stat /var/cache/apt/pkgcache.bin | grep Modify
   ```

### Задание 10. Практика: полный цикл

1. Установи `jq` (JSON processor):
   ```bash
   sudo apt install jq
   jq --version
   ```

2. Изучи:
   ```bash
   dpkg -L jq               # что установил
   dpkg -s jq               # метаданные
   apt-cache depends jq     # зависимости
   ```

3. Используй для реального применения:
   ```bash
   # Форматировать JSON
   echo '{"name":"alice","age":30}' | jq .
   # Извлечь поле
   echo '{"name":"alice","age":30}' | jq .name
   # Из journalctl
   journalctl -o json -n 5 | jq -r '.MESSAGE // empty' 2>/dev/null
   ```

4. Удали и проверь чистоту:
   ```bash
   sudo apt purge jq
   dpkg -l jq 2>/dev/null   # не должен найти
   # Конфиги jq? (у него нет) — но для nginx/postgresql это важно
   find /etc -name "*jq*" 2>/dev/null   # поиск оставшихся конфигов
   ```

---

## Справка: apt vs apt-get vs dpkg

| Задача | apt | apt-get | dpkg |
|--------|-----|---------|------|
| Обновить индексы | `apt update` | `apt-get update` | — |
| Установить | `apt install pkg` | `apt-get install pkg` | `dpkg -i pkg.deb` |
| Удалить | `apt remove pkg` | `apt-get remove pkg` | `dpkg -r pkg` |
| Purge | `apt purge pkg` | `apt-get purge pkg` | `dpkg --purge pkg` |
| Поиск | `apt search` | `apt-cache search` | — |
| Информация | `apt show` | `apt-cache show` | `dpkg -s pkg` |
| Файлы пакета | — | — | `dpkg -L pkg` |
| Владелец файла | — | — | `dpkg -S /path` |

`apt` — более удобный frontend для скриптов и интерактивной работы. `apt-get` — стабильный API для скриптов (вывод не меняется между версиями). `dpkg` — низкоуровневый, работает без сети.

---

## Типичные ошибки

- **`apt upgrade` без `apt update`** — обновит из устаревших индексов.
- **Добавление репозиториев без проверки ключа** — риск атаки на цепочку поставок.
- **`apt-key add`** (deprecated) — используй keyring в `/usr/share/keyrings/`.
- **Игнорирование orphaned конфигов** (`rc` пакеты) — засоряют систему, иногда мешают повторной установке.
- **`apt upgrade` на production без тестирования** — всегда сначала на staging.

---

## Чекпоинты готовности

- [ ] Различаю `update` / `upgrade` / `full-upgrade` и знаю когда что использовать
- [ ] Умею искать пакет (`apt search`), смотреть зависимости (`apt-cache depends`)
- [ ] Понимаю модель репозиториев, компоненты, GPG-подпись
- [ ] Знаю `remove` vs `purge` и когда применять каждый
- [ ] Умею пользоваться `dpkg -L`, `dpkg -S` для аудита файлов
- [ ] Понимаю `apt-mark hold` для блокировки версии
- [ ] Настроил или понимаю `unattended-upgrades` для security-патчей
- [ ] Осторожен с добавлением сторонних репозиториев
