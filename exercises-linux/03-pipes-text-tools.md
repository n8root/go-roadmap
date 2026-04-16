# 03. Потоки, пайпы, инструменты для текста

## Цель
Уверенно использовать stdin/stdout/stderr, пайпы, подстановки и классические утилиты `grep`, `sed`, `awk`, `cut`, `sort`, `uniq`.

---

## Теория

### Стандартные потоки

| Поток | Номер (fd) | Описание |
|-------|-----------|----------|
| stdin | 0 | ввод (по умолчанию — клавиатура) |
| stdout | 1 | стандартный вывод |
| stderr | 2 | поток ошибок |

```
       ┌─────────┐
stdin  │         │ stdout
──────►│ команда ├──────►
  (0)  │         │  (1)
       └────┬────┘
            │ stderr
            ▼ (2)
```

### Редиректы

```bash
cmd > file          # stdout → file (перезапись)
cmd >> file         # stdout → file (дозапись)
cmd 2> file         # stderr → file
cmd 2>> file        # stderr → file (дозапись)
cmd > file 2>&1     # stdout+stderr → file (порядок важен!)
cmd &> file         # то же самое, bash-синтаксис
cmd 2>/dev/null     # подавить stderr
cmd > /dev/null 2>&1  # подавить всё
```

**Порядок важен!** `cmd 2>&1 > file` ≠ `cmd > file 2>&1`:
- `cmd > file 2>&1` — сначала stdout на file, потом stderr туда же
- `cmd 2>&1 > file` — сначала stderr на текущий stdout (экран), потом stdout на file

### Пайп (|)

Пайп соединяет **stdout** одной команды с **stdin** следующей. Каждая команда в пайпе работает в своём процессе параллельно, буферизация регулируется OS (pipe buffer обычно 64 КБ).

```bash
ls -la | grep "^-" | sort -k5 -rn | head -5
```

**SIGPIPE:** когда читатель закрывает конец пайпа, писатель получает SIGPIPE и обычно завершается. Именно поэтому `yes | head -3` не зависает бесконечно.

**Exit code пайпа** — код последней команды (по умолчанию в bash). Для проверки всех:
```bash
set -o pipefail   # пайп упадёт, если любая команда провалится
```

---

## Задания

### Задание 1. Редиректы

1. Базовые редиректы:
   ```bash
   echo "first line" > /tmp/out.txt
   echo "second line" >> /tmp/out.txt
   cat /tmp/out.txt
   ```

2. Направь stderr в файл:
   ```bash
   ls /nonexistent 2> /tmp/err.log
   cat /tmp/err.log
   ```

3. Объедини stdout и stderr:
   ```bash
   ls /etc /nonexistent > /tmp/all.log 2>&1
   cat /tmp/all.log   # смешаны строки из stdout и stderr
   ```

4. Here-doc — создай многострочный файл без редактора:
   ```bash
   cat <<'EOF' > /tmp/config.txt
   host=localhost
   port=5432
   user=alice
   EOF
   cat /tmp/config.txt
   ```
   Кавычки вокруг `EOF` отключают подстановки (`$VAR`, backticks) внутри here-doc.

5. Here-string — краткий вариант:
   ```bash
   base64 <<< "hello world"
   grep "foo" <<< "foobar"
   ```

6. Process substitution (bash):
   ```bash
   diff <(ls /etc) <(ls /usr/etc 2>/dev/null)
   # Сравнивает вывод двух команд как будто это файлы
   ```

### Задание 2. Пайпы и bufer/SIGPIPE

1. Быстрый конец пайпа:
   ```bash
   seq 1 1000000 | head -5
   # seq завершается с SIGPIPE когда head закрывает конец трубы
   ```

2. Проверь exit codes в пайпе:
   ```bash
   false | true
   echo $?      # 0 — код последней команды

   set -o pipefail
   false | true
   echo $?      # 1 — pipefail: берёт ненулевой код

   set +o pipefail  # выключить
   ```

3. `PIPESTATUS` — массив кодов всех команд:
   ```bash
   ls /etc | grep ssh | wc -l
   echo "${PIPESTATUS[@]}"   # напр: 0 0 0
   ```

4. Задержки в пайпе и буферизация:
   ```bash
   # unbuffer (из expect) или stdbuf для отключения буферизации
   stdbuf -oL tail -f /var/log/syslog | grep --line-buffered "ERROR"
   ```

### Задание 3. `grep` — поиск в тексте

