# 08. Bash-скрипты

## Цель
Писать безопасные скрипты с `set -euo pipefail`, функциями, аргументами и минимальной обработкой ошибок.

---

## Теория

### Зачем `set -euo pipefail`

```bash
set -e          # exit on error: скрипт падает при ненулевом exit code
set -u          # unbound variables: ошибка при обращении к несуществующей переменной
set -o pipefail # pipe fail: ошибка если любая команда в пайпе провалилась
```

Пример без защиты:
```bash
#!/bin/bash
# Опасный скрипт
DB_HOST=$DATABSE_HOST   # опечатка: DATABSE_HOST пуст
rm -rf /backups/$DB_HOST/  # удалит /backups/ целиком!
```

С `set -u` скрипт упадёт на строке с DATABSE_HOST, не дойдя до `rm`.

### Переменные и область видимости

```bash
GLOBAL="global"     # глобальная переменная (доступна везде в скрипте)
readonly PI=3.14    # константа (нельзя изменить)

my_func() {
    local LOCAL="local"    # видна только внутри функции
    echo "$GLOBAL $LOCAL"
}
```

### Exit codes (коды выхода)

- `0` — успех
- `1` — общая ошибка
- `2` — неверное использование
- `126` — нет прав на выполнение
- `127` — команда не найдена
- `128+N` — завершён сигналом N (например 130 = SIGINT, 137 = SIGKILL)

```bash
exit 0    # успешное завершение
exit 1    # ошибка
echo $?   # exit code последней команды
```

---

## Задания

### Задание 1. Структура скрипта

1. Минимальный безопасный шаблон:
   ```bash
   cat <<'EOF' > ~/template.sh
   #!/usr/bin/env bash
   # Описание: что делает скрипт
   # Использование: script.sh [options] <arg1>
   # Автор: имя, дата

   set -euo pipefail

   # Константы
   readonly SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
   readonly SCRIPT_NAME="$(basename "$0")"

   # Функция вывода сообщений
   log()  { echo "[$(date -Is)] [INFO]  $*" >&2; }
   warn() { echo "[$(date -Is)] [WARN]  $*" >&2; }
   err()  { echo "[$(date -Is)] [ERROR] $*" >&2; }
   die()  { err "$*"; exit 1; }

   # Функция usage
   usage() {
     echo "Usage: $SCRIPT_NAME [options] <argument>"
     echo ""
     echo "Options:"
     echo "  -h    Show this help"
     echo "  -v    Verbose mode"
     exit 0
   }

   main() {
     log "Script started"
     # основная логика
     log "Script finished"
   }

   main "$@"
   EOF
   chmod +x ~/template.sh
   bash -n ~/template.sh && echo "Синтаксис OK"   # -n = dry-run (только проверка синтаксиса)
   ```

2. `BASH_SOURCE` vs `$0`:
   - `$0` — имя скрипта при запуске (может быть алиасом)
   - `BASH_SOURCE[0]` — реальный путь к скрипту (работает даже при source)

### Задание 2. Строгий режим — детали

1. Эффект каждой опции:
   ```bash
   # set -e — exit on error
   set -e
   false        # ненулевой exit code → скрипт завершается
   echo "never" # не выполнится

   # Исключения: команды после if, while, until, ||, && не вызывают exit
   if false; then echo "if-branch"; fi  # ok, не выходит
   false || true                         # ok, || поглощает ошибку
   ```

2. Подводные камни `set -e`:
   ```bash
   set -e

   # ПЛОХО: эта строка может завершить скрипт
   count=$(grep "pattern" file.txt | wc -l)

   # ХОРОШО: явная обработка
   count=$(grep "pattern" file.txt | wc -l) || count=0

   # Или:
   if grep -q "pattern" file.txt; then
     count=$(grep -c "pattern" file.txt)
   else
     count=0
   fi
   ```

3. `set -u` — защита от опечаток:
   ```bash
   set -u
   echo $UNSET_VAR    # ошибка: unbound variable

   # Значение по умолчанию (не вызывает ошибку):
   echo "${UNSET_VAR:-default}"
   echo "${UNSET_VAR:=default}"   # ещё и присваивает

   # Проверка обязательного параметра:
   : "${API_KEY:?API_KEY must be set}"  # завершится с ошибкой если не задан
   ```

