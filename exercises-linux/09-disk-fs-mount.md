# 09. Диски, файловые системы, монтирование

## Цель
Понимать блочные устройства, разделы, создание ФС, `fstab`, swap; осторожно работать с дисками на тестовой VM.

---

## Теория

### Иерархия хранилищ

```
Физический/виртуальный диск
    │
    ├── Таблица разделов (MBR или GPT)
    │       │
    │       ├── /dev/sda1   ← блочное устройство раздела
    │       ├── /dev/sda2
    │       └── /dev/sda3
    │
    └── Файловая система (ext4, xfs, btrfs...)
            │
            └── VFS (Virtual File System) ← единый интерфейс ядра
                    │
                    └── Точка монтирования (/, /home, /mnt/data...)
```

### Схемы разметки

| Схема | Макс. дисков | Макс. разделов | Загрузка UEFI |
|-------|-------------|---------------|---------------|
| MBR | 2 ТБ | 4 primary (или 3+1 extended с logical) | Нет |
| GPT | 9.4 ЗБ | 128 | Да |

### Популярные файловые системы

| ФС | Особенности | Где используется |
|----|------------|-----------------|
| ext4 | зрелая, журналирующая, стабильная | большинство Linux-серверов |
| xfs | высокая производительность, журналирующая, большие файлы | RHEL, CentOS, серверы БД |
| btrfs | CoW, снапшоты, сжатие, RAID | Fedora, openSUSE, NAS |
| zfs | CoW, снапшоты, пулы, контрольные суммы | FreeBSD, TrueNAS, высокая надёжность |
| tmpfs | в RAM, сбрасывается при перезагрузке | `/tmp`, `/run` |
| vfat/FAT32 | совместимость с Windows | ESP (EFI System Partition), USB |

### UUID vs имя устройства

```bash
/dev/sda1  ← имя зависит от порядка обнаружения (может меняться!)
UUID=xxxx  ← уникальный, не меняется при перестановке дисков
LABEL=xxx  ← удобен для чтения, но может дублироваться
```

**Всегда** используй UUID в `/etc/fstab` для надёжности.

---

## Задания

> **Безопасность:** все операции с дисками выполняй только на тестовой VM или с файл-образами loop-устройств. Ошибка в команде `mkfs` или `dd` может безвозвратно уничтожить данные.

### Задание 1. Обзор блочных устройств

1. `lsblk` — дерево устройств:
   ```bash
   lsblk          # базовый вид: NAME, MAJ:MIN, RM, SIZE, RO, TYPE, MOUNTPOINT
   lsblk -f       # с FSTYPE и UUID
   lsblk -o NAME,TYPE,SIZE,FSTYPE,MOUNTPOINT,UUID  # выбор колонок
   lsblk -p       # полные пути (/dev/sda вместо sda)
   ```

   Расшифровка TYPE:
   - `disk` — физический/виртуальный диск
   - `part` — раздел
   - `lvm` — LVM logical volume
   - `loop` — loop-устройство (файл как диск)
   - `raid1` — RAID-массив

2. `blkid` — UUID и типы:
   ```bash
   sudo blkid                    # все устройства
   sudo blkid /dev/sda1          # конкретное
   sudo blkid -t TYPE=ext4       # фильтр по типу
   ```

3. Информация об устройстве:
   ```bash
   # Размер диска
   sudo fdisk -l /dev/sda 2>/dev/null | head -5
   sudo blockdev --getsize64 /dev/sda   # в байтах

   # Физические характеристики (RPM, SSD/HDD)
   sudo hdparm -I /dev/sda 2>/dev/null | head -30
   cat /sys/block/sda/queue/rotational   # 0 = SSD, 1 = HDD
   ```

4. `/proc/partitions` и `/sys/block/`:
   ```bash
   cat /proc/partitions              # список разделов ядра
   ls /sys/block/                    # все блочные устройства
   cat /sys/block/sda/stat          # статистика I/O
   ```

### Задание 2. Работа с loop-устройствами (безопасно!)

Loop-устройство позволяет работать с файлом как с блочным устройством — идеально для учебных целей.

1. Создай файл-образ:
   ```bash
   # dd: записать 200 МБ нулей
   dd if=/dev/zero of=~/test-disk.img bs=1M count=200 status=progress
   ls -lh ~/test-disk.img
   ```

2. Создай loop-устройство:
   ```bash
   sudo losetup -fP ~/test-disk.img   # -f = найти свободное, -P = сканировать разделы
   sudo losetup -a                    # посмотреть все loop-устройства
   LOOP=$(sudo losetup -j ~/test-disk.img | cut -d: -f1)
   echo "Используем: $LOOP"           # например /dev/loop0
   ```