```bash
# Базовый синтаксис: grep [опции] шаблон [файл...]
grep "pattern" file.txt
command | grep "pattern"
```

| Флаг | Значение |
|------|----------|
| `-i` | игнорировать регистр |
| `-v` | инвертировать (показать НЕ совпадающие) |
| `-r` / `-R` | рекурсивно по каталогам |
| `-l` | только имена файлов (не строки) |
| `-n` | показывать номер строки |
| `-c` | считать совпадения |
| `-A N` | N строк после совпадения (after) |
| `-B N` | N строк до (before) |
| `-C N` | N строк до и после (context) |
| `-E` | расширенные регулярки (ERE) |
| `-F` | фиксированная строка (не regex) |
| `-w` | целое слово |
| `-o` | только совпадающая часть |

1. Поиск с контекстом:
   ```bash
   grep -n "localhost" /etc/hosts
   grep -rn "PermitRootLogin" /etc/ssh/ 2>/dev/null
   grep -C 3 "error" /var/log/syslog | head -20
   ```

2. Регулярные выражения:
   ```bash
   # IPv4-адрес (упрощённо)
   echo -e "192.168.1.1\nnot-ip\n10.0.0.255" | grep -E '^([0-9]{1,3}\.){3}[0-9]{1,3}$'

   # Строки, начинающиеся не с #
   grep -v '^#' /etc/ssh/sshd_config | grep -v '^$'

   # Слово целиком
   grep -w "root" /etc/passwd
   ```

3. `rg` (ripgrep) — современная альтернатива:
   ```bash
   sudo apt install ripgrep   # или apt install ripgrep
   rg "TODO" ~/Projects/      # быстрее, умнее с gitignore
   rg -t go "func main"       # только Go-файлы
   ```

### Задание 4. `cut`, `sort`, `uniq`

1. Создай тестовый CSV:
   ```bash
   cat <<'EOF' > /tmp/users.csv
   alice,engineering,95000
   bob,marketing,72000
   carol,engineering,88000
   dave,marketing,81000
   eve,engineering,92000
   EOF
   ```

2. `cut` — извлечь колонки:
   ```bash
   cut -d, -f1 /tmp/users.csv     # только имена
   cut -d, -f2,3 /tmp/users.csv   # отдел и зарплата
   cut -c1-5 /tmp/users.csv       # первые 5 символов каждой строки
   ```

3. `sort` — сортировка:
   ```bash
   sort /tmp/users.csv                   # лексикографически по первому полю
   sort -t, -k3 -n /tmp/users.csv        # числово по 3-му полю (зарплата)
   sort -t, -k3 -rn /tmp/users.csv       # убывающий порядок
   sort -t, -k2,2 -k3,3rn /tmp/users.csv # сначала по отделу, внутри по зарплате убыв
   sort -u /tmp/users.csv                # убрать дубли
   ```

4. `uniq` — убрать/подсчитать дубликаты (входные данные должны быть sorted!):
   ```bash
   cut -d, -f2 /tmp/users.csv | sort | uniq -c | sort -rn
   # выход:
   #   3 engineering
   #   2 marketing
   ```

5. Топ IP из лог-файла:
   ```bash
   # Сгенерируй тестовый лог
   cat <<'EOF' > /tmp/access.log
   192.168.1.1 GET /index.html 200
   10.0.0.5 GET /api/v1 404
   192.168.1.1 POST /login 200
   192.168.1.1 GET /profile 200
   10.0.0.5 GET /robots.txt 200
   EOF

   # Топ IP
   awk '{print $1}' /tmp/access.log | sort | uniq -c | sort -rn | head -5
   ```

### Задание 5. `sed` — потоковый редактор

```bash
# Синтаксис: sed 's/pattern/replacement/flags' file
```

1. Базовые замены:
   ```bash
   echo "Hello World" | sed 's/World/Linux/'
   echo "aaa bbb aaa" | sed 's/aaa/xxx/'    # только первое вхождение
   echo "aaa bbb aaa" | sed 's/aaa/xxx/g'   # все вхождения (global)
   echo "Hello World" | sed 's/[aeiou]/_/g' # регулярки
   ```

2. Удаление строк:
   ```bash
   sed '/^$/d' file.txt         # удалить пустые строки
   sed '/^#/d' /etc/ssh/sshd_config  # удалить комментарии
   sed '1,5d' file.txt          # удалить строки 1-5
   sed '$d' file.txt            # удалить последнюю строку
   ```

