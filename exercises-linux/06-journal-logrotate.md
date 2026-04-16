# 06. Журналы и ротация

## Цель
Читать системные и пользовательские логи через `journalctl`, понимать rsyslog и `logrotate`, настраивать простую ротацию для приложения.

---

## Теория

### Стек логирования в Linux

```
Приложение
    │
    ├─► stdout/stderr → systemd (если сервис) → journald
    │
    ├─► syslog() syscall → rsyslog/syslog-ng → /var/log/*.log
    │
    ├─► /dev/log (UNIX socket) → rsyslog
    │
    └─► напрямую в файл /var/log/myapp.log
```

### journald vs rsyslog

| Характеристика | journald | rsyslog |
|---------------|----------|---------|
| Формат | бинарный (структурированный) | текстовый |
| Фильтрация | по любому полю | по facility/severity |
| Forwarding | через journald → rsyslog | нативно через сеть |
| Доступ | journalctl | cat /var/log/*.log |
| Ротация | автоматически (по размеру/времени) | logrotate |

### Приоритеты syslog (severity)

| Уровень | Код | Описание |
|---------|-----|---------|
| emerg | 0 | система неработоспособна |
| alert | 1 | немедленные действия |
| crit | 2 | критические условия |
| err | 3 | ошибки |
| warning | 4 | предупреждения |
| notice | 5 | нормально, но значимо |
| info | 6 | информационные сообщения |
| debug | 7 | отладочная информация |

### Facilities (источники)

```
kern     — ядро
user     — пользовательские процессы
mail     — почтовая система
daemon   — системные демоны
auth     — авторизация/безопасность
syslog   — сам syslogd
lpr      — принтеры
...
local0..local7 — для приложений
```

---

## Задания

### Задание 1. journalctl — базовые команды

1. Логи текущей загрузки:
   ```bash
   journalctl -b              # с начала текущей загрузки
   journalctl -b -1           # предыдущая загрузка
   journalctl -b -2           # позапрошлая
   journalctl --list-boots    # список загрузок с датами
   ```

2. Фильтрация по юниту:
   ```bash
   journalctl -u ssh          # все логи ssh.service
   journalctl -u ssh -n 50    # последние 50 строк
   journalctl -u ssh -f       # follow (как tail -f)
   journalctl -u ssh -u nginx # несколько юнитов
   ```

3. Фильтрация по времени:
   ```bash
   journalctl --since "2024-01-15 10:00:00"
   journalctl --since "1 hour ago"
   journalctl --since "today"
   journalctl --since "yesterday" --until "today"
   journalctl --since "2024-01-15" --until "2024-01-16"
   ```

4. Follow с фильтрацией:
   ```bash
   journalctl -f -u nginx -u php-fpm   # следить за несколькими сервисами
   journalctl -f -p err                # только ошибки в реальном времени
   ```

### Задание 2. Расширенная фильтрация

1. По приоритету:
   ```bash
   journalctl -p err          # err и выше (err, crit, alert, emerg)
   journalctl -p warning..err # диапазон приоритетов
   journalctl -p 0..3 -b      # числовой диапазон текущей загрузки
   ```

2. Вывод в разных форматах:
   ```bash
   journalctl -o json-pretty -n 1       # JSON для парсинга
   journalctl -o short-precise          # с микросекундами
   journalctl -o cat                    # только сообщение
   journalctl -o verbose -n 1           # все поля записи
   ```

3. Структура JSON-записи:
   ```bash
   journalctl -o json-pretty -n 1 -u ssh | python3 -m json.tool | head -30
   # Ключевые поля:
   # __REALTIME_TIMESTAMP — время в микросекундах
   # _COMM                — имя процесса (comm)
   # _PID                 — PID
   # _UID                 — UID процесса
   # MESSAGE              — текст сообщения
   # PRIORITY             — уровень (0-7)
   # _SYSTEMD_UNIT        — юнит
   # _TRANSPORT           — journal/syslog/kernel/stdout
   ```

4. Фильтрация по полю:
   ```bash
   journalctl _PID=1234               # по PID
   journalctl _UID=0                  # только root-процессы
   journalctl _COMM=sshd              # по имени процесса
   journalctl _SYSTEMD_UNIT=nginx.service  # по юниту (напрямую по полю)
   ```

### Задание 3. Пользовательские логи и logger

1. User journal:
   ```bash
   journalctl --user                  # все логи текущего пользователя
   journalctl --user -u my-daemon -f  # следить за user-сервисом
   ```

2. `logger` — отправить сообщение в syslog:
   ```bash
   logger "test message from linux lab"
   logger -p user.warning "warning test"
   logger -p local0.info -t myapp "application started"
   journalctl -t myapp -n 5          # найти по тегу
   ```

3. Запись из скрипта:
   ```bash
   cat <<'EOF' > /tmp/log-demo.sh
   #!/bin/bash
   APP_NAME="demo-script"

   log() {
     local level="$1"
     shift
     logger -p "user.${level}" -t "$APP_NAME" -- "$*"
     echo "[$(date -Is)] [$level] $*"
   }

   log info "Script started"
   log warning "Low disk space simulation"
   log err "Connection failed"
   EOF
   bash /tmp/log-demo.sh
   journalctl -t demo-script -n 10
   ```

### Задание 4. Файлы в `/var/log`

1. Обзор содержимого:
   ```bash
   ls -lhS /var/log/ | head -20      # сортировка по размеру
   du -sh /var/log/*/ 2>/dev/null | sort -rh | head -10
   ```

2. Стандартные файлы логов:
   ```bash
   # auth.log / secure — авторизация, sudo, SSH
   sudo tail -20 /var/log/auth.log 2>/dev/null || \
     sudo tail -20 /var/log/secure 2>/dev/null

   # syslog / messages — общий лог
   sudo tail -20 /var/log/syslog 2>/dev/null || \
     sudo tail -20 /var/log/messages 2>/dev/null

   # kern.log — сообщения ядра
   sudo tail -20 /var/log/kern.log 2>/dev/null

   # dpkg.log — история apt операций
   tail -20 /var/log/dpkg.log 2>/dev/null
   ```

3. Попытки SSH-входа (осторожно с PII!):
   ```bash
   sudo grep "Failed password" /var/log/auth.log 2>/dev/null | tail -10
   sudo grep "Accepted" /var/log/auth.log 2>/dev/null | tail -10
   ```

4. `dmesg` — сообщения ядра:
   ```bash
   dmesg | tail -20
   dmesg -T | tail -20            # с читаемым временем
   dmesg -T --level=err,crit      # только ошибки ядра
   dmesg -w                       # follow (как journalctl -f для ядра)
   ```

### Задание 5. logrotate — ротация логов

1. Прочитай конфигурацию:
   ```bash
   cat /etc/logrotate.conf
   ls /etc/logrotate.d/
   cat /etc/logrotate.d/nginx 2>/dev/null || cat /etc/logrotate.d/rsyslog
   ```

2. Разбери директивы:
   ```bash
   # Общая структура:
   # /path/to/*.log {
   #   daily            # ротировать ежедневно
   #   weekly           # или раз в неделю
   #   monthly          # или раз в месяц
   #   rotate 7         # хранить 7 ротаций
   #   compress         # gzip старые файлы
   #   delaycompress    # не сжимать вчерашний (нужен приложению)
   #   missingok        # не ошибаться если файл отсутствует
   #   notifempty       # не ротировать пустой файл
   #   create 0640 www-data adm  # создать новый файл с правами
   #   sharedscripts    # postrotate один раз для всех файлов паттерна
   #   postrotate       # выполнить после ротации
   #     systemctl reload nginx
   #   endscript
   # }
   ```

3. `copytruncate` vs postrotate:
   ```bash
   # copytruncate: копирует файл, затем очищает оригинал
   # Приложение продолжает писать в тот же дескриптор
   # РИСК: данные между copy и truncate могут потеряться!
   # Используй только если приложение не поддерживает reload/reopen

   # Лучший подход: postrotate с SIGHUP/reload
   # Приложение закрывает старый файл и открывает новый
   ```

### Задание 6. Настройка ротации для своего приложения

1. Создай тестовое приложение с логом:
   ```bash
   mkdir -p /tmp/applog

   # Создай лог с содержимым
   for i in $(seq 1 100); do
     echo "[2024-01-15 10:$(printf '%02d' $((i % 60))):00] INFO line $i" >> /tmp/applog/app.log
   done
   wc -l /tmp/applog/app.log
   ```

2. Создай конфиг logrotate:
   ```bash
   cat <<'EOF' > /tmp/myapp-logrotate.conf
   /tmp/applog/*.log {
       daily
       rotate 5
       compress
       delaycompress
       missingok
       notifempty
       copytruncate
       dateext
       dateformat -%Y%m%d
   }
   EOF
   ```

3. Тестирование:
   ```bash
   # Debug (dry-run) — покажет что будет делать, не делая
   logrotate -d /tmp/myapp-logrotate.conf 2>&1

   # Принудительная ротация (даже если не по времени)
   logrotate -f /tmp/myapp-logrotate.conf

   ls -la /tmp/applog/
   # Должны появиться: app.log (пустой новый) и app.log-YYYYMMDD.gz
   ```

4. Проверка результата:
   ```bash
   ls -lh /tmp/applog/
   zcat /tmp/applog/app.log-*.gz | wc -l   # содержимое архива
   ```

### Задание 7. rsyslog — конфигурация и пересылка

1. Файлы конфигурации:
   ```bash
   cat /etc/rsyslog.conf | grep -v '^#' | grep -v '^$'
   ls /etc/rsyslog.d/
   ```

2. Синтаксис правил rsyslog:
   ```
   facility.severity    действие
   *.info               /var/log/messages      ← в файл
   mail.*               -/var/log/maillog      ← в файл (- = буферизированно)
   *.emerg              :omusrmsg:*            ← всем пользователям
   *.* @@remote:514                            ← TCP на удалённый сервер
   ```

3. Создай своё правило (осторожно — только в отдельном файле):
   ```bash
   cat <<'EOF' | sudo tee /etc/rsyslog.d/99-myapp.conf
   # Логи с тегом myapp отправлять в отдельный файл
   if $programname == 'myapp' then /var/log/myapp.log
   & stop
   EOF

   sudo systemctl restart rsyslog
   logger -t myapp "test message"
   cat /var/log/myapp.log
   ```

4. Зачем централизовать логи:
   - Единая точка поиска при инцидентах
   - Защита от потери (локальные логи теряются при сбое диска)
   - Соответствие требованиям аудита (PCI DSS, GDPR)
   - Возможность корреляции событий с разных хостов

### Задание 8. Структурированные логи для продакшена

1. Plaintext vs JSON:
   ```bash
   # Plaintext — сложно парсить автоматически
   echo "2024-01-15 10:00:00 ERROR Failed to connect to database"

   # JSON — машиночитаемо, индексируется Elasticsearch/Loki
   echo '{"timestamp":"2024-01-15T10:00:00Z","level":"ERROR","msg":"Failed to connect","service":"api","trace_id":"abc123"}'
   ```

2. Ключевые поля для каждой лог-записи:
   - `timestamp` — ISO 8601 с таймзоной
   - `level` — ERROR/WARN/INFO/DEBUG
   - `msg` — короткое человекочитаемое описание
   - `service` / `app` — имя сервиса
   - `trace_id` — для distributed tracing
   - `user_id`, `request_id` — контекст запроса
   - `error` — стектрейс или код ошибки

3. Пример парсинга JSON логов:
   ```bash
   # Найти все ERROR за последний час
   journalctl --since "1 hour ago" -o json \
     | python3 -c "
   import sys, json
   for line in sys.stdin:
     try:
       entry = json.loads(line)
       if entry.get('PRIORITY', '6') in ['0','1','2','3']:
         print(entry.get('MESSAGE',''))
     except: pass
   "
   ```

### Задание 9. Диагностика роста логов

1. Смоделируй быстрый рост:
   ```bash
   # Генерация больших логов (осторожно!)
   for i in $(seq 1 1000); do
     echo "$(date -Is) VERBOSE very long log line with lots of data $RANDOM $RANDOM $RANDOM" >> /tmp/growing.log
   done
   ls -lh /tmp/growing.log
   ```

2. Найди крупные лог-файлы:
   ```bash
   find /var/log -name "*.log" -size +10M 2>/dev/null | xargs ls -lh 2>/dev/null
   du -sh /var/log/* 2>/dev/null | sort -rh | head -10
   ```

3. Безопасная очистка без удаления (файл может быть открыт процессом):
   ```bash
   # ПРАВИЛЬНО: очистить содержимое, сохранив файл (и открытые дескрипторы)
   truncate -s 0 /tmp/growing.log
   # или:
   > /tmp/growing.log    # bash redirect перезаписи

   # НЕПРАВИЛЬНО: удалить файл пока он открыт — процесс продолжит писать
   # в "ghost file" (inode жив, но нет имени), место освободится только при закрытии
   rm /tmp/growing.log  # НЕ делай так для активно используемых лог-файлов
   ```

4. Проверить наличие "ghost" файлов (удалённые но открытые):
   ```bash
   sudo lsof | grep "(deleted)" | head -10
   ```

### Задание 10. Production-чеклист логирования

Составь персональный чеклист на основе изученного:

```markdown
## Чеклист логирования для production

### Хранение
- [ ] logrotate настроен для всех приложений
- [ ] rotate не менее 7 (дней/ротаций)
- [ ] compress + delaycompress включены
- [ ] diskspace мониторится (alert при > 80%)

### Права и доступ
- [ ] Лог-файлы не доступны всем: chmod 640, chown app:adm
- [ ] Отдельный каталог /var/log/myapp/ с правами 750

### Формат
- [ ] Структурированный JSON для приложений
- [ ] Обязательные поля: timestamp, level, trace_id
- [ ] Нет чувствительных данных (пароли, токены, PII)

### Централизация
- [ ] Логи отправляются в центральное хранилище (ELK, Loki, Splunk)
- [ ] Retention policy: hot (7d) / warm (30d) / cold (1y)

### Алерты
- [ ] Алерт на ERROR rate > threshold
- [ ] Алерт на отсутствие логов (dead man's switch)
- [ ] Алерт на рост /var/log
```

---

## Типичные ошибки

- **`rm` активного лог-файла** вместо `truncate` — место не освобождается, пока файл открыт.
- **`copytruncate` для критичных логов** — риск потери данных между copy и truncate.
- **Не перезапускать сервис** после ротации — без `postrotate`/`reload` приложение пишет в старый дескриптор.
- **Логи в stdout без journald** — не сохраняются между перезапусками, нет фильтрации.
- **PII в логах** — пароли, токены, номера карт в plaintext.

---

## Чекпоинты готовности

- [ ] Уверенно фильтрую `journalctl` по unit, времени, приоритету, полю
- [ ] Понимаю logrotate и риски `copytruncate`
- [ ] Знаю разницу системного и user journal (`--user`)
- [ ] Умею отправить сообщение через `logger` с тегом и приоритетом
- [ ] Могу найти причину роста `/var/log` через `du` и `find`
- [ ] Понимаю, что `rm` открытого файла не освобождает место немедленно
- [ ] Знаю структуру JSON-записей в journald (`-o json-pretty`)
- [ ] Составил production-чеклист для своего проекта
