# 04. Процессы и сигналы

## Цель
Просматривать дерево процессов, управлять приоритетом, отправлять сигналы, понимать фоновые задачи и сессии.

---

## Теория

### Жизненный цикл процесса

```
fork()          exec()          exit()/signal
  ├── clone ──► ├── программа ──► ┤ ZOMBIE (ждёт wait())
parent          child             └── DEFUNCT (после wait())
```

- **fork()** — клонирование процесса (copy-on-write)
- **exec()** — замена образа процесса программой
- **wait()** — родитель забирает exit code дочернего процесса
- **Зомби** — процесс завершился, но родитель не вызвал wait(). Запись в таблице процессов остаётся.

### Состояния процесса (STAT в `ps`)

| Код | Состояние |
|-----|----------|
| `R` | Running — выполняется или готов к выполнению |
| `S` | Sleeping — ждёт события (прерываемый сон) |
| `D` | Disk sleep — ждёт I/O (непрерываемый, нельзя kill!) |
| `T` | Stopped — остановлен сигналом |
| `Z` | Zombie — завершён, ждёт wait() от родителя |
| `I` | Idle kernel thread |

Дополнительные флаги:
- `<` — высокий приоритет (nice < 0)
- `N` — низкий приоритет (nice > 0)
- `L` — страницы заблокированы в памяти
- `s` — лидер сессии
- `l` — многопоточный
- `+` — в foreground group терминала

### Приоритет и nice

```
nice value: -20 (highest) ... 0 (default) ... +19 (lowest)
priority:   реальный приоритет = 20 + nice (для ps)
```

Только root может установить **отрицательный** nice (повысить приоритет выше default).

### Сигналы

| Сигнал | Номер | Умолчание | Описание |
|--------|-------|----------|----------|
| SIGHUP | 1 | завершение | разрыв терминала; приложения используют для reload конфига |
| SIGINT | 2 | завершение | Ctrl+C — прерывание |
| SIGQUIT | 3 | core dump | Ctrl+\ — выход с дампом |
| SIGKILL | 9 | завершение | **нельзя** перехватить или игнорировать |
| SIGUSR1/2 | 10/12 | завершение | пользовательские (reload, debug mode) |
| SIGPIPE | 13 | завершение | сломанный пайп |
| SIGTERM | 15 | завершение | мягкое завершение (можно перехватить) |
| SIGSTOP | 19 | остановка | **нельзя** перехватить; Ctrl+Z |
| SIGCONT | 18 | продолжение | возобновить остановленный процесс |
| SIGCHLD | 17 | игнорирование | дочерний процесс изменил состояние |

---

## Задания

### Задание 1. `ps` — снимок процессов

1. Два стиля синтаксиса:
   ```bash
   ps aux     # BSD-стиль: a=все терминалы, u=user-формат, x=без терминала
   ps -ef     # UNIX-стиль: -e=все процессы, -f=full-format
   ps -eo pid,ppid,user,stat,pcpu,pmem,comm   # выбор колонок
   ```

2. Расшифруй колонки `ps aux`:
   ```
   USER    PID  %CPU %MEM    VSZ   RSS TTY      STAT START   TIME COMMAND
   root      1   0.0  0.1 169672 13056 ?        Ss   Jan15   0:03 /sbin/init
   ^^^^      ^   ^^^  ^^^  ^^^^^  ^^^  ^        ^^
   |         |   CPU  MEM  виртуальная  TTY     состояние
   владелец  PID  %    %   память(KB) физич(KB)
   ```
   - **VSZ** (Virtual Set Size) — весь виртуальный адресный пространство
   - **RSS** (Resident Set Size) — реально занятая физическая память

3. Найди конкретный процесс:
   ```bash
   ps aux | grep sshd
   ps -fp $(pgrep sshd)    # через pgrep
   pgrep -la sshd          # короче: список имя+pid
   ```