3. Вставка/добавление строк:
   ```bash
   sed '1i # Generated config' file.txt    # вставить строку перед 1-й
   sed '$a # End of config' file.txt       # добавить строку в конец
   sed '/pattern/a inserted line' file.txt # добавить после совпадения
   ```

4. `sed -i` — редактирование на месте (опасно!):
   ```bash
   # Всегда делай бэкап!
   sed -i.bak 's/old/new/g' file.txt   # бэкап в file.txt.bak
   # Без бэкапа:
   sed -i 's/old/new/g' file.txt

   # Почему опасно с симлинками: sed -i создаёт новый файл,
   # ломает жёсткие ссылки и симлинки на оригинал
   ```

5. Адресация по регулярке:
   ```bash
   # Заменить только в строках содержащих "ERROR"
   sed '/ERROR/s/localhost/127.0.0.1/g' /tmp/log.txt
   # Вывести строки между двумя паттернами (аналог grep -A)
   sed -n '/START/,/END/p' file.txt
   ```

### Задание 6. `awk` — структурированная обработка

```bash
# Синтаксис: awk 'BEGIN{init} /pattern/{action} END{final}' file
# $0 = вся строка, $1 = первое поле, $NF = последнее поле, NR = номер строки
```

1. Базовые операции:
   ```bash
   # Вывести второе поле
   awk '{print $2}' /tmp/users.csv
   # С разделителем запятая
   awk -F, '{print $1, $3}' /tmp/users.csv

   # Форматированный вывод
   awk -F, '{printf "%-10s %s\n", $1, $3}' /tmp/users.csv
   ```

2. Фильтрация:
   ```bash
   # Строки где зарплата > 85000
   awk -F, '$3 > 85000' /tmp/users.csv

   # Строки где отдел = engineering
   awk -F, '$2 == "engineering"' /tmp/users.csv
   ```

3. Агрегация:
   ```bash
   # Сумма зарплат
   awk -F, '{sum += $3} END {print "Total:", sum}' /tmp/users.csv

   # Средняя зарплата по отделу
   awk -F, '{sum[$2]+=$3; count[$2]++} END {for(d in sum) print d, sum[d]/count[d]}' /tmp/users.csv
   ```

4. Счётчик строк и условия:
   ```bash
   # Напечатать номер строки и содержимое
   awk '{print NR": "$0}' /tmp/users.csv

   # Пропустить заголовок (первую строку)
   awk 'NR>1 {print}' /tmp/users.csv

   # Обработать только определённые строки
   awk 'NR>=2 && NR<=4 {print}' /tmp/users.csv
   ```

### Задание 7. `xargs` — передача аргументов

1. Базовое использование:
   ```bash
   echo "file1 file2 file3" | xargs ls -la
   find /tmp -name "*.txt" | xargs wc -l
   ```

2. Почему `-0` / `--null` важен для имён файлов с пробелами:
   ```bash
   # Создай файл с пробелом
   touch "/tmp/my file.txt"

   # Без -0 — сломается на пробеле
   find /tmp -name "*.txt" | xargs ls    # ошибка: "my" и "file.txt" как отдельные аргументы

   # Правильно: print0 + xargs -0
   find /tmp -name "*.txt" -print0 | xargs -0 ls -la
   ```

3. Параллельное выполнение:
   ```bash
   # -P N — N параллельных процессов
   find . -name "*.log" -print0 | xargs -0 -P 4 gzip
   ```

4. `-n` — максимум N аргументов за раз:
   ```bash
   echo "a b c d e f" | xargs -n2 echo
   # a b
   # c d
   # e f
   ```

5. `-I {}` — замена по шаблону:
   ```bash
   find /tmp -name "*.bak" | xargs -I {} mv {} {}.old
   cat servers.txt | xargs -I {} ssh {} "uptime"
   ```

### Задание 8. `tee` и наблюдение за пайпом

1. Одновременно экран и файл:
   ```bash
   # Без tee:
   make build > /tmp/build.log 2>&1       # нет вывода на экран

   # С tee:
   make build 2>&1 | tee /tmp/build.log  # и экран, и файл
   ```

2. `tee -a` — дозапись в файл (не перезапись):
   ```bash
   echo "line 1" | tee -a /tmp/combined.log
   echo "line 2" | tee -a /tmp/combined.log
   ```

3. Несколько получателей:
   ```bash
   command | tee file1.log file2.log | grep ERROR
   ```

4. `pv` — прогресс передачи данных:
   ```bash
   sudo apt install pv
   cat largefile.tar.gz | pv | tar xzf - -C /tmp/dest/
   ```

