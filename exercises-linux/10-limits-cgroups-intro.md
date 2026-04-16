# 10. Лимиты, cgroups, namespaces (вводно)

## Цель
Понимать `ulimit`, базовые лимиты процесса, связь cgroups с systemd и контейнерами; подготовка к модулю Docker.

---

## Теория

### Уровни изоляции ресурсов в Linux

```
Уровень 1: ulimit / prlimit
    │ Лимиты на процесс/пользователя (файлы, память, CPU time)
    │ Ядро: struct rlimit, syscall getrlimit/setrlimit

Уровень 2: cgroups (Control Groups)
    │ Иерархическое управление ресурсами группы процессов
    │ CPU, память, I/O, сеть — квоты и метрики

Уровень 3: namespaces
    │ Изоляция представления ресурсов
    │ Разные PID tree, сетевые стеки, ФС, имена хостов
    │
    └──► Контейнер = namespaces + cgroups + overlay FS
```

### cgroups v1 vs v2

| Характеристика | cgroups v1 | cgroups v2 |
|---------------|-----------|-----------|
| Структура | множество иерархий (одна на контроллер) | единая иерархия |
| Управление | `/sys/fs/cgroup/<controller>/` | `/sys/fs/cgroup/` |
| Делегирование | сложное | упрощённое |
| Статус | legacy | рекомендуется (Ubuntu 22.04+) |
| Системный | `mount \| grep cgroup` | `cgroup2` в выводе |

### Типы namespaces

| Namespace | Системный вызов | Изолирует |
|-----------|----------------|----------|
| Mount (mnt) | `CLONE_NEWNS` | дерево монтирований |
| UTS | `CLONE_NEWUTS` | hostname, NIS domain |
| IPC | `CLONE_NEWIPC` | System V IPC, POSIX MQ |
| PID | `CLONE_NEWPID` | нумерацию процессов |
| Network | `CLONE_NEWNET` | сетевые интерфейсы, маршруты, правила |
| User | `CLONE_NEWUSER` | UID/GID маппинг |
| Cgroup | `CLONE_NEWCGROUP` | cgroup root |
| Time | `CLONE_NEWTIME` | системные часы (Linux 5.6+) |

---

## Задания

### Задание 1. `ulimit` — лимиты оболочки

1. Просмотр лимитов:
   ```bash
   ulimit -a         # все лимиты (soft)
   ulimit -aH        # hard limits
   ulimit -aS        # soft limits (явно)

   # Конкретные лимиты:
   ulimit -n         # max open files (soft)
   ulimit -Hn        # max open files (hard)
   ulimit -u         # max user processes
   ulimit -v         # max virtual memory (KB)
   ulimit -t         # CPU time (секунды)
   ulimit -s         # stack size (KB)
   ulimit -f         # max file size (блоки 512 байт)
   ```

2. Soft vs Hard:
   - **Soft limit** — текущий рабочий лимит (можно увеличить до hard)
   - **Hard limit** — максимальное значение soft (только root может повысить hard)

   ```bash
   # Увеличить soft до hard (без root)
   ulimit -Sn $(ulimit -Hn)

   # Уменьшить soft (любой пользователь)
   ulimit -n 100

   # Установить hard (только root)
   sudo bash -c 'ulimit -Hn 65536; ulimit -n'
   ```

3. Демо: ограничение открытых файлов:
   ```bash
   # Текущий лимит
   ulimit -n   # например 1024

   # Уменьши в текущей сессии
   ulimit -n 10

   # Попробуй открыть больше 10 файлов
   python3 -c "files = [open(f'/tmp/f{i}','w') for i in range(20)]"
   # OSError: [Errno 24] Too many open files

   # Откройся в новом shell (лимит сбросится)
   bash -c 'ulimit -n; python3 -c "files = [open(f\"/tmp/f{i}\",\"w\") for i in range(20)]"'
   ```