4. PID текущего shell:
   ```bash
   echo $$          # PID shell
   echo $PPID       # PID родителя (обычно sshd или terminal emulator)
   ps -p $$ -f      # детали текущего процесса
   ```

### Задание 2. Дерево процессов

1. Дерево с PID:
   ```bash
   pstree -p          # дерево всей системы с PID
   pstree -p $$       # ветка от текущего shell
   ps auxf            # псевдографическое дерево в ps
   ```

2. PID 1 — init/systemd:
   ```bash
   ps -p 1 -f
   ls -la /proc/1/exe    # на что указывает init
   ```

3. Родительская цепочка текущего процесса:
   ```bash
   # Пройди по PPID вверх до PID 1
   pid=$$
   while [ $pid -ne 1 ]; do
     ps -p $pid -o pid,ppid,comm --no-headers
     pid=$(ps -p $pid -o ppid= | tr -d ' ')
   done
   ```

### Задание 3. Сигналы

1. SIGSTOP / SIGCONT:
   ```bash
   sleep 300 &
   PID=$!
   echo "PID: $PID"
   ps -p $PID -o stat=   # S

   kill -STOP $PID       # остановить (эквивалент Ctrl+Z)
   ps -p $PID -o stat=   # T

   kill -CONT $PID       # продолжить
   ps -p $PID -o stat=   # S

   kill $PID             # завершить (SIGTERM по умолчанию)
   ```

2. SIGTERM vs SIGKILL:
   ```bash
   # Тест: скрипт, перехватывающий SIGTERM
   cat <<'EOF' > /tmp/graceful.sh
   #!/bin/bash
   trap 'echo "SIGTERM получен, делаем cleanup..."; sleep 1; echo "Done"; exit 0' TERM
   echo "PID: $$, жду..."
   while true; do sleep 1; done
   EOF
   chmod +x /tmp/graceful.sh

   /tmp/graceful.sh &
   PID=$!
   sleep 1
   kill -TERM $PID    # увидишь "SIGTERM получен..."
   wait $PID

   # SIGKILL нельзя перехватить
   /tmp/graceful.sh &
   PID=$!
   sleep 1
   kill -KILL $PID    # немедленное завершение, cleanup НЕ выполнится
   ```

3. SIGHUP для reload конфига (nginx, sshd):
   ```bash
   # Nginx перечитывает конфиг по SIGHUP (не прерывая текущие соединения)
   sudo kill -HUP $(pgrep nginx)
   # или через systemd:
   sudo systemctl reload nginx
   ```

4. Список сигналов:
   ```bash
   kill -l          # числа и имена
   kill -l TERM     # номер конкретного сигнала
   man 7 signal     # полная документация
   ```

### Задание 4. `nice` и `renice` — приоритет CPU

1. Запуск с пониженным приоритетом:
   ```bash
   # nice -n 19 — минимальный приоритет (фон)
   nice -n 19 bash -c 'while true; do :; done' &
   LOW_PID=$!

   # Запуск с нормальным приоритетом
   bash -c 'while true; do :; done' &
   NORM_PID=$!

   # Сравни в top/htop: LOW должен получать меньше CPU
   top -p $LOW_PID,$NORM_PID

   kill $LOW_PID $NORM_PID
   ```

2. `renice` — изменить приоритет запущенного процесса:
   ```bash
   # Понизить приоритет (любой пользователь, только вниз)
   renice -n 10 -p $PID

   # Повысить (только root)
   sudo renice -n -5 -p $PID

   # Для всех процессов пользователя
   renice -n 15 -u alice
   ```

3. Где полезно: задачи резервного копирования, индексирования, компиляции — не должны мешать production-сервисам.

### Задание 5. Фон, jobs, fg, bg

1. Управление фоновыми задачами:
   ```bash
   sleep 100 &       # запуск в фоне, получаем [job_id] PID
   sleep 200 &
   jobs -l           # список: номер задачи, PID, статус, команда
   ```

