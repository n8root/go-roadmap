# Модуль 11: PostgreSQL — основы и SQL-запросы

## 11.1. Введение в базы данных

### Что изучить

- **Что такое реляционная БД**
  - Реляционная БД хранит данные в таблицах (отношениях) со строками и столбцами
  - Таблицы связаны между собой через внешние ключи (foreign keys)
  - Данные структурированы по схеме (schema): типы колонок, ограничения, связи определены заранее
  - Гарантии ACID: атомарность, согласованность, изолированность, долговечность
  - Примеры: PostgreSQL, MySQL, SQLite, Oracle, MS SQL Server

- **Что такое нереляционная БД (NoSQL)**
  - Нереляционные БД не используют табличную модель с фиксированной схемой
  - Типы NoSQL: документоориентированные (MongoDB), ключ-значение (Redis), колоночные (Cassandra), графовые (Neo4j)
  - Обычно не поддерживают JOIN между коллекциями
  - Гибкая схема: каждый документ/запись может иметь разную структуру

- **Отличия реляционных от нереляционных БД**
  - Реляционные: фиксированная схема, ACID, JOIN, нормализация, SQL
  - NoSQL: гибкая схема, часто eventual consistency, горизонтальное масштабирование, нет единого языка запросов
  - Реляционные лучше для: сложных связей между данными, транзакций, отчётности
  - NoSQL лучше для: высокой нагрузки на запись, неструктурированных данных, кэширования

- **Когда использовать реляционную, когда NoSQL**
  - Реляционная: финансовые системы, CRM, ERP, e-commerce (заказы, пользователи, товары), любая система со сложными связями
  - Документоориентированная (MongoDB): CMS, каталоги с разной структурой, прототипы
  - Ключ-значение (Redis): кэширование, сессии, очереди, счётчики
  - Графовая (Neo4j): социальные сети, рекомендации, маршруты
  - Часто используется комбинация: PostgreSQL для основных данных + Redis для кэша

- **Модели данных**
  - Реляционная: таблицы, строки, столбцы, связи через FK
  - Документоориентированная: коллекции документов (JSON/BSON)
  - Графовая: узлы (nodes) и рёбра (edges) с свойствами
  - Ключ-значение: пары ключ-значение, минимальная структура

- **Основные принципы проектирования: нормализация, целостность данных**
  - Нормализация — процесс устранения избыточности данных через разделение на связанные таблицы
  - 1NF: атомарные значения, нет повторяющихся групп
  - 2NF: нет частичных зависимостей от составного ключа
  - 3NF: нет транзитивных зависимостей
  - Целостность данных обеспечивается через ограничения: PRIMARY KEY, FOREIGN KEY, UNIQUE, NOT NULL, CHECK

- **СУБД PostgreSQL: установка, подключение**
  - Установка PostgreSQL (через пакетный менеджер или Docker: `docker run -e POSTGRES_PASSWORD=pass -p 5432:5432 postgres:16`)
  - `psql` — CLI-клиент: `psql -h localhost -U postgres -d mydb`
  - Основные команды psql: `\l` (список БД), `\dt` (таблицы), `\d table` (структура таблицы), `\q` (выход)
  - Графические клиенты: pgAdmin, DBeaver — установка и подключение
  - Создание базы данных: `CREATE DATABASE mydb;`
  - Создание пользователя: `CREATE USER myuser WITH PASSWORD 'pass';`

### Ресурсы для подготовки

- PostgreSQL official documentation — https://www.postgresql.org/docs/
- "PostgreSQL. Основы языка SQL" (Е. П. Моргунов)
- Interactive SQL tutorial — https://sqlbolt.com
- PostgreSQL exercises — https://pgexercises.com

### Практические задания

1. Установить PostgreSQL (через Docker или напрямую). Подключиться через `psql`. Создать базу данных `practice`, подключиться к ней, вывести список таблиц
2. Установить DBeaver или pgAdmin, подключиться к той же базе через GUI. Сравнить удобство работы с `psql`
3. Объяснить своими словами (в виде комментариев в markdown-файле): чем PostgreSQL отличается от MongoDB, когда лучше использовать каждую СУБД
4. Спроектировать схему для блога (пользователи, посты, комментарии, теги) — описать таблицы, связи, типы нормальных форм

---

## 11.2. DDL — создание и изменение структуры

### Что изучить

- **CREATE TABLE: создание таблицы**
  - Синтаксис: `CREATE TABLE users (id SERIAL PRIMARY KEY, name VARCHAR(100) NOT NULL, email VARCHAR(255) UNIQUE);`
  - Каждая колонка: имя, тип данных, ограничения
  - `IF NOT EXISTS` — создать только если таблицы не существует

