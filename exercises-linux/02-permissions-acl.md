# 02. Права, владельцы, ACL

## Цель
Настраивать классические права UNIX, понимать `umask`, при необходимости использовать ACL; знать ограничения модели rwx.

---

## Теория

### Модель DAC (Discretionary Access Control)

Linux использует классическую UNIX-модель: каждый файл имеет **владельца** (user) и **группу** (group). Права (mode) задаются для трёх субъектов:

```
drwxr-xr-x   2  alice  devs   4096  Jan 15  docs/
^----------   ^  ^^^^^  ^^^^
|тип+права   кол-во   uid   gid
             ссылок
```

Девять бит прав делятся на три тройки: **u** (user/owner), **g** (group), **o** (others).

| Бит | На файл | На каталог |
|-----|---------|-----------|
| `r` | читать содержимое (`cat`) | читать список файлов (`ls`) |
| `w` | изменять содержимое | создавать/удалять файлы внутри |
| `x` | выполнять как программу | входить в каталог (`cd`) |

> **Важно:** удаление файла контролируется правом `w` на **каталог**, а не на сам файл!

### Восьмеричная запись

```
rwx = 4+2+1 = 7
r-x = 4+0+1 = 5
r-- = 4+0+0 = 4
--- = 0

chmod 755 dir   →  rwxr-xr-x  (владелец: всё; группа и остальные: r-x)
chmod 644 file  →  rw-r--r--  (владелец: чтение/запись; остальные: только чтение)
chmod 600 file  →  rw-------  (только владелец)
chmod 700 dir   →  rwx------  (только владелец может заходить)
```

### Специальные биты (четвёртая восьмеричная цифра)

| Бит | Восьмеричный | Применение | Эффект |
|-----|-------------|-----------|--------|
| SUID | 4000 | файл | при запуске процесс получает uid владельца файла (`passwd`, `sudo`) |
| SGID | 2000 | файл | процесс получает gid группы файла |
| SGID | 2000 | каталог | новые файлы наследуют группу каталога (удобно для team-share) |
| Sticky | 1000 | каталог | файл может удалить только его владелец (классика для `/tmp`) |

```bash
ls -ld /tmp           # drwxrwxrwt — т — sticky bit
ls -l /usr/bin/passwd # -rwsr-xr-x — s — SUID
```

### umask

`umask` — маска, **вычитаемая** из прав по умолчанию при создании файлов/каталогов:

```
Файл создаётся с базой:  666 (rw-rw-rw-)
Каталог создаётся с:     777 (rwxrwxrwx)
Итоговые права = база & ~umask

umask 022:
  файл:    666 & ~022 = 644 (rw-r--r--)
  каталог: 777 & ~022 = 755 (rwxr-xr-x)

umask 077:
  файл:    666 & ~077 = 600 (rw-------)
  каталог: 777 & ~077 = 700 (rwx------)
```

---

## Задания

### Задание 1. Базовая модель rwx

1. Создай рабочую директорию и файлы:
   ```bash
   mkdir -p /tmp/perm-lab && cd /tmp/perm-lab
   echo "note content" > note.txt
   mkdir incoming
   ls -la
   ```
2. Установи права:
   ```bash
   chmod 644 note.txt   # rw-r--r--
   chmod 755 incoming   # rwxr-xr-x
   ls -la
   ```
   Расшифруй каждую цифру: что значит `x` на каталоге vs на файле?

3. Создай скрипт и сделай исполняемым:
   ```bash
   echo '#!/bin/bash\necho "Hello from script"' > script.sh
   ./script.sh           # ошибка: Permission denied
   chmod +x script.sh    # или chmod 755 script.sh
   ./script.sh           # работает
   ```

4. Символьный `chmod` vs восьмеричный:
   ```bash
   chmod u+x file    # добавить x только владельцу
   chmod g-w file    # убрать w у группы
   chmod o=r file    # установить для остальных только r
   chmod a+r file    # добавить r всем (a = all)
   chmod u=rw,g=r,o= file  # задать явно для каждой группы
   ```

### Задание 2. Владелец и группа

1. Узнай своих uid/gid:
   ```bash
   id                   # uid=1000(alice) gid=1000(alice) groups=1000(alice),4(adm),27(sudo)
   id -u               # только uid
   id -gn              # только имя основной группы
   groups              # все группы
   ```

2. Смена владельца (нужен sudo для смены на другого пользователя):
   ```bash
   # Создай тестовый файл
   touch /tmp/testfile.txt
   ls -la /tmp/testfile.txt

   # Смени владельца на root
   sudo chown root /tmp/testfile.txt
   ls -la /tmp/testfile.txt

   # Смени обратно
   sudo chown $USER /tmp/testfile.txt

   # Смени владельца и группу одновременно
   sudo chown alice:devs /tmp/testfile.txt
   ```