3. Разметка (parted — рекомендуется):
   ```bash
   sudo parted "$LOOP" --script \
     mklabel gpt \
     mkpart primary ext4 1MiB 100MiB \
     mkpart primary ext4 100MiB 190MiB \
     print
   ```

   Или через `fdisk` (интерактивно):
   ```bash
   sudo fdisk "$LOOP"
   # n → p → 1 → Enter → +100M → n → p → 2 → Enter → Enter → w
   ```

4. Проверь разделы:
   ```bash
   lsblk "$LOOP"
   # loop0
   # ├─loop0p1  100M
   # └─loop0p2   90M
   ```

5. Освобождение loop-устройства:
   ```bash
   sudo losetup -d "$LOOP"   # отсоединить
   sudo losetup -a           # проверить что исчезло
   ```

### Задание 3. Создание и монтирование файловых систем

1. Создай ext4 на первом разделе:
   ```bash
   sudo losetup -fP ~/test-disk.img
   LOOP=$(sudo losetup -j ~/test-disk.img | cut -d: -f1)

   sudo mkfs.ext4 -L "test-data" "${LOOP}p1"
   # mke2fs 1.47.0: creating filesystem...
   # Filesystem label: test-data
   # Block size=4096
   ```

2. Создай xfs на втором:
   ```bash
   sudo mkfs.xfs -L "test-xfs" "${LOOP}p2"
   ```

3. Монтирование:
   ```bash
   sudo mkdir -p /mnt/test-ext4 /mnt/test-xfs

   sudo mount "${LOOP}p1" /mnt/test-ext4
   sudo mount "${LOOP}p2" /mnt/test-xfs

   # Проверка
   df -hT /mnt/test-ext4 /mnt/test-xfs
   mount | grep /mnt/test
   ```

4. Опции монтирования:
   ```bash
   # Только чтение
   sudo mount -o ro "${LOOP}p1" /mnt/test-ext4

   # noexec — нельзя запускать файлы (безопаснее для /tmp)
   sudo mount -o noexec,nosuid,nodev /dev/sda3 /data

   # Ремонтировать с другими опциями (без умонтирования)
   sudo mount -o remount,rw /mnt/test-ext4
   ```

5. Размонтирование:
   ```bash
   sudo umount /mnt/test-ext4   # или umount -l (lazy) для занятой ФС
   sudo umount /mnt/test-xfs

   # Если "device is busy":
   sudo lsof +f -- /mnt/test-ext4   # кто использует
   sudo fuser -v /mnt/test-ext4     # альтернатива
   ```

### Задание 4. `/etc/fstab` — постоянное монтирование

1. Структура `/etc/fstab`:
   ```bash
   cat /etc/fstab
   # <device>           <mountpoint> <fstype> <options>     <dump> <pass>
   # UUID=xxxxx         /            ext4     errors=remount-ro 0    1
   # UUID=yyyyy         /boot/efi    vfat     umask=0077    0    1
   # /swapfile          none         swap     sw            0    0
   ```

   | Поле | Описание |
   |------|---------|
   | device | UUID=.., LABEL=.., /dev/xxx, путь |
   | mountpoint | `/`, `/home`, `none` (для swap) |
   | fstype | ext4, xfs, btrfs, vfat, swap, tmpfs |
   | options | defaults, ro, noexec, nosuid, noatime |
   | dump | 0 = не бэкапить через dump |
   | pass | 0 = не проверять fsck; 1 = root (первый); 2 = остальные |

2. Добавь запись для loop-устройства (учебный пример):
   ```bash
   # Получи UUID раздела
   sudo blkid "${LOOP}p1"
   # /dev/loop0p1: LABEL="test-data" UUID="aaaa-bbbb-..." TYPE="ext4"

   # Сделай бэкап fstab!
   sudo cp /etc/fstab /etc/fstab.bak.$(date +%Y%m%d)

   # Добавь запись (ТОЛЬКО на учебной VM!)
   # echo "UUID=xxxx /mnt/test-ext4 ext4 defaults,noatime 0 2" | sudo tee -a /etc/fstab
   ```

3. Проверка без перезагрузки:
   ```bash
   sudo mount -a              # смонтировать всё из fstab (не смонтированное)
   sudo findmnt --verify      # проверить все записи fstab на корректность
   ```