### Задание 3. Аргументы командной строки

1. Позиционные параметры:
   ```bash
   # $0 = имя скрипта
   # $1, $2, ... = аргументы
   # $# = количество аргументов
   # $@ = все аргументы (как массив)
   # $* = все аргументы (как строка)
   # "$@" — ВСЕГДА используй вместо $* для корректной обработки пробелов

   cat <<'EOF' > /tmp/args.sh
   #!/bin/bash
   set -euo pipefail

   if [[ $# -lt 2 ]]; then
     echo "Usage: $0 <source> <destination>"
     exit 2
   fi

   SOURCE="$1"
   DEST="$2"
   echo "From: $SOURCE → To: $DEST"

   # Передать все аргументы другой команде:
   # some_command "$@"
   EOF
   bash /tmp/args.sh /tmp/src /tmp/dst
   bash /tmp/args.sh   # ошибка с usage
   ```

2. `getopts` — парсинг флагов:
   ```bash
   cat <<'EOF' > /tmp/getopts-demo.sh
   #!/bin/bash
   set -euo pipefail

   VERBOSE=0
   OUTPUT_FILE=""

   while getopts "hvf:" opt; do
     case "$opt" in
       h) echo "Usage: $0 [-v] [-f file]"; exit 0 ;;
       v) VERBOSE=1 ;;
       f) OUTPUT_FILE="$OPTARG" ;;
       ?) echo "Unknown option: -$OPTARG" >&2; exit 2 ;;
     esac
   done

   shift $((OPTIND - 1))   # убрать обработанные флаги из $@

   [[ $VERBOSE -eq 1 ]] && echo "Verbose mode ON"
   [[ -n "$OUTPUT_FILE" ]] && echo "Output: $OUTPUT_FILE"
   echo "Remaining args: $*"
   EOF

   bash /tmp/getopts-demo.sh -v -f output.txt arg1 arg2
   ```

3. `shift` — сдвиг позиционных параметров:
   ```bash
   set -- one two three four   # установить $1..$4
   echo "$1"    # one
   shift        # сдвиг на 1
   echo "$1"    # two
   shift 2      # сдвиг на 2
   echo "$1"    # four
   ```

### Задание 4. Функции

1. Объявление и вызов:
   ```bash
   cat <<'EOF' > /tmp/functions.sh
   #!/bin/bash
   set -euo pipefail

   # Функция логирования с уровнями
   log() {
     local level="$1"
     shift
     echo "[$(date -Is)] [$level] $*" >&2
   }

   # Функция с return value через stdout
   get_hostname() {
     hostname -f 2>/dev/null || echo "unknown"
   }

   # Функция с кодом возврата
   is_port_open() {
     local host="$1" port="$2"
     timeout 1 bash -c "cat < /dev/null > /dev/tcp/$host/$port" 2>/dev/null
     return $?   # 0 = открыт, 1 = закрыт/таймаут
   }

   # Cleanup функция
   cleanup() {
     local exit_code=$?
     log INFO "Cleaning up... (exit: $exit_code)"
     rm -f /tmp/script-tmpfile.$$  # убрать временные файлы
     exit $exit_code
   }
   trap cleanup EXIT   # вызывать cleanup при любом выходе

   # Главная функция
   main() {
     log INFO "Started"

     local host
     host=$(get_hostname)
     log INFO "Running on: $host"

     if is_port_open localhost 22; then
       log INFO "SSH is available"
     else
       log WARN "SSH is not available"
     fi
   }

   main "$@"
   EOF
   bash /tmp/functions.sh
   ```

2. `return` vs `exit`:
   - `return N` — выход из функции с кодом N
   - `exit N` — завершение всего скрипта
   - Внутри функции `return` = выйти из функции, `exit` = завершить скрипт

3. Возврат значений:
   ```bash
   # Через stdout + подстановку команды (распространённый паттерн)
   get_value() {
     echo "computed_value"
   }
   result=$(get_value)

   # Через переменную (быстрее, без subshell)
   get_value() {
     local -n result_ref=$1   # nameref (bash 4.3+)
     result_ref="computed_value"
   }
   get_value MY_VAR
   echo "$MY_VAR"
   ```

### Задание 5. Условия и тесты