3. `chgrp` — смена только группы:
   ```bash
   chgrp users /tmp/testfile.txt  # если ты в группе users
   ```
   Когда достаточно только смены группы? Когда файл должен быть доступен всей группе, но владелец не меняется.

4. Рекурсивная смена:
   ```bash
   sudo chown -R www-data:www-data /var/www/mysite/
   # Опасно: всегда проверяй путь перед -R
   ```

### Задание 3. Специальные биты

1. **Sticky bit** на `/tmp`:
   ```bash
   ls -ld /tmp   # drwxrwxrwt — 't' означает sticky+x, 'T' — sticky без x
   # Попробуй удалить чужой файл:
   sudo -u nobody touch /tmp/nobody-file
   rm /tmp/nobody-file   # Operation not permitted (если ты не root и не владелец)
   ```

2. **SGID на каталоге** — наследование группы:
   ```bash
   mkdir /tmp/team-dir
   sudo chgrp sudo /tmp/team-dir
   sudo chmod g+s /tmp/team-dir
   ls -ld /tmp/team-dir    # drwxr-sr-x — 's' в позиции x группы

   touch /tmp/team-dir/newfile.txt
   ls -la /tmp/team-dir/newfile.txt  # группа = sudo (унаследована от каталога!)
   ```

3. **SUID** — запуск с правами владельца:
   ```bash
   ls -l /usr/bin/passwd   # -rwsr-xr-x root — SUID, поэтому passwd может менять /etc/shadow
   ls -l /usr/bin/sudo     # тоже SUID root

   # Найди все SUID-файлы в системе (аудит безопасности)
   find / -perm -4000 -type f 2>/dev/null
   ```
   **Риск SUID:** если SUID-программа имеет уязвимость — атакующий получает права владельца файла.

### Задание 4. `umask`

1. Посмотри текущий umask:
   ```bash
   umask        # числовое значение (напр. 0022)
   umask -S     # символьное (напр. u=rwx,g=rx,o=rx)
   ```

2. Создай файл и каталог с текущим umask:
   ```bash
   umask           # запомни значение
   touch new-file.txt
   mkdir new-dir
   ls -la new-file.txt new-dir
   # Проверь: права файла = 666 & ~umask, каталога = 777 & ~umask
   ```

3. Временно измени umask в сессии:
   ```bash
   umask 077    # только владелец имеет доступ
   touch private.txt
   mkdir private-dir
   ls -la private.txt private-dir   # 600 и 700
   umask 022    # вернуть стандарт
   ```

4. **Постоянный umask** задаётся в `~/.bashrc`, `~/.profile` или `/etc/profile`.

### Задание 5. ACL — точечный доступ

Стандартная модель UNIX (u/g/o) не позволяет дать права конкретному второму пользователю без изменения группы. ACL решает это.

```bash
# Установи инструменты (Ubuntu/Debian)
sudo apt install acl

# Создай тестовый каталог
mkdir /tmp/acl-demo
touch /tmp/acl-demo/config.txt

# Посмотри текущий ACL
getfacl /tmp/acl-demo/config.txt
# user::rw-
# group::r--
# other::r--

# Дай конкретному пользователю права на чтение+запись
setfacl -m u:bob:rw /tmp/acl-demo/config.txt

# Дай группе только чтение
setfacl -m g:devs:r /tmp/acl-demo/config.txt

# Запрети конкретному пользователю (маска)
setfacl -m u:mallory:--- /tmp/acl-demo/config.txt

# Просмотр ACL
getfacl /tmp/acl-demo/config.txt

# Сброс всех ACL
setfacl -b /tmp/acl-demo/config.txt
```

Признак наличия ACL: знак `+` в конце строки `ls -la`:
```
-rw-rw-r--+  1 alice alice 0 Jan 15 config.txt
```

**Default ACL** — наследуется новыми файлами в каталоге:
```bash
setfacl -d -m u:bob:rw /tmp/acl-demo/   # -d = default
```

### Задание 6. Практический кейс: веб-каталог

Смоделируй типичную структуру веб-сервера:

```bash
mkdir -p /tmp/webapp/{public,config,logs,scripts}

# Веб-пользователь www-data должен читать public
echo "<html>Hello</html>" > /tmp/webapp/public/index.html
echo "DB_PASSWORD=s3cr3t" > /tmp/webapp/config/database.env
touch /tmp/webapp/logs/access.log

# Правильные права
chmod 644 /tmp/webapp/public/index.html   # все читают
chmod 600 /tmp/webapp/config/database.env # только владелец (деплой-юзер)
chmod 664 /tmp/webapp/logs/access.log     # владелец + группа могут писать
chmod 755 /tmp/webapp/public              # www-data может зайти
chmod 750 /tmp/webapp/config              # только владелец + группа

ls -laR /tmp/webapp
```

Объясни, почему `chmod -R 777` — антипаттерн:
- Любой локальный пользователь может изменить файлы
- Атакующий, получивший любой shell, получает доступ ко всему
- Нарушает принцип наименьших привилегий