- **Основные типы данных PostgreSQL**
  - Целочисленные: `integer` (4 байта), `bigint` (8 байт), `smallint` (2 байта)
  - Автоинкремент: `serial` (автоинкремент integer), `bigserial` (автоинкремент bigint)
  - Дробные: `numeric(precision, scale)` / `decimal` (точные), `real` (4 байта, неточный), `double precision` (8 байт, неточный)
  - Строковые: `varchar(n)` (строка до n символов), `text` (неограниченная строка), `char(n)` (фиксированной длины)
  - Логический: `boolean` (true/false/null)
  - Дата и время: `date` (дата), `time` (время), `timestamp` (дата+время без зоны), `timestamptz` (дата+время с зоной, рекомендуемый), `interval` (интервал)
  - UUID: `uuid` — 128-битный уникальный идентификатор
  - JSON: `json` (текстовое хранение), `jsonb` (бинарное, индексируемое, рекомендуемый)
  - Массивы: `integer[]`, `text[]` — массив любого типа
  - Бинарные: `bytea` — бинарные данные
  - Сетевые: `inet` (IP-адрес), `cidr` (сеть), `macaddr` (MAC-адрес)
  - Денежный: `money` — денежные значения (рекомендуется `numeric` вместо `money`)
  - Перечисление: `CREATE TYPE status AS ENUM ('active', 'inactive', 'blocked');`

- **ALTER TABLE: добавление/удаление/изменение колонок**
  - `ALTER TABLE users ADD COLUMN age INTEGER;`
  - `ALTER TABLE users DROP COLUMN age;`
  - `ALTER TABLE users ALTER COLUMN name SET NOT NULL;`
  - `ALTER TABLE users RENAME COLUMN name TO full_name;`
  - `ALTER TABLE users ADD CONSTRAINT unique_email UNIQUE (email);`

- **DROP TABLE: удаление таблицы**
  - `DROP TABLE users;` — удаление (ошибка, если таблицы нет)
  - `DROP TABLE IF EXISTS users;` — безопасное удаление
  - `DROP TABLE users CASCADE;` — удаление с каскадным удалением зависимых объектов

- **Constraints: ограничения целостности**
  - `PRIMARY KEY` — уникальный идентификатор строки, NOT NULL + UNIQUE
  - `FOREIGN KEY` — ссылка на PK другой таблицы, обеспечивает ссылочную целостность
  - `NOT NULL` — колонка не может содержать NULL
  - `UNIQUE` — значения колонки уникальны
  - `CHECK` — проверочное ограничение: `CHECK (age >= 0 AND age <= 150)`
  - `DEFAULT` — значение по умолчанию: `DEFAULT NOW()`, `DEFAULT 0`, `DEFAULT 'active'`

- **Связи между таблицами**
  - Один к одному: `users` ↔ `user_profiles` (FK + UNIQUE)
  - Один ко многим: `users` → `orders` (FK в orders на users.id)
  - Многие ко многим: `students` ↔ `courses` через таблицу-связку `student_courses` (два FK)
  - Реализация FK: `REFERENCES users(id) ON DELETE CASCADE`

- **Миграции БД: зачем нужны, инструменты**
  - Миграция — версионированное изменение схемы БД
  - Зачем: воспроизводимость, командная работа, откат изменений, CI/CD
  - `goose` — инструмент миграций для Go: SQL-миграции и Go-миграции
  - `golang-migrate` — альтернативный инструмент: SQL-миграции, поддержка множества БД
  - Формат файлов: `001_create_users.up.sql` / `001_create_users.down.sql`

### Ресурсы для подготовки

- PostgreSQL Data Types — https://www.postgresql.org/docs/current/datatype.html
- goose documentation — https://github.com/pressly/goose
- golang-migrate — https://github.com/golang-migrate/migrate

### Практические задания

1. Создать таблицы для интернет-магазина: `users` (id, email, name, created_at), `categories` (id, name, parent_id), `products` (id, name, description, price, category_id, created_at), `orders` (id, user_id, status, total, created_at), `order_items` (id, order_id, product_id, quantity, price). Определить все FK, ограничения, типы данных
2. Написать `ALTER TABLE` запросы: добавить колонку `phone` в `users`, добавить `CHECK` на `price > 0` в `products`, добавить `DEFAULT 'pending'` для `status` в `orders`
3. Установить `goose`, написать миграции для создания всех таблиц из задания 1. Применить миграции, откатить, применить снова
4. Создать таблицу с каждым типом данных: `integer`, `text`, `boolean`, `timestamptz`, `uuid`, `jsonb`, `integer[]`. Вставить данные, выбрать — убедиться, что типы работают корректно

---

## 11.3. DML — вставка данных

### Что изучить

- **INSERT INTO: вставка одной строки**
  - `INSERT INTO users (email, name) VALUES ('user@example.com', 'John');`
  - Указание колонок явно — хорошая практика (не полагаться на порядок)
  - Колонки с `DEFAULT` и `SERIAL` можно опустить