4. `/proc/<PID>/limits` — лимиты конкретного процесса:
   ```bash
   cat /proc/$$/limits
   # Limit                     Soft Limit  Hard Limit  Units
   # Max open files            1024        1048576     files
   # Max processes             ...
   # Max locked memory         ...

   # Для любого процесса по PID:
   cat /proc/$(pgrep sshd | head -1)/limits 2>/dev/null
   ```

### Задание 2. `/etc/security/limits.conf` — постоянные лимиты

1. Читай конфигурацию:
   ```bash
   sudo cat /etc/security/limits.conf | grep -v '^#' | grep -v '^$'
   ls /etc/security/limits.d/
   # Пакеты часто кладут свои настройки сюда
   ```

2. Формат:
   ```
   <domain>    <type>    <item>    <value>
   *           soft      nofile    65536    # все пользователи, soft
   *           hard      nofile    65536    # все пользователи, hard
   alice       soft      nproc     100      # конкретный пользователь
   @devs       hard      memlock   unlimited  # группа devs (@ = группа)
   ```

3. Применение через PAM:
   ```bash
   # limits.conf работает через PAM модуль pam_limits
   cat /etc/pam.d/common-session | grep limits
   # session required  pam_limits.so
   ```

4. Для сервисов — лучше через systemd:
   ```bash
   # В unit-файле (не ограничен pam_limits):
   [Service]
   LimitNOFILE=65536
   LimitNPROC=4096
   LimitMEMLOCK=infinity
   ```

   ```bash
   # Проверить текущие лимиты сервиса
   systemctl show nginx --property=LimitNOFILE
   cat /proc/$(pgrep nginx | head -1)/limits 2>/dev/null | grep "open files"
   ```

### Задание 3. cgroups v2 — структура

1. Проверь версию cgroup:
   ```bash
   mount | grep cgroup
   # cgroup2 on /sys/fs/cgroup type cgroup2 (rw,nosuid,nodev,noexec...)
   # Если только cgroup2 — чистый v2
   # Если есть cgroup без "2" — возможно v1 или hybrid

   cat /proc/filesystems | grep cgroup
   ls /sys/fs/cgroup/
   ```

2. Структура `/sys/fs/cgroup/`:
   ```bash
   ls /sys/fs/cgroup/
   # cgroup.controllers  — доступные контроллеры
   # cgroup.procs        — список PID в корневой cgroup
   # memory.max          — лимит памяти
   # cpu.max             — CPU квота
   # io.max              — I/O лимиты
   # user.slice/         — пользовательские cgroup
   # system.slice/       — системные сервисы
   # ...

   cat /sys/fs/cgroup/cgroup.controllers
   # cpuset cpu io memory hugetlb pids rdma misc
   ```

3. Иерархия systemd cgroups:
   ```bash
   systemd-cgls                         # дерево cgroup
   systemd-cgls /system.slice          # только системные сервисы
   systemd-cgtop                        # топ cgroup по потреблению ресурсов

   # Найти cgroup конкретного процесса
   cat /proc/$$/cgroup
   # 0::/user.slice/user-1000.slice/session-1.scope
   ```

4. Файлы контроллеров cgroup:
   ```bash
   # Для системного сервиса (например SSH):
   SSH_CGROUP=$(systemctl show ssh --property=ControlGroup | cut -d= -f2)
   echo "$SSH_CGROUP"
   ls "/sys/fs/cgroup${SSH_CGROUP}/"

   # Текущее потребление памяти:
   cat "/sys/fs/cgroup${SSH_CGROUP}/memory.current" 2>/dev/null
   # Лимит (если задан):
   cat "/sys/fs/cgroup${SSH_CGROUP}/memory.max" 2>/dev/null
   ```

### Задание 4. systemd + cgroups: управление ресурсами