1. `[[ ]]` vs `[ ]`:
   ```bash
   # [[ ]] — bash built-in, безопаснее, поддерживает =~, && ||
   # [ ]   — POSIX, работает в любом sh

   # Тесты для строк:
   [[ -z "$str" ]]      # пустая строка
   [[ -n "$str" ]]      # не пустая
   [[ "$a" == "$b" ]]   # равенство
   [[ "$a" != "$b" ]]   # неравенство
   [[ "$a" =~ ^[0-9]+$ ]]  # regex (только в [[]])

   # Тесты для файлов:
   [[ -f "$path" ]]     # файл существует и является обычным файлом
   [[ -d "$path" ]]     # каталог
   [[ -e "$path" ]]     # существует (любой тип)
   [[ -r "$path" ]]     # есть право чтения
   [[ -w "$path" ]]     # есть право записи
   [[ -x "$path" ]]     # исполняемый
   [[ -s "$path" ]]     # не пустой (size > 0)
   [[ -L "$path" ]]     # символическая ссылка

   # Числовые сравнения:
   [[ $a -eq $b ]]      # equal
   [[ $a -ne $b ]]      # not equal
   [[ $a -lt $b ]]      # less than
   [[ $a -gt $b ]]      # greater than
   ```

2. Практика:
   ```bash
   cat <<'EOF' > /tmp/checks.sh
   #!/bin/bash
   set -euo pipefail

   check_prerequisites() {
     local missing=()

     command -v curl   >/dev/null || missing+=("curl")
     command -v jq     >/dev/null || missing+=("jq")
     command -v docker >/dev/null || missing+=("docker")

     if [[ ${#missing[@]} -gt 0 ]]; then
       echo "Missing tools: ${missing[*]}" >&2
       return 1
     fi
   }

   check_prerequisites || exit 1
   EOF
   bash /tmp/checks.sh
   ```

### Задание 6. Циклы

1. `for` — перебор:
   ```bash
   # По словам
   for server in web1 web2 web3; do
     echo "Checking $server..."
   done

   # По файлам (glob)
   for logfile in /var/log/*.log; do
     [[ -f "$logfile" ]] || continue   # пропустить если не файл
     echo "$(wc -l < "$logfile") $logfile"
   done

   # По диапазону
   for i in {1..10}; do echo $i; done
   for i in $(seq 1 2 20); do echo $i; done  # с шагом 2
   ```

2. `while` — условный цикл:
   ```bash
   # Чтение файла построчно
   while IFS= read -r line; do
     echo "Line: $line"
   done < /etc/hosts

   # С таймаутом
   TIMEOUT=30
   ELAPSED=0
   while ! nc -z localhost 5432 2>/dev/null; do
     [[ $ELAPSED -ge $TIMEOUT ]] && { echo "Timeout!" >&2; exit 1; }
     echo "Waiting for PostgreSQL..."
     sleep 2
     ELAPSED=$((ELAPSED + 2))
   done
   echo "PostgreSQL ready!"
   ```

3. `break` и `continue`:
   ```bash
   for i in {1..10}; do
     [[ $i -eq 3 ]] && continue   # пропустить 3
     [[ $i -eq 7 ]] && break      # остановиться на 7
     echo $i
   done
   # Вывод: 1 2 4 5 6
   ```

### Задание 7. Массивы

1. Объявление и использование:
   ```bash
   # Индексированный массив
   arr=("apple" "banana" "cherry")
   arr+=("date")                    # добавить элемент

   echo "${arr[0]}"                 # первый элемент
   echo "${arr[-1]}"                # последний
   echo "${arr[@]}"                 # все элементы
   echo "${#arr[@]}"                # количество элементов
   echo "${arr[@]:1:2}"             # срез: с индекса 1, 2 элемента

   # Итерация (ВСЕГДА с кавычками!)
   for item in "${arr[@]}"; do
     echo "Item: $item"
   done

   # ОПАСНО — без кавычек сломается на пробелах в элементах:
   for item in ${arr[@]}; do echo "$item"; done  # не делай так!
   ```

2. Ассоциативный массив:
   ```bash
   declare -A config
   config["host"]="localhost"
   config["port"]="5432"
   config["db"]="myapp"

   echo "${config["host"]}"
   for key in "${!config[@]}"; do   # итерация по ключам
     echo "$key = ${config[$key]}"
   done
   ```