- **INSERT INTO ... VALUES: вставка нескольких строк**
  - `INSERT INTO users (email, name) VALUES ('a@b.com', 'A'), ('c@d.com', 'C'), ('e@f.com', 'E');`
  - Одна команда для нескольких строк — эффективнее, чем отдельные INSERT

- **INSERT INTO ... SELECT: вставка из другого запроса**
  - `INSERT INTO archived_orders (id, user_id, total) SELECT id, user_id, total FROM orders WHERE status = 'completed';`
  - Позволяет копировать данные между таблицами с трансформацией

- **INSERT ... ON CONFLICT (UPSERT): вставка или обновление**
  - `INSERT INTO users (email, name) VALUES ('a@b.com', 'New Name') ON CONFLICT (email) DO UPDATE SET name = EXCLUDED.name;`
  - `ON CONFLICT DO NOTHING` — игнорировать конфликт
  - `EXCLUDED` — ссылка на значения, которые пытались вставить
  - Полезно для идемпотентных операций

- **RETURNING: возврат вставленных данных**
  - `INSERT INTO users (email, name) VALUES ('a@b.com', 'A') RETURNING id, created_at;`
  - Возвращает значения автоинкрементных колонок, DEFAULT-значений
  - Работает с INSERT, UPDATE, DELETE

- **COPY: массовая загрузка данных**
  - `COPY users (email, name) FROM '/path/to/file.csv' CSV HEADER;`
  - Значительно быстрее, чем множество INSERT
  - Формат: CSV, текст с разделителями
  - Из Go: `pgx.CopyFrom()` для массовой вставки

### Ресурсы для подготовки

- PostgreSQL INSERT documentation — https://www.postgresql.org/docs/current/sql-insert.html
- PostgreSQL COPY documentation — https://www.postgresql.org/docs/current/sql-copy.html

### Практические задания (используя схему интернет-магазина)

1. Вставить 5 пользователей, 3 категории, 10 продуктов (по несколько в каждой категории). Использовать `RETURNING` для получения сгенерированных ID
2. Вставить заказ с несколькими позициями: сначала `INSERT INTO orders`, получить `id` через `RETURNING`, затем `INSERT INTO order_items` с этим order_id
3. Написать `INSERT ... ON CONFLICT` для users: при дублировании email обновлять name. Проверить, что при повторной вставке данные обновляются
4. Написать `INSERT INTO ... SELECT`: скопировать все продукты из одной категории в другую (с новыми ID)
5. Заполнить таблицу products 1000 строками с помощью `generate_series` и `INSERT INTO ... SELECT`

---

## 11.4. DML — выборка данных (SELECT)

### Что изучить

- **SELECT: базовый синтаксис**
  - `SELECT col1, col2 FROM table;` — выборка указанных колонок
  - `SELECT * FROM table;` — все колонки (не рекомендуется в продакшне)
  - `SELECT 1+1;` — вычисление выражений
  - Алиасы: `SELECT name AS user_name, price * quantity AS total FROM ...`

- **WHERE: фильтрация строк**
  - `SELECT * FROM users WHERE age > 18;`
  - WHERE применяется до агрегации (в отличие от HAVING)
  - Можно комбинировать несколько условий

- **Операторы сравнения: =, !=, <>, <, >, <=, >=**
  - `=` — равенство
  - `!=` и `<>` — неравенство (оба допустимы, `<>` — стандарт SQL)
  - `<`, `>`, `<=`, `>=` — сравнение (работает с числами, строками, датами)

- **Логические операторы: AND, OR, NOT**
  - `AND` — оба условия истинны
  - `OR` — хотя бы одно условие истинно
  - `NOT` — отрицание
  - Приоритет: NOT > AND > OR (используйте скобки для ясности)

- **IN: соответствие значению в списке**
  - `WHERE status IN ('active', 'pending')` — эквивалент `status = 'active' OR status = 'pending'`
  - `NOT IN` — несоответствие списку
  - Подзапрос: `WHERE id IN (SELECT user_id FROM orders)`

- **BETWEEN: диапазон значений**
  - `WHERE price BETWEEN 100 AND 500` — эквивалент `price >= 100 AND price <= 500`
  - Включает границы
  - Работает с числами, датами, строками

- **LIKE и ILIKE: поиск по шаблону**
  - `LIKE 'John%'` — начинается с "John"
  - `LIKE '%@gmail.com'` — заканчивается на "@gmail.com"
  - `LIKE '%search%'` — содержит "search"
  - `_` — один любой символ
  - `ILIKE` — регистронезависимый поиск (расширение PostgreSQL)

- **IS NULL / IS NOT NULL**
  - `WHERE phone IS NULL` — значение отсутствует
  - `WHERE phone IS NOT NULL` — значение присутствует
  - `= NULL` не работает (NULL не равен ничему, даже самому себе)