1. Лимиты через `systemctl set-property` (временные):
   ```bash
   # Ограничить SSH до 64МБ RAM
   sudo systemctl set-property ssh MemoryMax=64M

   # Проверить
   systemctl show ssh --property=MemoryMax
   cat /sys/fs/cgroup$(systemctl show ssh --property=ControlGroup | cut -d= -f2)/memory.max

   # Сбросить
   sudo systemctl set-property ssh MemoryMax=infinity
   ```

2. `systemd-run` — запуск с ограничениями:
   ```bash
   # Запустить команду с ограничением CPU и памяти
   sudo systemd-run --scope \
     -p CPUQuota=50% \
     -p MemoryMax=128M \
     bash -c 'stress-ng --cpu 1 --timeout 10s' 2>/dev/null || \
   sudo systemd-run --scope \
     -p CPUQuota=50% \
     -p MemoryMax=128M \
     bash -c 'while true; do :; done'
   ```

3. Свойства cgroup в unit-файлах:
   ```ini
   [Service]
   # CPU
   CPUQuota=50%           # максимум 50% от одного ядра
   CPUShares=512          # относительный вес (1024 = default)

   # Память
   MemoryMax=256M         # жёсткий лимит (OOM kill)
   MemoryHigh=200M        # мягкий лимит (throttle)
   MemorySwapMax=0        # запретить swap для этого сервиса

   # I/O
   IOWeight=100           # относительный приоритет I/O
   IOReadBandwidthMax=/dev/sda 50M  # лимит чтения

   # Процессы
   TasksMax=50            # максимум потоков/процессов
   ```

4. Мониторинг потребления:
   ```bash
   systemctl status ssh   # MemoryCurrent, CPUUsageNSec в статусе
   systemd-cgtop -n 1     # снимок потребления cgroup
   ```

### Задание 5. Namespaces — концепция и практика

1. Просмотр namespaces процесса:
   ```bash
   ls -la /proc/$$/ns/
   # lrwxrwxrwx 1 alice alice 0 cgroup -> cgroup:[4026531835]
   # lrwxrwxrwx 1 alice alice 0 ipc    -> ipc:[4026531839]
   # lrwxrwxrwx 1 alice alice 0 mnt    -> mnt:[4026531840]
   # lrwxrwxrwx 1 alice alice 0 net    -> net:[4026531992]
   # lrwxrwxrwx 1 alice alice 0 pid    -> pid:[4026531836]
   # lrwxrwxrwx 1 alice alice 0 uts    -> uts:[4026531838]
   # lrwxrwxrwx 1 alice alice 0 user   -> user:[4026531837]

   # Сравни с другим процессом — одинаковые ID = один namespace
   ls -la /proc/1/ns/
   ```

2. PID namespace — зачем:
   ```bash
   # В PID namespace контейнер видит свои процессы с PID 1, 2, 3...
   # Снаружи (хост) эти же процессы имеют другие PID (напр. 12345, 12346...)
   
   # Docker-демо (если установлен):
   docker run -d --name test-ns alpine sleep 1000
   docker exec test-ns ps aux    # видит PID 1 (sleep)
   # На хосте:
   pgrep sleep   # другой PID
   docker stop test-ns; docker rm test-ns
   ```

3. Network namespace — изоляция сети:
   ```bash
   # Создать network namespace
   sudo ip netns add test-netns

   # Посмотреть список
   sudo ip netns list

   # Запустить команду в namespace (пустая сеть)
   sudo ip netns exec test-netns ip addr
   # 1: lo: <LOOPBACK> mtu 65536 — только loopback, нет eth0!

   # Создать veth-пару и связать namespace с хостом
   sudo ip link add veth0 type veth peer name veth1
   sudo ip link set veth1 netns test-netns
   sudo ip addr add 10.99.0.1/24 dev veth0
   sudo ip netns exec test-netns ip addr add 10.99.0.2/24 dev veth1
   sudo ip link set veth0 up
   sudo ip netns exec test-netns ip link set veth1 up
   sudo ip netns exec test-netns ip link set lo up

   # Проверь
   ping -c 1 10.99.0.2   # пинг в namespace
   sudo ip netns exec test-netns ping -c 1 10.99.0.1

   # Очистка
   sudo ip netns del test-netns
   ```