3. Заполнить массив из `find`:
   ```bash
   # ПРАВИЛЬНО: через while read (безопасно для имён с пробелами)
   mapfile -d '' -t files < <(find /tmp -name "*.txt" -print0)
   echo "Found ${#files[@]} files"

   # или через цикл
   declare -a log_files
   while IFS= read -r -d '' f; do
     log_files+=("$f")
   done < <(find /var/log -name "*.log" -print0 2>/dev/null)
   ```

### Задание 8. Работа с файлами и директориями

1. Безопасное создание временных файлов:
   ```bash
   # ПЛОХО: предсказуемое имя = уязвимость race condition
   TMP=/tmp/myapp.tmp

   # ХОРОШО: mktemp гарантирует уникальность и атомарность
   TMP=$(mktemp)                   # файл
   TMPDIR=$(mktemp -d)             # каталог
   TMP=$(mktemp -t myapp.XXXXXX)   # с префиксом

   # Убирай за собой:
   trap 'rm -rf "$TMPDIR"' EXIT
   ```

2. Атомарное создание файла (избежать race condition):
   ```bash
   # Запись во временный файл, потом атомарное переименование
   write_config() {
     local target="$1"
     local tmpfile
     tmpfile=$(mktemp "${target}.XXXXXX")

     # Записываем в temp
     echo "config = value" > "$tmpfile"

     # Атомарно заменяем (mv на той же ФС = одна syscall)
     mv -f "$tmpfile" "$target"
   }
   ```

3. Проверки перед операциями:
   ```bash
   ensure_dir() {
     local dir="$1"
     [[ -d "$dir" ]] || mkdir -p "$dir" || {
       echo "Cannot create directory: $dir" >&2
       return 1
     }
   }

   require_file() {
     local file="$1"
     [[ -f "$file" ]] || { echo "File not found: $file" >&2; exit 1; }
     [[ -r "$file" ]] || { echo "File not readable: $file" >&2; exit 1; }
   }
   ```

### Задание 9. Отладка и качество

1. Трассировка выполнения:
   ```bash
   bash -x script.sh          # трассировка (выводит каждую команду с '+')
   bash -n script.sh          # проверка синтаксиса (dry-run)
   bash -v script.sh          # verbose (выводит строки как читает)

   # Внутри скрипта (включить только для части):
   set -x                     # начало трассировки
   some_complex_command
   set +x                     # конец трассировки

   # Трассировка с временными метками:
   PS4='[${BASH_SOURCE}:${LINENO}] + '   # информативный префикс
   set -x
   ```

2. `shellcheck` — статический анализ:
   ```bash
   sudo apt install shellcheck
   shellcheck ~/template.sh       # проверить скрипт
   shellcheck -f gcc ~/template.sh  # в формате для IDE

   # Типичные ошибки которые находит shellcheck:
   # SC2086: Double quote to prevent globbing and word splitting
   # SC2046: Quote this to prevent word splitting
   # SC2006: Use $(...) notation instead of legacy backtick
   # SC2048: Use "$@" to prevent false splitting
   ```

3. `trap` — обработка сигналов и очистка:
   ```bash
   cleanup() {
     local exit_code=$?
     echo "Cleaning up..."
     rm -f /tmp/myapp.lock
     [[ $exit_code -ne 0 ]] && echo "Script failed with code: $exit_code" >&2
   }

   trap cleanup EXIT         # при любом выходе (включая ошибки)
   trap 'echo "Interrupted"' INT   # Ctrl+C
   trap 'echo "Terminated"' TERM  # kill
   ```

### Задание 10. Мини-проект: `backup-dir.sh`

Напиши скрипт с полным набором практик:

```bash
cat <<'SCRIPT' > ~/backup-dir.sh
#!/usr/bin/env bash
# backup-dir.sh — создаёт архив каталога с датой в имени
# Использование: backup-dir.sh [-v] [-d destination] <source>

set -euo pipefail

readonly SCRIPT_NAME="$(basename "$0")"
readonly TIMESTAMP="$(date +%Y%m%d_%H%M%S)"

VERBOSE=0
DEST_DIR="${BACKUP_DIR:-/tmp/backups}"

log()  { echo "[$(date -Is)] [INFO]  $*" >&2; }
warn() { echo "[$(date -Is)] [WARN]  $*" >&2; }
err()  { echo "[$(date -Is)] [ERROR] $*" >&2; }
die()  { err "$*"; exit 1; }

usage() {
  cat <<EOF
Usage: $SCRIPT_NAME [-v] [-d destination] <source_dir>

Options:
  -v            Verbose output
  -d DIR        Backup destination (default: $DEST_DIR)
  -h            Show this help

Environment:
  BACKUP_DIR    Override default destination

Examples:
  $SCRIPT_NAME /etc
  $SCRIPT_NAME -v -d /mnt/backup /home/alice
EOF
  exit 0
}

cleanup() {
  local code=$?
  [[ -n "${TMPFILE:-}" ]] && rm -f "$TMPFILE"
  [[ $code -ne 0 ]] && err "Backup failed (exit code: $code)"
}
trap cleanup EXIT

parse_args() {
  while getopts "hvd:" opt; do
    case "$opt" in
      h) usage ;;
      v) VERBOSE=1 ;;
      d) DEST_DIR="$OPTARG" ;;
      ?) die "Unknown option. Use -h for help." ;;
    esac
  done
  shift $((OPTIND - 1))

  [[ $# -eq 0 ]] && die "Source directory required. Use -h for help."
  [[ $# -gt 1 ]] && die "Too many arguments. Use -h for help."

  SOURCE_DIR="$1"
}

validate_inputs() {
  [[ -d "$SOURCE_DIR" ]] || die "Source is not a directory: $SOURCE_DIR"
  [[ -r "$SOURCE_DIR" ]] || die "Source is not readable: $SOURCE_DIR"
}

create_backup() {
  local source_name
  source_name="$(basename "$SOURCE_DIR")"
  local archive_name="${source_name}_${TIMESTAMP}.tar.gz"
  local archive_path="${DEST_DIR}/${archive_name}"

  mkdir -p "$DEST_DIR" || die "Cannot create destination: $DEST_DIR"

  local tar_opts="-czf"
  [[ $VERBOSE -eq 1 ]] && tar_opts="-czvf"

  log "Backing up: $SOURCE_DIR"
  log "Destination: $archive_path"

  TMPFILE=$(mktemp "${archive_path}.XXXXXX")

  if tar $tar_opts "$TMPFILE" -C "$(dirname "$SOURCE_DIR")" "$source_name"; then
    mv -f "$TMPFILE" "$archive_path"
    TMPFILE=""  # успешно, не удалять
    local size
    size=$(du -sh "$archive_path" | cut -f1)
    log "Backup complete: $archive_path ($size)"
    echo "$archive_path"  # вернуть путь через stdout
  else
    die "tar failed"
  fi
}

main() {
  parse_args "$@"
  validate_inputs
  create_backup
}

main "$@"
SCRIPT

chmod +x ~/backup-dir.sh
shellcheck ~/backup-dir.sh || true

# Тест
~/backup-dir.sh -v /etc/ssh
```

---

## Типичные ошибки

- **Кавычки вокруг переменных** — отсутствие кавычек → word splitting и glob expansion.
- **`$()` вместо backtick** — вложенность, читаемость; backtick устарели.
- **Отсутствие `local` в функциях** — переменные загрязняют глобальное пространство.
- **`set -e` без понимания** — некоторые команды (grep, test) возвращают ненулевой код в нормальных ситуациях.
- **Нет `trap cleanup EXIT`** — временные файлы остаются при ошибках.

---

## Чекпоинты готовности

- [ ] Использую `set -euo pipefail` по умолчанию в каждом скрипте
- [ ] Правильно кавычу переменные и массивы (`"$var"`, `"${arr[@]}"`)
- [ ] Структурирую скрипт: shebang → set → constants → functions → main
- [ ] Использую `local` в функциях для локальных переменных
- [ ] Обрабатываю аргументы через `getopts` или позиционные параметры с проверкой
- [ ] Создаю временные файлы через `mktemp` и убираю через `trap cleanup EXIT`
- [ ] Проверяю скрипты через `shellcheck`
- [ ] Умею отлаживать через `bash -x` и `set -x`/`set +x` в скрипте