- **ORDER BY: сортировка**
  - `ORDER BY name ASC` — по возрастанию (по умолчанию)
  - `ORDER BY price DESC` — по убыванию
  - `ORDER BY category_id ASC, price DESC` — сортировка по нескольким колонкам
  - `NULLS FIRST` / `NULLS LAST` — управление позицией NULL

- **LIMIT и OFFSET: ограничение выборки, пагинация**
  - `LIMIT 10` — вернуть первые 10 строк
  - `OFFSET 20` — пропустить первые 20 строк
  - `LIMIT 10 OFFSET 20` — страница 3 по 10 записей
  - Проблема OFFSET: при больших значениях — медленно (нужно пройти все предыдущие строки)
  - Альтернатива: cursor-based пагинация (`WHERE id > last_seen_id LIMIT 10`)

- **DISTINCT: уникальные значения**
  - `SELECT DISTINCT category_id FROM products;` — уникальные категории
  - `SELECT DISTINCT ON (category_id) * FROM products ORDER BY category_id, price;` — одна строка на категорию (PostgreSQL-расширение)

### Ресурсы для подготовки

- PostgreSQL SELECT documentation — https://www.postgresql.org/docs/current/sql-select.html
- SQLBolt — https://sqlbolt.com
- PostgreSQL exercises — https://pgexercises.com

### Практические задания (используя схему интернет-магазина)

1. Выбрать всех пользователей, зарегистрированных за последний месяц, отсортированных по имени
2. Найти все продукты дороже 1000, отсортировать по цене (убывание), показать первые 5
3. Найти пользователей, чей email содержит "gmail" (ILIKE), и у которых есть телефон (IS NOT NULL)
4. Выбрать уникальные статусы заказов. Для каждого статуса — количество заказов (пока без GROUP BY, через отдельные запросы)
5. Реализовать пагинацию: вывести продукты постранично (10 на страницу) — страницы 1, 2, 3. Затем реализовать cursor-based пагинацию через `WHERE id > $1 ORDER BY id LIMIT 10`

---

## 11.5. Агрегатные функции и группировка

### Что изучить

- **COUNT, SUM, AVG, MIN, MAX**
  - `COUNT(*)` — количество строк (включая NULL)
  - `COUNT(column)` — количество не-NULL значений
  - `COUNT(DISTINCT column)` — количество уникальных значений
  - `SUM(price)` — сумма значений
  - `AVG(price)` — среднее значение
  - `MIN(price)` / `MAX(price)` — минимальное/максимальное значение
  - Агрегатные функции игнорируют NULL (кроме `COUNT(*)`)

- **GROUP BY: группировка данных**
  - `SELECT category_id, COUNT(*) FROM products GROUP BY category_id;`
  - Все колонки в SELECT, не являющиеся агрегатами, должны быть в GROUP BY
  - Группировка по нескольким колонкам: `GROUP BY category_id, status`
  - Порядок обработки: FROM → WHERE → GROUP BY → HAVING → SELECT → ORDER BY

- **HAVING: фильтрация после группировки**
  - `SELECT category_id, COUNT(*) as cnt FROM products GROUP BY category_id HAVING COUNT(*) > 5;`
  - HAVING фильтрует группы, WHERE фильтрует строки
  - В HAVING можно использовать агрегатные функции, в WHERE — нельзя

- **Отличие WHERE от HAVING**
  - WHERE: применяется до GROUP BY, фильтрует отдельные строки, не может использовать агрегаты
  - HAVING: применяется после GROUP BY, фильтрует группы, может использовать агрегаты
  - Оба можно использовать в одном запросе: `WHERE price > 0 ... GROUP BY ... HAVING COUNT(*) > 5`

### Ресурсы для подготовки

- PostgreSQL Aggregate Functions — https://www.postgresql.org/docs/current/functions-aggregate.html
- SQLBolt: Lesson on aggregates — https://sqlbolt.com/lesson/select_queries_with_aggregates

### Практические задания (используя схему интернет-магазина)

1. Посчитать: общее количество пользователей, общее количество заказов, общее количество продуктов
2. Для каждой категории: количество продуктов, средняя цена, минимальная цена, максимальная цена
3. Для каждого пользователя: количество заказов, сумма всех заказов, средний чек
4. Найти категории, в которых более 5 продуктов (HAVING)
5. Найти пользователей, сумма заказов которых превышает 10 000 — отсортировать по сумме убывания
6. Посчитать количество заказов по месяцам: `SELECT DATE_TRUNC('month', created_at) as month, COUNT(*) FROM orders GROUP BY month ORDER BY month;`

---

## 11.6. JOIN — соединение таблиц

### Что изучить