4. UTS namespace — изоляция hostname:
   ```bash
   # unshare запускает процесс в новом namespace
   sudo unshare --uts bash

   # Внутри нового namespace:
   hostname container-host   # изменить hostname
   hostname                  # container-host

   # В другом терминале:
   hostname                  # оригинальный hostname не изменился!

   exit  # выйти из namespace
   hostname  # исходный
   ```

### Задание 6. `unshare` и `nsenter`

1. `unshare` — создать новый namespace:
   ```bash
   # PID namespace
   sudo unshare --pid --fork --mount-proc bash
   ps aux   # видит только текущие процессы! PID 1 = bash
   exit

   # Mount namespace
   unshare --mount bash
   mount --bind /tmp /mnt   # видно только внутри
   mount | grep /mnt
   exit
   mount | grep /mnt  # уже нет
   ```

2. `nsenter` — войти в namespace существующего процесса:
   ```bash
   # Войти в namespace Docker-контейнера (если Docker установлен)
   docker run -d --name mybox alpine sleep 1000
   CONTAINER_PID=$(docker inspect --format '{{.State.Pid}}' mybox)

   sudo nsenter -t $CONTAINER_PID --pid --net --mount bash
   # Теперь ты внутри namespace контейнера
   ps aux
   ip addr
   ls /   # filesystem контейнера
   exit

   docker stop mybox; docker rm mybox
   ```

### Задание 7. Сравнение: контейнер vs VM

| Характеристика | Контейнер | Виртуальная машина |
|---------------|-----------|-------------------|
| Ядро | общее с хостом | собственное |
| Изоляция | namespaces + cgroups | аппаратная виртуализация |
| Накладные расходы | минимальные (~1-5%) | умеренные (~5-20%) |
| Время запуска | миллисекунды | секунды-минуты |
| Защита | слабее (общее ядро) | сильнее (полная изоляция) |
| Образ | десятки МБ | гигабайты |
| Снапшоты | layer-based | полный снимок диска |

**Когда контейнеры могут быть небезопасны:**
- Уязвимость ядра доступна всем контейнерам
- Misconfigured capabilities (cap_sys_admin)
- Privileged контейнеры = почти нет изоляции

### Задание 8. OOM Killer — управление нехваткой памяти

1. Как работает OOM Killer:
   - При нехватке памяти ядро выбирает процесс для завершения
   - Выбор основан на `oom_score` (больше = скорее убьют)
   - Логи в `dmesg` / `journalctl -k`

2. OOM в cgroup:
   ```bash
   # Если процесс превышает MemoryMax cgroup — убивается только он
   # Не вся система! Это и есть преимущество cgroup для изоляции

   # Посмотреть oom_score процесса
   cat /proc/$$/oom_score
   cat /proc/$$/oom_score_adj   # от -1000 (защита) до +1000 (первый кандидат)

   # Защитить процесс от OOM (только root)
   echo -1000 | sudo tee /proc/$$/oom_score_adj
   ```

3. Симуляция OOM (только в тестовой среде!):
   ```bash
   # Ограниченная cgroup через systemd-run (безопасно)
   systemd-run --scope -p MemoryMax=32M bash -c '
     python3 -c "
   import ctypes
   chunks = []
   try:
     while True:
       chunks.append(ctypes.create_string_buffer(1024*1024))
   except MemoryError:
     print(\"Python MemoryError caught\")
   "
   '
   # OOM убьёт только эту cgroup, система жива
   ```

4. Найти следы OOM в логах:
   ```bash
   dmesg -T | grep -i "oom\|killed process\|out of memory"
   journalctl -k | grep -i "oom\|killed process" | head -10
   ```

### Задание 9. Capabilities — тонкая настройка привилегий