4. Типичные опции:
   ```bash
   defaults   = rw,suid,dev,exec,auto,nouser,async
   noatime    = не обновлять access time (улучшает производительность SSD)
   relatime   = обновлять atime только если он старше mtime (компромисс)
   noexec     = запрет выполнения (для данных и /tmp)
   nosuid     = игнорировать SUID/SGID биты
   ```

### Задание 5. Swap

1. Просмотр текущего swap:
   ```bash
   swapon --show           # активный swap
   free -h                 # RAM + swap
   cat /proc/swaps         # детали
   vmstat -s | grep swap   # статистика
   ```

2. Создание swap-файла:
   ```bash
   # Создать файл (dd или fallocate — быстрее)
   sudo fallocate -l 512M /swapfile
   # или: sudo dd if=/dev/zero of=/swapfile bs=1M count=512

   # Права (важно! swap-файл не должен читаться другими)
   sudo chmod 600 /swapfile

   # Форматировать как swap
   sudo mkswap /swapfile

   # Активировать
   sudo swapon /swapfile
   swapon --show   # проверить

   # Для постоянного монтирования в fstab:
   # /swapfile  none  swap  sw  0 0
   ```

3. `swappiness` — настройка агрессивности swap:
   ```bash
   cat /proc/sys/vm/swappiness   # текущее (60 по умолчанию)
   # 0  = использовать swap только при нехватке RAM
   # 60 = начинать swap при 40% свободной RAM
   # 100 = активно использовать swap

   # Временное изменение
   sudo sysctl vm.swappiness=10

   # Постоянное (в /etc/sysctl.conf или /etc/sysctl.d/)
   echo "vm.swappiness=10" | sudo tee /etc/sysctl.d/99-swappiness.conf
   sudo sysctl -p /etc/sysctl.d/99-swappiness.conf
   ```

4. Деактивация:
   ```bash
   sudo swapoff /swapfile   # деактивировать (переносит данные в RAM)
   sudo rm /swapfile        # удалить файл
   ```

### Задание 6. Расширенная информация о ФС

1. Информация о ext4-ФС:
   ```bash
   sudo tune2fs -l /dev/sda1 | head -30
   # Filesystem volume name: /
   # Last mounted on:        /
   # Filesystem created:     ...
   # Last mount time:        ...
   # Block count:            ...
   # Block size:             4096
   # Inode count:            ...
   # Free inodes:            ...
   ```

2. Изменение параметров ext4:
   ```bash
   # Изменить метку тома (на немонтированной ФС)
   sudo tune2fs -L "new-label" /dev/sda1

   # Включить/выключить журналирование (только размонтированная!)
   sudo tune2fs -O ^has_journal /dev/loop0p1  # выключить
   sudo tune2fs -O has_journal /dev/loop0p1   # включить
   ```

3. Inode — исчерпание:
   ```bash
   df -i /        # inode usage
   # Если IUse% близко к 100% — нельзя создавать новые файлы
   # Даже если место на диске есть!

   # Найти каталоги с огромным количеством мелких файлов
   find / -xdev -printf '%h\n' 2>/dev/null | sort | uniq -c | sort -rn | head -20
   ```

### Задание 7. LVM — Logical Volume Manager

1. Концепция:
   ```
   Физические диски/разделы (PV — Physical Volumes)
       │ pvcreate /dev/sdb
       ▼
   Volume Group (VG — пул хранилища)
       │ vgcreate myvg /dev/sdb
       ▼
   Logical Volumes (LV — виртуальные разделы)
       │ lvcreate -L 20G -n data myvg
       ▼
   Файловая система на /dev/myvg/data
   ```

2. Преимущества LVM:
   - Расширение тома без перезагрузки (`lvextend`)
   - Снапшоты для резервного копирования
   - Объединение нескольких дисков в один пул
   - Перемещение данных между дисками

3. Базовые команды (на тестовой системе):
   ```bash
   pvs    # Physical Volumes
   vgs    # Volume Groups
   lvs    # Logical Volumes

   pvdisplay    # подробно
   vgdisplay
   lvdisplay
   ```

4. Расширение логического тома:
   ```bash
   # Расширить LV на 10GB (если есть свободное место в VG)
   sudo lvextend -L +10G /dev/myvg/data

   # Расширить файловую систему ext4
   sudo resize2fs /dev/myvg/data

   # Для xfs (только онлайн расширение, не уменьшение):
   sudo xfs_growfs /mnt/data
   ```

### Задание 8. Проверка и восстановление ФС