- **INNER JOIN: пересечение**
  - Возвращает строки, которые имеют совпадение в обеих таблицах
  - `SELECT u.name, o.id FROM users u INNER JOIN orders o ON u.id = o.user_id;`
  - Если у пользователя нет заказов — он не попадёт в результат
  - Наиболее часто используемый тип JOIN

- **LEFT JOIN (LEFT OUTER JOIN)**
  - Все строки из левой таблицы + совпадающие из правой
  - `SELECT u.name, o.id FROM users u LEFT JOIN orders o ON u.id = o.user_id;`
  - Если у пользователя нет заказов — он попадёт в результат с NULL в колонках orders
  - Полезен для поиска записей без связей: `LEFT JOIN ... WHERE o.id IS NULL`

- **RIGHT JOIN (RIGHT OUTER JOIN)**
  - Все строки из правой таблицы + совпадающие из левой
  - На практике используется редко — обычно меняют порядок таблиц и используют LEFT JOIN
  - Эквивалент LEFT JOIN с таблицами в обратном порядке

- **FULL OUTER JOIN**
  - Все строки из обеих таблиц, NULL где нет совпадений
  - Полезен для поиска несоответствий между таблицами
  - `SELECT * FROM table_a FULL OUTER JOIN table_b ON a.id = b.a_id;`

- **CROSS JOIN: декартово произведение**
  - Каждая строка левой таблицы соединяется с каждой строкой правой
  - `SELECT * FROM colors CROSS JOIN sizes;` — все комбинации цветов и размеров
  - Количество строк = строки_A × строки_B
  - Используется для генерации комбинаций

- **SELF JOIN: таблица сама с собой**
  - `SELECT e.name, m.name AS manager FROM employees e LEFT JOIN employees m ON e.manager_id = m.id;`
  - Используется для иерархических данных: сотрудники → менеджеры, категории → родительские категории
  - Требует алиасов для различения экземпляров таблицы

- **Множественные JOIN в одном запросе**
  - Можно соединять три и более таблицы в одном запросе
  - `SELECT u.name, o.id, p.name FROM users u JOIN orders o ON u.id = o.user_id JOIN order_items oi ON o.id = oi.order_id JOIN products p ON oi.product_id = p.id;`
  - Порядок JOIN влияет на читаемость, но оптимизатор может выбрать другой порядок выполнения

- **Влияние JOIN на производительность**
  - JOIN по индексированным колонкам — быстро
  - JOIN по неиндексированным колонкам — может быть медленно (Nested Loop)
  - FK не создаёт индекс автоматически — нужно создавать вручную
  - Чем больше JOIN, тем важнее индексы и оптимизация

### Ресурсы для подготовки

- PostgreSQL JOIN documentation — https://www.postgresql.org/docs/current/queries-table-expressions.html
- Visual explanation of SQL JOINs — https://blog.codinghorror.com/a-visual-explanation-of-sql-joins/
- SQLBolt: Lesson on JOINs — https://sqlbolt.com/lesson/select_queries_with_joins

### Практические задания (используя схему интернет-магазина)

1. Вывести все заказы с именем пользователя (INNER JOIN users и orders)
2. Вывести всех пользователей и количество их заказов, включая пользователей без заказов (LEFT JOIN + COUNT)
3. Вывести детали заказа: номер заказа, название продукта, количество, цена (JOIN orders, order_items, products)
4. Найти пользователей, которые ни разу не делали заказ (LEFT JOIN + IS NULL)
5. Для каждой категории вывести количество проданных единиц товара (JOIN categories, products, order_items)
6. Вывести подкатегории с названием родительской категории (SELF JOIN на categories)
7. Написать запрос с 4 JOIN: пользователь → заказ → позиция заказа → продукт → категория

---

## 11.7. DML — обновление и удаление

### Что изучить

- **UPDATE: обновление строк**
  - `UPDATE users SET name = 'New Name' WHERE id = 1;`
  - Без WHERE — обновятся все строки (опасно!)
  - `SET` может обновлять несколько колонок: `SET name = 'A', email = 'a@b.com'`
  - `RETURNING` — возврат обновлённых строк: `UPDATE users SET name = 'A' WHERE id = 1 RETURNING *;`

- **UPDATE с JOIN**
  - `UPDATE order_items oi SET price = p.price FROM products p WHERE oi.product_id = p.id;`
  - PostgreSQL использует `FROM` вместо `JOIN` в UPDATE
  - Позволяет обновить данные на основе связанной таблицы

- **DELETE: удаление строк**
  - `DELETE FROM users WHERE id = 1;`
  - Без WHERE — удалятся все строки (опасно!)
  - `RETURNING` — возврат удалённых строк
  - DELETE записывает каждую удалённую строку в WAL (медленнее TRUNCATE)