1. Что такое capabilities:
   ```bash
   # Root в Linux — набор capabilities, а не один флаг
   # Процесс может иметь только нужные capabilities без полного root
   man 7 capabilities | head -50
   ```

2. Просмотр capabilities:
   ```bash
   # Capability текущего процесса
   grep Cap /proc/$$/status
   # CapInh: 0000000000000000   (inherited)
   # CapPrm: 0000000000000000   (permitted)
   # CapEff: 0000000000000000   (effective)
   # CapBnd: 000001ffffffffff   (bounding set)

   # Декодировать
   capsh --decode=000001ffffffffff

   # Capabilities конкретного бинаря
   getcap /usr/bin/ping 2>/dev/null
   getcap /usr/sbin/tcpdump 2>/dev/null
   ```

3. Назначение capability:
   ```bash
   # Дать программе возможность слушать порты < 1024 без root
   sudo setcap cap_net_bind_service=+ep /usr/local/bin/myapp
   getcap /usr/local/bin/myapp
   # /usr/local/bin/myapp = cap_net_bind_service+ep
   ```

### Задание 10. Мост к Docker

На основе изученного — объясни архитектуру контейнера:

```
docker run -m 256m --cpus=0.5 --name myapp alpine sh
                │          │
                │          └── CPUQuota=50% в cgroup
                └── MemoryMax=256m в cgroup

docker run --cap-drop=ALL --cap-add=NET_BIND_SERVICE myapp
                │                      │
                └── убрать все          └── вернуть только нужные capabilities

docker run --pid=host myapp
                └── не создавать PID namespace (видит все процессы хоста!)
```

Посмотри cgroups запущенного контейнера (если Docker установлен):
```bash
docker run -d -m 64m --name cg-demo alpine sleep 1000

# Найти cgroup контейнера
docker inspect cg-demo --format '{{.HostConfig.CgroupParent}}'
CONT_PID=$(docker inspect --format '{{.State.Pid}}' cg-demo)
cat /proc/$CONT_PID/cgroup

# Посмотреть лимиты в sysfs
CGROUP_PATH=$(cat /proc/$CONT_PID/cgroup | grep -o '/.*/cg-demo.*' | head -1)
cat "/sys/fs/cgroup${CGROUP_PATH}/memory.max" 2>/dev/null || \
cat "/sys/fs/cgroup/docker/$(docker inspect --format '{{.Id}}' cg-demo)/memory.max" 2>/dev/null

# Посмотреть namespaces
ls -la /proc/$CONT_PID/ns/

docker stop cg-demo; docker rm cg-demo
```

---

## Типичные ошибки

- **`ulimit -n` без изменения системного лимита** — увеличение сверх `/proc/sys/fs/file-max` не поможет.
- **`LimitNOFILE=65536` в unit-файле без `fs.file-max`** — системный лимит может быть ниже.
- **Не учитывать overhead cgroup** — каждая cgroup потребляет небольшое количество памяти ядра.
- **`--privileged` контейнер** — обходит почти всю изоляции cgroup/capabilities.
- **Редактирование `/sys/fs/cgroup/` напрямую** — systemd может перезаписать при следующей транзакции.

---

## Чекпоинты готовности

- [ ] Понимаю soft/hard limits и `ulimit -a`, умею менять в сессии
- [ ] Знаю, что для сервисов лимиты лучше задавать через systemd unit (`LimitNOFILE`)
- [ ] Умею читать `/proc/<PID>/limits` и `/proc/<PID>/cgroup`
- [ ] Знаю, где в sysfs смотреть cgroup v2 (memory.max, cpu.max)
- [ ] Понимаю 7 типов namespaces и зачем каждый нужен контейнеру
- [ ] Понимаю связь лимитов памяти cgroup и OOM killer
- [ ] Умею объяснить, как Docker использует namespaces + cgroups + capabilities
- [ ] Готов перейти к упражнениям по Docker (`../exercises-docker/`)