1. `fsck` — проверка целостности:
   ```bash
   # НИКОГДА не запускай fsck на смонтированной ФС (кроме RO)!
   sudo umount /mnt/test-ext4

   # Проверить без исправлений (-n = dry-run)
   sudo fsck -n /dev/loop0p1

   # Автоматически исправить (-y = yes to all)
   sudo fsck -y /dev/loop0p1

   # Для root ФС — только в single-user mode или с initramfs
   # В fstab pass=1 означает проверка root в первую очередь
   ```

2. Принудительная проверка ext4 при следующей загрузке:
   ```bash
   sudo tune2fs -C 0 /dev/sda1    # сброс счётчика монтирований
   sudo tune2fs -c 1 /dev/sda1    # проверять после каждого монтирования
   # или создать файл:
   sudo touch /forcefsck          # некоторые дистрибутивы
   ```

3. `smartctl` — проверка состояния диска (S.M.A.R.T.):
   ```bash
   sudo apt install smartmontools
   sudo smartctl -a /dev/sda | head -30   # полная информация
   sudo smartctl -t short /dev/sda        # запустить тест
   sudo smartctl -l selftest /dev/sda     # результаты тестов
   # Показатели для мониторинга:
   # Reallocated_Sector_Ct  — перемещённые сектора (должно быть 0)
   # Pending_Sector_Count   — ожидающие переназначения
   # Uncorrectable_Error    — неисправимые ошибки
   ```

### Задание 9. Производительность и мониторинг I/O

1. `iostat` — статистика I/O:
   ```bash
   sudo apt install sysstat
   iostat -xz 1 5          # расширенный, интервал 1с, 5 раз
   # r/s, w/s      — операций чтения/записи в секунду
   # rkB/s, wkB/s  — байт в секунду
   # await         — среднее время ожидания операции (мс)
   # %util         — занятость устройства (100% = насыщение)
   ```

2. `iotop` — топ процессов по I/O:
   ```bash
   sudo apt install iotop
   sudo iotop -o    # только процессы с активным I/O
   ```

3. `dstat` — обобщённая статистика:
   ```bash
   sudo apt install dstat
   dstat -cdngy    # cpu, disk, net, page, system — каждую секунду
   ```

4. `/proc/diskstats` — сырые данные ядра:
   ```bash
   cat /proc/diskstats | grep sda
   # поля: reads_completed, reads_merged, sectors_read, time_reading,
   #       writes_completed, writes_merged, sectors_written, time_writing, ...
   ```

### Задание 10. Безопасность и чеклист

**Checkllist "до форматирования":**

```bash
# 1. Убедись что работаешь с правильным устройством
lsblk -f       # визуально проверь

# 2. Проверь точку монтирования
mount | grep /dev/sdX

# 3. Сделай бэкап таблицы разделов (GPT)
sudo sgdisk --backup=/tmp/partition-backup.bin /dev/sda

# 4. Никогда не форматируй prod без двойной проверки
echo "Буду форматировать: $DEVICE"
read -r -p "Точно? Введи YES: " confirm
[[ "$confirm" == "YES" ]] || { echo "Отменено"; exit 1; }
```

**Типичные ситуации "device is busy":**

```bash
# Найди кто держит устройство
sudo fuser -mv /mnt/data
sudo lsof +f -- /mnt/data

# Убить процессы (осторожно!)
sudo fuser -k /mnt/data

# Lazy umount (отсоединить сразу, завершить когда освободится)
sudo umount -l /mnt/data
```

---

## Типичные ошибки

- **`mkfs` без двойной проверки устройства** — безвозвратная потеря данных.
- **Имя устройства (`/dev/sda`) в fstab вместо UUID** — может измениться при перестановке дисков.
- **`fsck` на смонтированной ФС** — повреждение файловой системы.
- **Swap-файл с разрешениями 644** — информация из памяти доступна другим пользователям.
- **Забыть `losetup -d`** — loop-устройства остаются после перезагрузки (по умолчанию), расходуют ресурсы.

---

## Чекпоинты готовности

- [ ] Читаю `lsblk -f` и понимаю UUID, FSTYPE, MOUNTPOINT
- [ ] Умею создать loop-устройство из файла-образа для безопасных экспериментов
- [ ] Умею создать ФС (`mkfs.ext4`, `mkfs.xfs`) и смонтировать вручную
- [ ] Понимаю роль `/etc/fstab` и всегда использую UUID (не имена устройств)
- [ ] Умею создать swap-файл с правильными правами
- [ ] Знаю основы LVM: PV → VG → LV и зачем они нужны
- [ ] Знаю как найти процесс при "device is busy" перед `umount`
- [ ] Понимаю риски работы с блочными устройствами и следую чеклисту