- **TRUNCATE: быстрая очистка таблицы**
  - `TRUNCATE TABLE orders;` — удаляет все строки без логирования каждой
  - Значительно быстрее `DELETE FROM orders;` для больших таблиц
  - `TRUNCATE TABLE orders CASCADE;` — каскадная очистка зависимых таблиц
  - Сбрасывает sequence (serial/bigserial) с `RESTART IDENTITY`
  - Нельзя откатить в некоторых СУБД (в PostgreSQL можно, если внутри транзакции)

- **Каскадное удаление (ON DELETE CASCADE)**
  - `FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE` — при удалении пользователя удалятся все его заказы
  - `ON DELETE SET NULL` — FK становится NULL
  - `ON DELETE RESTRICT` — запрет удаления, если есть зависимые строки (по умолчанию)
  - `ON DELETE SET DEFAULT` — FK становится DEFAULT значением

### Ресурсы для подготовки

- PostgreSQL UPDATE documentation — https://www.postgresql.org/docs/current/sql-update.html
- PostgreSQL DELETE documentation — https://www.postgresql.org/docs/current/sql-delete.html
- PostgreSQL TRUNCATE documentation — https://www.postgresql.org/docs/current/sql-truncate.html

### Практические задания (используя схему интернет-магазина)

1. Обновить цену продукта с id=1 на 999. Вернуть обновлённую строку через RETURNING
2. Увеличить цену всех продуктов в категории "Электроника" на 10%: `UPDATE products SET price = price * 1.10 WHERE category_id = (SELECT id FROM categories WHERE name = 'Электроника');`
3. Обновить статус всех заказов старше 30 дней на 'archived'
4. Удалить пользователя с каскадным удалением заказов — убедиться, что order_items тоже удалены (если настроен CASCADE)
5. Сравнить время `DELETE FROM big_table;` и `TRUNCATE big_table;` на таблице с 100 000 строк

---

## 11.8. Подзапросы и CTE

### Что изучить

- **Подзапросы в WHERE (скалярные, списковые)**
  - Скалярный подзапрос (возвращает одно значение): `WHERE price > (SELECT AVG(price) FROM products)`
  - Списковый подзапрос: `WHERE category_id IN (SELECT id FROM categories WHERE name LIKE '%Electronics%')`
  - Коррелированный подзапрос: ссылается на внешний запрос, выполняется для каждой строки внешнего запроса

- **Подзапросы в FROM (derived tables)**
  - `SELECT * FROM (SELECT user_id, COUNT(*) as cnt FROM orders GROUP BY user_id) AS order_counts WHERE cnt > 5;`
  - Подзапрос в FROM создаёт временную таблицу (derived table)
  - Обязательно указать алиас

- **EXISTS / NOT EXISTS**
  - `WHERE EXISTS (SELECT 1 FROM orders WHERE orders.user_id = users.id)` — есть хотя бы один заказ
  - `NOT EXISTS` — нет ни одного заказа
  - EXISTS эффективнее IN для больших подзапросов — останавливается на первом совпадении
  - Возвращает TRUE/FALSE, не данные

- **CTE (Common Table Expressions): WITH ... AS**
  - `WITH active_users AS (SELECT * FROM users WHERE status = 'active') SELECT * FROM active_users WHERE ...;`
  - Улучшает читаемость сложных запросов
  - Можно использовать несколько CTE в одном запросе
  - CTE может ссылаться на предыдущий CTE

- **Рекурсивные CTE**
  - `WITH RECURSIVE` — для иерархических данных (дерево категорий, организационная структура)
  - Состоит из базового случая (non-recursive term) и рекурсивного (recursive term)
  - Пример: обход дерева категорий с подкатегориями
  - `WITH RECURSIVE cat_tree AS (SELECT id, name, parent_id, 1 as level FROM categories WHERE parent_id IS NULL UNION ALL SELECT c.id, c.name, c.parent_id, ct.level + 1 FROM categories c JOIN cat_tree ct ON c.parent_id = ct.id) SELECT * FROM cat_tree;`

### Ресурсы для подготовки

- PostgreSQL Subqueries — https://www.postgresql.org/docs/current/queries-table-expressions.html
- PostgreSQL WITH Queries (CTEs) — https://www.postgresql.org/docs/current/queries-with.html

### Практические задания (используя схему интернет-магазина)

1. Найти все продукты, цена которых выше средней цены в их категории (коррелированный подзапрос)
2. Найти пользователей, у которых нет ни одного заказа (NOT EXISTS)
3. Используя CTE, написать запрос: сначала найти топ-5 пользователей по сумме заказов, затем для каждого — список его последних 3 заказов
4. Написать рекурсивный CTE для обхода дерева категорий: вывести полный путь каждой категории (Электроника → Смартфоны → Apple)
5. Переписать сложный запрос с вложенными подзапросами на CTE — сравнить читаемость

---

## 11.9. Хранимые процедуры и функции