2. Переключение между фоном и фронтом:
   ```bash
   sleep 500 &
   fg %1             # вернуть задачу 1 на передний план
   # Нажми Ctrl+Z — снова в фон (STOPPED)
   bg %1             # возобновить в фоне
   ```

3. Завершение конкретной задачи:
   ```bash
   sleep 100 &
   sleep 200 &
   jobs
   kill %2           # завершить задачу №2 по номеру
   kill %sleep       # завершить по имени команды
   ```

4. `disown` — открепить от shell (процесс не получит SIGHUP при закрытии терминала):
   ```bash
   long-running-task &
   disown %1         # теперь не в jobs, не получит SIGHUP
   ```

### Задание 6. `top` и `htop` — мониторинг в реальном времени

1. Основные сочетания клавиш в `top`:
   ```
   P — сортировать по CPU (по умолчанию)
   M — сортировать по памяти
   T — сортировать по времени CPU
   k — kill процесса (вводишь PID)
   r — renice процесса
   1 — показать все CPU-ядра
   q — выйти
   ```

2. Запусти нагрузку и посмотри в top:
   ```bash
   # Создай нагрузку на CPU
   stress-ng --cpu 2 --timeout 30s &   # если установлен
   # или:
   for i in 1 2; do bash -c 'while true; do :; done' & done

   top   # наблюдай %CPU
   # после наблюдения:
   kill $(pgrep -f 'while true')
   ```

3. `htop` — удобный интерактивный вариант:
   ```bash
   sudo apt install htop
   htop
   # F5 — дерево процессов
   # F6 — выбор сортировки
   # Space — отметить процесс
   # F9 — послать сигнал
   ```

### Задание 7. `lsof` — открытые файлы и сокеты

1. Файлы текущего процесса:
   ```bash
   lsof -p $$
   # COMMAND  PID  USER  FD  TYPE DEVICE SIZE/OFF   NODE NAME
   # bash    1234 alice cwd  DIR   8,1   4096  131073 /home/alice  (текущий каталог)
   # bash    1234 alice txt  REG   8,1  1216616  ... /usr/bin/bash (исполняемый файл)
   # bash    1234 alice 0u   CHR   136,0 0t0       3  /dev/pts/0  (stdin)
   # bash    1234 alice 1u   CHR   136,0 0t0       3  /dev/pts/0  (stdout)
   # bash    1234 alice 2u   CHR   136,0 0t0       3  /dev/pts/0  (stderr)
   ```

2. Кто слушает порт:
   ```bash
   sudo lsof -i :22    # TCP порт 22
   sudo lsof -i :80    # HTTP
   sudo lsof -iTCP -sTCP:LISTEN   # только слушающие сокеты
   ```

3. Все файлы, открытые конкретным пользователем:
   ```bash
   lsof -u alice
   ```

4. Найти, кто держит файл (например, при umount "device is busy"):
   ```bash
   sudo lsof /mnt/usb
   sudo lsof +f -- /mnt/usb   # включая каталог рекурсивно
   ```

### Задание 8. Зомби-процессы

1. Теория:
   - Зомби = процесс завершился, но родитель **не вызвал `wait()`** для получения exit code
   - Зомби не потребляет CPU и почти не занимает память — только PID и запись в таблице
   - `SIGKILL` **не** убивает зомби: зомби уже завершён, для него нет кода для выполнения
   - Решение: убить **родителя** (он вызовет wait) или подождать systemd/init перехватит сироту

2. Создай зомби (демо):
   ```bash
   cat <<'EOF' > /tmp/make-zombie.sh
   #!/bin/bash
   # Дочерний процесс завершается, родитель не вызывает wait
   bash -c 'exit 0' &   # ребёнок завершается сразу
   sleep 30             # родитель спит, не вызывает wait
   EOF
   chmod +x /tmp/make-zombie.sh

   /tmp/make-zombie.sh &
   PARENT=$!
   sleep 1
   ps aux | grep Z   # ищи статус Z (zombie)
   kill $PARENT      # после завершения родителя зомби исчезнет
   ```