### Задание 7. `sudo` и `/etc/sudoers`

1. Посмотри, что разрешено текущему пользователю:
   ```bash
   sudo -l
   # User alice may run the following commands on this-host:
   #     (ALL : ALL) ALL        <- полный sudo
   #     (root) NOPASSWD: /usr/bin/apt update  <- без пароля, только одна команда
   ```

2. Структура файла sudoers (только чтение!):
   ```bash
   sudo cat /etc/sudoers | grep -v '^#' | grep -v '^$'
   # Формат: user   host=(runas:runas) commands
   # alice  ALL=(ALL:ALL) ALL
   # %sudo  ALL=(ALL:ALL) ALL  <- % означает группу
   ```

3. **Всегда** редактировать через `visudo`:
   ```bash
   sudo visudo   # проверяет синтаксис перед сохранением
   # Ошибка синтаксиса в sudoers может заблокировать sudo навсегда!
   ```

4. Безопасные паттерны:
   ```bash
   # Дать право только на перезапуск nginx
   alice ALL=(root) NOPASSWD: /usr/bin/systemctl restart nginx

   # Дать группе devops право на kubectl
   %devops ALL=(root) /usr/bin/kubectl
   ```

### Задание 8. SELinux/AppArmor — MAC поверх DAC

1. Проверь статус:
   ```bash
   # Ubuntu/Debian — AppArmor:
   sudo aa-status
   sudo aa-status --enabled && echo "AppArmor включён"

   # RHEL/CentOS/Fedora — SELinux:
   getenforce    # Enforcing / Permissive / Disabled
   sestatus
   ```

2. DAC vs MAC:
   - **DAC** (Discretionary): права задаёт владелец файла, ОС доверяет его решению
   - **MAC** (Mandatory): права задаёт политика системы, владелец не может их обойти
   - AppArmor/SELinux добавляет ещё один уровень: даже root ограничен профилями

3. Пример AppArmor — nginx ограничен доступом только к своим директориям:
   ```bash
   cat /etc/apparmor.d/usr.sbin.nginx 2>/dev/null | head -30
   ```

### Задание 9. Типичные ошибки

1. **«Permission denied» при `./script`** — три причины:
   - Нет бита `x`: `chmod +x script.sh`
   - Неправильный shebang (`#!/usr/bin/python3` а python3 не установлен)
   - Файл на ФС, смонтированной с `noexec` (например, `/tmp`)

2. **Не можешь удалить файл** — хотя `w` на каталоге есть у группы:
   - Удаление файла требует `w` на каталог **и** (если включён sticky bit) быть владельцем файла или каталога
   - Проверь: `ls -ld каталог` — есть ли sticky (`t`)?

3. **Права на каталог без `x`**:
   ```bash
   chmod 644 /tmp/mydir      # r--r--r-- на каталоге
   ls /tmp/mydir             # OK: список читается (r)
   cd /tmp/mydir             # FAIL: нет x, войти нельзя
   cat /tmp/mydir/file.txt   # FAIL: нет x, путь не разрешается
   ```

### Задание 10. Мини-тест: таблица прав

Заполни таблицу — какие биты нужны для операции:

| Операция | На файл | На каталог |
|----------|---------|-----------|
| Прочитать содержимое файла (`cat`) | `r` на файл | `x` на все каталоги пути |
| Записать в файл (`echo > file`) | `w` на файл | `x` на каталог |
| Удалить файл | — | `w`+`x` на каталог (sticky: ещё быть владельцем) |
| Перечислить файлы (`ls`) | — | `r` на каталог |
| Войти в каталог (`cd`) | — | `x` на каталог |
| Создать файл в каталоге | — | `w`+`x` на каталог |
| Выполнить файл (`./script`) | `x` на файл | `x` на каталог |

---

## Типичные ошибки

- **`chmod 777` "для простоты"** — никогда так не делать в production; используй минимально необходимые права.
- **`chown -R` на неправильный путь** — всегда `echo chown -R ...` перед реальным запуском.
- **Sudo без ограничений** — `%sudo ALL=(ALL:ALL) ALL` в production даёт полный root. Ограничивай командами.
- **Забытый SUID на shell** — `find / -perm -4000 2>/dev/null` покажет все SUID-бинари. Лишние — убрать.

---

## Чекпоинты готовности

- [ ] Расшифровываю `chmod` в восьмеричном и символьном виде
- [ ] Понимаю, что `x` на каталоге — это разрешение входа и разрешения пути (path resolution)
- [ ] Понимаю `umask` и наследование прав при создании файлов
- [ ] Знаю sticky bit, setgid, риски SUID
- [ ] Могу выдать точечный доступ через ACL (`setfacl`/`getfacl`)
- [ ] Объясняю роль sudo и MAC (AppArmor/SELinux) на высоком уровне
- [ ] Знаю, что удаление файла контролируется правом на **каталог**, а не на файл
- [ ] Умею проводить аудит SUID-файлов через `find`