### Что изучить

- **Что такое хранимая процедура**
  - Именованный блок кода, хранящийся в БД и выполняемый на сервере
  - Вызывается через `CALL procedure_name(args);`
  - Может содержать транзакционные команды (COMMIT, ROLLBACK)
  - Не возвращает значение (но может иметь OUT параметры)

- **Что такое функция в PostgreSQL**
  - Именованный блок кода, возвращающий значение или набор строк
  - Вызывается как часть выражения: `SELECT my_function(arg);`
  - Не может содержать транзакционных команд внутри тела
  - Может использоваться в SELECT, WHERE, FROM

- **Отличие процедуры от функции**
  - Функция возвращает значение, процедура — нет
  - Функция вызывается через SELECT, процедура — через CALL
  - Процедура может управлять транзакциями, функция — нет
  - Функция может использоваться в выражениях (WHERE, SELECT), процедура — нет

- **Создание простой функции (PL/pgSQL)**
  - Язык PL/pgSQL — процедурное расширение SQL для PostgreSQL
  - Синтаксис: `CREATE FUNCTION name(params) RETURNS type AS $$ BEGIN ... END; $$ LANGUAGE plpgsql;`
  - Переменные: `DECLARE var_name type;`
  - Условия: `IF ... THEN ... ELSIF ... THEN ... ELSE ... END IF;`
  - Циклы: `FOR ... IN ... LOOP ... END LOOP;`
  - Возврат: `RETURN value;` или `RETURN QUERY SELECT ...;`

- **Триггеры: базовое понятие**
  - Триггер — функция, автоматически вызываемая при INSERT/UPDATE/DELETE
  - `CREATE TRIGGER trigger_name BEFORE INSERT ON users FOR EACH ROW EXECUTE FUNCTION trigger_function();`
  - BEFORE/AFTER — когда вызывается
  - FOR EACH ROW / FOR EACH STATEMENT — для каждой строки или один раз на операцию
  - Типичные применения: аудит изменений, автоматическое обновление `updated_at`, валидация

### Ресурсы для подготовки

- PostgreSQL PL/pgSQL — https://www.postgresql.org/docs/current/plpgsql.html
- PostgreSQL CREATE FUNCTION — https://www.postgresql.org/docs/current/sql-createfunction.html
- PostgreSQL Triggers — https://www.postgresql.org/docs/current/trigger-definition.html

### Практические задания (используя схему интернет-магазина)

1. Написать функцию `get_user_total_spent(user_id INTEGER) RETURNS NUMERIC`, которая возвращает общую сумму заказов пользователя. Использовать в SELECT
2. Написать функцию `get_top_products(limit_count INTEGER) RETURNS TABLE(product_name TEXT, total_sold BIGINT)`, которая возвращает топ продуктов по количеству продаж
3. Написать триггер `update_order_total`: при вставке/обновлении/удалении строки в `order_items` автоматически пересчитывать `total` в таблице `orders`
4. Написать триггер для автоматического обновления поля `updated_at` при любом UPDATE на таблице

---

## 11.10. Работа с PostgreSQL из Go

### Что изучить

- **Драйверы: pgx (рекомендуемый), database/sql + lib/pq**
  - `pgx` — нативный PostgreSQL-драйвер для Go, высокая производительность, поддержка всех возможностей PostgreSQL
  - `database/sql` — стандартный интерфейс Go для работы с БД, абстракция над драйвером
  - `lib/pq` — legacy-драйвер PostgreSQL для database/sql (maintenance mode, рекомендуется pgx)
  - pgx можно использовать как напрямую, так и через database/sql

- **Подключение к БД**
  - pgx напрямую: `conn, err := pgx.Connect(ctx, "postgres://user:pass@localhost:5432/db")`
  - pgx через DSN: `pgx.Connect(ctx, "host=localhost port=5432 user=myuser password=pass dbname=mydb sslmode=disable")`
  - database/sql: `db, err := sql.Open("pgx", connString)`
  - Обязательно проверять ошибку и вызывать `conn.Close(ctx)` / `db.Close()`

- **Выполнение запросов: Query, QueryRow, Exec**
  - `Query` — SELECT, возвращающий несколько строк: `rows, err := conn.Query(ctx, "SELECT id, name FROM users")`
  - `QueryRow` — SELECT, возвращающий одну строку: `row := conn.QueryRow(ctx, "SELECT name FROM users WHERE id=$1", id)`
  - `Exec` — INSERT/UPDATE/DELETE: `tag, err := conn.Exec(ctx, "DELETE FROM users WHERE id=$1", id)`
  - Обязательно закрывать `rows`: `defer rows.Close()`
  - Итерация: `for rows.Next() { rows.Scan(&id, &name) }`
  - Проверка ошибок: `rows.Err()` после цикла