3. `wait` в bash-скриптах:
   ```bash
   job1 &
   job2 &
   wait        # дождаться всех фоновых задач
   wait $PID1  # дождаться конкретной задачи
   ```

### Задание 9. `nohup` и сессии

1. Без `nohup` — процесс умирает при закрытии терминала (получает SIGHUP):
   ```bash
   sleep 1000 &
   # Закрой терминал — sleep завершится
   ```

2. `nohup` защищает от SIGHUP:
   ```bash
   nohup sleep 1000 > /tmp/nohup-out.log 2>&1 &
   echo "PID: $!"
   # Закрой терминал, открой новый:
   ps aux | grep "sleep 1000"   # процесс жив
   ```

3. `screen` / `tmux` — полноценное решение для долгих задач:
   ```bash
   sudo apt install tmux
   tmux new -s deploy   # создать сессию "deploy"
   # запускай команды
   # Ctrl+B, d — detach (отключиться, процессы работают)
   tmux ls              # список сессий
   tmux attach -t deploy  # подключиться обратно
   ```

### Задание 10. Практика — поиск и устранение «зависших» процессов

1. Смоделируй зависший процесс:
   ```bash
   cat <<'EOF' > /tmp/stuck.sh
   #!/bin/bash
   while true; do
     echo "Working..." >> /tmp/stuck.log
     sleep 5
   done
   EOF
   chmod +x /tmp/stuck.sh
   /tmp/stuck.sh &
   ```

2. Найди и диагностируй:
   ```bash
   pgrep -af stuck          # PID + полная команда
   ps -p $(pgrep -f stuck) -f  # детали
   lsof -p $(pgrep -f stuck)   # открытые файлы
   ls -la /proc/$(pgrep -f stuck)/  # интерфейс /proc
   cat /proc/$(pgrep -f stuck)/status | grep -E "State|Pid|PPid|VmRSS"
   ```

3. Завершение:
   ```bash
   # Мягкое завершение
   pkill -TERM -f stuck.sh
   sleep 2
   pgrep -f stuck.sh || echo "Процесс завершён"

   # Жёсткое (если мягкое не помогло)
   pkill -KILL -f stuck.sh
   ```

---

## Типичные ошибки

- **`kill PID` = SIGTERM, а не немедленное завершение** — процесс может обработать сигнал и проигнорировать или завершиться с задержкой.
- **`SIGKILL` как первый шаг** — лишает процесс возможности сделать cleanup. Всегда начинай с SIGTERM.
- **Состояние `D`** — процесс в непрерываемом сне (ждёт I/O ядра). SIGKILL не помогает. Нужно разобраться с устройством/ФС.
- **Зомби не убиваются** — нужно завершить родителя или дождаться его.
- **`ps aux | grep myapp` находит grep** — используй `pgrep myapp` или `ps aux | grep [m]yapp`.

---

## Чекпоинты готовности

- [ ] Читаю вывод `ps aux` и понимаю все колонки (VSZ, RSS, STAT)
- [ ] Различаю SIGTERM (мягкое), SIGKILL (жёсткое), SIGSTOP/SIGCONT (пауза)
- [ ] Управляю фоном (`&`, `jobs`, `fg`, `bg`, `disown`)
- [ ] Знаю `nice`/`renice` для приоритета CPU, понимаю диапазон -20..+19
- [ ] Умею находить процесс по порту (`lsof -i`), по имени (`pgrep`), по файлу (`lsof`)
- [ ] Понимаю зомби-процессы и почему SIGKILL их не убивает
- [ ] Умею оставить процесс работать после выхода из терминала (`nohup`, `tmux`)
- [ ] Могу прочитать состояние процесса через `/proc/<PID>/status`