### Задание 9. Переменные и кавычки в bash

1. Разница кавычек:
   ```bash
   VAR="hello world"
   echo $VAR       # hello world (word splitting!)
   echo "$VAR"     # hello world (одна строка)
   echo '$VAR'     # $VAR (одинарные — без подстановки)
   echo "${VAR}"   # явные границы переменной
   ```

2. Опасность без кавычек:
   ```bash
   FILE="my file.txt"
   rm $FILE        # ошибка: rm my file.txt — пытается удалить "my" и "file.txt"
   rm "$FILE"      # правильно
   ```

3. Подстановка команды:
   ```bash
   DATE=$(date +%Y%m%d)
   LINES=$(wc -l < /etc/passwd)
   FILES=$(find /tmp -name "*.txt" 2>/dev/null | wc -l)
   echo "Сегодня $DATE, строк в passwd: $LINES, txt файлов в /tmp: $FILES"
   ```

4. Арифметика:
   ```bash
   echo $((2 + 3 * 4))    # 14
   COUNT=5
   echo $((COUNT * 2))    # 10
   ```

### Задание 10. Практика: однострочники для анализа

1. Топ-10 процессов по памяти:
   ```bash
   ps aux --no-header | sort -rk4 | head -10 | awk '{print $4"% "$11}'
   ```

2. Уникальные расширения файлов в каталоге:
   ```bash
   find ~/Projects -type f | sed 's/.*\.//' | sort -u
   ```

3. Подсчёт HTTP-кодов из лога:
   ```bash
   # Сгенерируй тестовый лог
   cat <<'EOF' > /tmp/nginx.log
   192.168.1.1 - - [15/Jan/2024] "GET / HTTP/1.1" 200 1234
   192.168.1.2 - - [15/Jan/2024] "GET /api HTTP/1.1" 404 56
   192.168.1.1 - - [15/Jan/2024] "POST /login HTTP/1.1" 200 89
   192.168.1.3 - - [15/Jan/2024] "GET /admin HTTP/1.1" 403 12
   EOF

   awk '{print $9}' /tmp/nginx.log | sort | uniq -c | sort -rn
   ```

4. Найди дублирующиеся строки в файле:
   ```bash
   sort /tmp/users.csv | uniq -d
   ```

5. Суммируй числа из вывода (например, размеры файлов):
   ```bash
   find /var/log -name "*.log" -exec du -sb {} \; 2>/dev/null | \
     awk '{sum += $1} END {printf "Total: %.2f MB\n", sum/1024/1024}'
   ```

---

## Справочник: быстрый выбор инструмента

| Задача | Инструмент |
|--------|-----------|
| Найти строки с паттерном | `grep` / `rg` |
| Извлечь колонку | `cut`, `awk` |
| Заменить текст | `sed` |
| Отсортировать строки | `sort` |
| Убрать/подсчитать дубли | `uniq` (после `sort`) |
| Агрегировать/считать | `awk` |
| Передать аргументы команде | `xargs` |
| Сохранить вывод И продолжить пайп | `tee` |
| Просмотр/навигация по файлу | `less`, `more` |
| Показать первые/последние строки | `head`, `tail` |
| Следить за файлом в реальном времени | `tail -f` / `less +F` |

---

## Типичные ошибки

- **`grep` без кавычек вокруг паттерна** — glob-символы раскрываются шеллом: `grep *.log` — не то, что кажется.
- **`sed -i` без бэкапа** — необратимо портит файл при ошибке в паттерне.
- **`xargs` без `-0` для файлов с пробелами** — ломается всегда, когда имена содержат пробелы.
- **`sort | uniq` без `sort` перед `uniq`** — `uniq` видит только **соседние** дубликаты.
- **Не кавычить `$VAR` в скриптах** — word splitting и glob expansion ломают поведение.

---

## Чекпоинты готовности

- [ ] Уверенно разделяю stdout (fd 1) и stderr (fd 2)
- [ ] Знаю порядок редиректов: `> file 2>&1` vs `2>&1 > file`
- [ ] Понимаю поведение пайпов и сигнал SIGPIPE
- [ ] Умею фильтровать и агрегировать текст через `grep`/`awk`/`sort`/`uniq`
- [ ] Знаю `sed` для замены, удаления строк, редактирования файла на месте
- [ ] Использую безопасные паттерны с `xargs -0` для имён файлов с пробелами
- [ ] Понимаю кавычки и подстановки в bash (word splitting, glob expansion)
- [ ] Умею писать эффективные однострочники для анализа логов