- **Prepared statements**
  - Подготовленный запрос: разбор и планирование один раз, выполнение много раз
  - pgx: `conn.Prepare(ctx, "get_user", "SELECT * FROM users WHERE id=$1")`
  - Защита от SQL-инъекций: параметры (`$1`, `$2`) вместо конкатенации строк
  - database/sql: `stmt, err := db.Prepare("SELECT * FROM users WHERE id=$1")`

- **Connection pooling: pgxpool**
  - `pgxpool.New(ctx, connString)` — создание пула соединений
  - Автоматическое управление соединениями: создание, переиспользование, закрытие
  - Настройки: `MaxConns`, `MinConns`, `MaxConnLifetime`, `MaxConnIdleTime`
  - В продакшне всегда использовать пул, не одиночное соединение

- **sqlx: расширение database/sql**
  - `jmoiron/sqlx` — добавляет удобства поверх database/sql
  - `sqlx.Select(&users, "SELECT * FROM users")` — сканирование в слайс структур
  - `sqlx.Get(&user, "SELECT * FROM users WHERE id=$1", id)` — сканирование в одну структуру
  - Named queries: `sqlx.NamedExec("INSERT INTO users (name) VALUES (:name)", user)`
  - Struct tags: `db:"column_name"` для маппинга полей

- **Работа с NULL: sql.NullString, sql.NullInt64, pgtype**
  - В Go нет null для value types — используются специальные типы
  - `sql.NullString{String: "value", Valid: true}` — строка, которая может быть NULL
  - `sql.NullInt64`, `sql.NullFloat64`, `sql.NullBool`, `sql.NullTime`
  - pgx: собственные типы из `pgtype` — `pgtype.Text`, `pgtype.Int4`, `pgtype.Timestamptz`
  - Альтернатива: использовать указатели `*string`, `*int64` — nil как NULL

### Ресурсы для подготовки

- pgx documentation — https://github.com/jackc/pgx
- database/sql tutorial — https://go.dev/doc/database/
- sqlx documentation — https://github.com/jmoiron/sqlx
- pgx pool documentation — https://pkg.go.dev/github.com/jackc/pgx/v5/pgxpool

### Практические задания

1. Написать Go-программу, которая подключается к PostgreSQL через pgx, создаёт таблицу `users`, вставляет 3 записи, выбирает все записи, выводит в консоль
2. Переписать то же самое с pgxpool: создать пул с `MaxConns=5`, выполнить 10 конкурентных запросов из горутин
3. Написать CRUD-операции для сущности `Product`: `Create`, `GetByID`, `List`, `Update`, `Delete`. Использовать prepared statements и `$1` параметры
4. Реализовать работу с NULL: создать таблицу с nullable-полями, вставить записи с NULL и без, прочитать через `pgtype.Text` и `sql.NullString`
5. Написать функцию, которая выполняет транзакцию: `conn.BeginTx(ctx, pgx.TxOptions{})`, вставляет заказ и позиции заказа, при ошибке откатывает

---

## Проект модуля: «Система управления заказами»

### Описание

Разработать Go-приложение с PostgreSQL для управления заказами интернет-магазина.

### Схема БД

- **users** — id (bigserial PK), email (varchar unique), name (varchar), phone (varchar nullable), created_at (timestamptz default now())
- **categories** — id (serial PK), name (varchar unique), parent_id (integer FK nullable → categories.id)
- **products** — id (bigserial PK), name (varchar), description (text), price (numeric(10,2) CHECK > 0), category_id (integer FK → categories.id), created_at (timestamptz default now())
- **orders** — id (bigserial PK), user_id (bigint FK → users.id), status (varchar default 'pending'), total (numeric(10,2) default 0), created_at (timestamptz default now())
- **order_items** — id (bigserial PK), order_id (bigint FK → orders.id ON DELETE CASCADE), product_id (bigint FK → products.id), quantity (integer CHECK > 0), price (numeric(10,2))

### Миграции

- Использовать `goose` для управления миграциями
- Миграции в формате SQL: `up` и `down` для каждого изменения
- Миграции для: создания таблиц, добавления индексов, seed-данных

### Go-приложение

- Подключение через `pgxpool`
- CRUD для каждой сущности: Create, GetByID, List (с пагинацией), Update, Delete
- Транзакции: создание заказа с позициями в одной транзакции
- Слой repository (работа с БД) отделён от бизнес-логики

### Аналитические запросы

- Топ-10 продуктов по количеству продаж
- Средний чек по месяцам за последний год
- Активные пользователи (сделавшие заказ за последние 30 дней)
- Распределение заказов по статусам
- Категории с наибольшей выручкой

### Бизнес-применение

Модуль обработки заказов для интернет-магазина — основа любой e-commerce системы. Покрывает основные операции: управление каталогом, оформление заказов, аналитика продаж.
