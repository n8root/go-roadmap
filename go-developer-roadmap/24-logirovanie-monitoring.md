# Модуль 24: Логирование и мониторинг

## 24.1. Логирование — основы

### Зачем нужно логирование в приложении

- Логи — основной инструмент диагностики проблем в продакшн
- Логи позволяют восстановить последовательность событий: что произошло, когда, в каком порядке
- Логи помогают отлаживать проблемы, которые невозможно воспроизвести локально
- Логи — источник данных для аудита, мониторинга, алертинга
- Без логов диагностика проблемы в продакшн превращается в гадание

### Уровни логирования

- **DEBUG** — подробная отладочная информация. Включается только при разработке или расследовании проблем. Примеры: значения переменных, SQL-запросы, промежуточные результаты
- **INFO** — значимые события нормальной работы. Примеры: сервис запущен, пользователь зарегистрирован, заказ создан
- **WARN** — потенциальные проблемы, которые не являются ошибками. Примеры: медленный запрос, устаревший API, приближение к лимиту
- **ERROR** — ошибки, которые не прервали работу приложения. Примеры: не удалось отправить email, внешний сервис вернул 500, не удалось записать в кэш
- **FATAL** — критические ошибки, после которых приложение не может продолжать работу. Примеры: не удалось подключиться к БД, невалидная конфигурация. Вызывает `os.Exit(1)`

### Назначение каждого уровня: когда какой использовать

- В продакшн обычно включен уровень INFO и выше (INFO, WARN, ERROR, FATAL)
- DEBUG включается временно для расследования проблем
- WARN — это сигнал: "пока всё работает, но скоро может сломаться"
- ERROR — это факт: "что-то пошло не так, но приложение справилось"
- FATAL — это катастрофа: "приложение не может продолжать"

### Формат сообщений

- **Plaintext:** `2024-01-15 10:30:45 [INFO] User created: id=123 email=user@example.com`
  - Простой, читаемый человеком
  - Сложно парсить, фильтровать, искать

- **Structured (JSON):** `{"time":"2024-01-15T10:30:45Z","level":"INFO","msg":"user created","user_id":123,"email":"user@example.com"}`
  - Легко парсить, фильтровать, индексировать
  - Менее читаемый для человека
  - Стандарт для продакшн-систем

### Практическое задание 24.1

- Реализовать простой логгер с уровнями DEBUG, INFO, WARN, ERROR на основе стандартного `log` пакета. Показать, как отключить DEBUG в продакшн
- Написать один и тот же лог-вывод в plaintext и JSON. Сравнить: какой удобнее для поиска конкретного события
- Определить правила логирования для блог-платформы: перечислить, какие события логировать на каждом уровне (минимум 3 примера на каждый уровень)

---

## 24.2. Structured logging

### Что такое structured logger

- Логгер, который записывает данные в структурированном формате (обычно JSON)
- Каждое сообщение — это набор ключ-значение пар (полей), а не произвольная строка
- Поля индексируются и позволяют быстро искать, фильтровать, агрегировать логи
- Структурированные логи — основа observability в микросервисных системах

### Почему structured лучше plaintext для продакшн

- Plaintext: `Error: failed to create user john@example.com` — как найти все ошибки для этого email? Регулярные выражения, ненадёжно
- Structured: `{"level":"error","msg":"failed to create user","email":"john@example.com","error":"duplicate key"}` — простой запрос: `email="john@example.com" AND level="error"`
- Structured логи интегрируются с системами централизованного логирования (ELK, Loki)
- Structured логи позволяют строить дашборды и алерты

### Библиотеки

- **slog (stdlib, Go 1.21+):**
  - Встроенный в стандартную библиотеку
  - Поддержка Text и JSON форматов
  - Группы полей, контексты
  - Рекомендуется для новых проектов

```go
logger := slog.New(slog.NewJSONHandler(os.Stdout, &slog.HandlerOptions{Level: slog.LevelInfo}))
logger.Info("user created", "user_id", 123, "email", "user@example.com")
```

- **zap (Uber):**
  - Высокопроизводительный: минимум аллокаций
  - Типизированный API: `zap.String("key", "value")`, `zap.Int("id", 123)`
  - Sugar API: более удобный, но чуть медленнее

```go
logger, _ := zap.NewProduction()
logger.Info("user created", zap.Int64("user_id", 123), zap.String("email", "user@example.com"))
```

- **zerolog:**
  - Zero-allocation: ещё быстрее, чем zap
  - Цепочный API: `log.Info().Str("email", "user@example.com").Msg("user created")`

### Поля (fields): добавление контекстных данных

- К каждому логу добавляются контекстные поля: user_id, request_id, trace_id
- Поля помогают связать логи одного запроса или одного пользователя
- Логгер с предустановленными полями: `logger = logger.With("service", "user-service")`

### Logging middleware

- Middleware для HTTP/gRPC добавляет контекст к каждому запросу
- **Request ID:** уникальный идентификатор запроса для отслеживания
- **User ID:** идентификатор аутентифицированного пользователя
- **Trace ID:** идентификатор трейса (из OpenTelemetry)
- Middleware логирует: метод, URL, статус, длительность, размер ответа

```go
func LoggingMiddleware(logger *slog.Logger) func(http.Handler) http.Handler {
    return func(next http.Handler) http.Handler {
        return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
            start := time.Now()
            requestID := uuid.New().String()

            ctx := context.WithValue(r.Context(), "request_id", requestID)
            r = r.WithContext(ctx)

            ww := middleware.NewWrapResponseWriter(w, r.ProtoMajor)
            next.ServeHTTP(ww, r)

            logger.Info("request completed",
                "method", r.Method,
                "path", r.URL.Path,
                "status", ww.Status(),
                "duration_ms", time.Since(start).Milliseconds(),
                "request_id", requestID,
            )
        })
    }
}
```

### Практическое задание 24.2

- Настроить slog с JSON-форматом. Написать логи для CRUD-операций: создание, чтение, обновление, удаление пользователя. Каждый лог должен содержать контекстные поля (user_id, action, duration)
- Настроить zap. Реализовать тот же набор логов. Сравнить API slog и zap
- Реализовать logging middleware для HTTP-сервера, добавляющий request_id, логирующий метод, URL, статус, длительность
- Передавать логгер с request_id через context в сервисный слой, чтобы все логи одного запроса были связаны

---

## 24.3. Правила логирования

### Что логировать

- Ошибки: каждая ошибка, которая влияет на пользователя или систему
- Входящие запросы: метод, URL, статус, длительность (через middleware)
- Исходящие запросы: вызовы внешних сервисов (HTTP, gRPC), длительность, статус
- Бизнес-события: регистрация пользователя, создание заказа, платёж (INFO-уровень)
- Изменения состояния: запуск/остановка сервиса, переподключение к БД

### Что НЕ логировать

- **Пароли:** никогда, ни в каком виде
- **Токены:** JWT, API keys, session tokens
- **Персональные данные:** в зависимости от законодательства (GDPR, ФЗ-152)
- **Платёжные данные:** номера карт, CVV
- **Тела запросов/ответов целиком:** могут содержать чувствительные данные и занимать много места

### Маскирование чувствительных данных

- Если email нужен в логах: `j***@example.com`
- Если номер карты нужен: `****-****-****-1234`
- Реализация: маскирующие функции, custom JSON marshaler
- Автоматическое маскирование: middleware, который проверяет поля по списку чувствительных

### Один лог на одну ошибку

- Ошибка должна логироваться один раз — на том уровне, где она обрабатывается
- Если функция возвращает ошибку наверх — она НЕ логирует её, а просто пробрасывает
- Если функция обрабатывает ошибку (retry, fallback, дефолтное значение) — она логирует
- Иначе одна ошибка создаёт десятки логов на каждом уровне стека

```go
// Плохо: логирование на каждом уровне
func (r *Repo) GetUser(id int64) (*User, error) {
    user, err := r.db.Query(...)
    if err != nil {
        log.Error("repo: failed to get user", err)  // лог #1
        return nil, err
    }
    return user, nil
}

func (s *Service) GetUser(id int64) (*User, error) {
    user, err := s.repo.GetUser(id)
    if err != nil {
        log.Error("service: failed to get user", err)  // лог #2 — дубль!
        return nil, err
    }
    return user, nil
}

// Хорошо: логирование только на уровне обработки
func (h *Handler) GetUser(w http.ResponseWriter, r *http.Request) {
    user, err := h.service.GetUser(id)
    if err != nil {
        h.logger.Error("failed to get user", "error", err, "user_id", id)
        http.Error(w, "internal error", 500)
        return
    }
}
```

### Логирование в middleware vs в бизнес-логике

- Middleware: входящие/исходящие запросы, метрики, общие поля (request_id)
- Бизнес-логика: бизнес-события, бизнес-ошибки, решения (почему заказ отклонён)
- Middleware не знает бизнес-контекст, бизнес-логика не знает HTTP-контекст

### Практическое задание 24.3

- Написать функцию `MaskEmail(email string) string`, которая маскирует email для логов. Написать тесты
- Написать middleware для маскирования чувствительных полей в логах. Список полей: password, token, credit_card
- Рефакторить код из предыдущих модулей: убрать дублирование логов (один лог на одну ошибку), вынести общее логирование в middleware
- Составить "Log Policy" для блог-платформы: что логировать, что нет, на каком уровне, с какими полями

---

## 24.4. Системы централизованного логирования

### Зачем нужна централизация логов

- В микросервисной архитектуре логи разбросаны по десяткам контейнеров
- Централизация позволяет искать логи всех сервисов в одном месте
- Поиск по полям: найти все ошибки для конкретного пользователя за последний час
- Корреляция: связать логи разных сервисов по request_id или trace_id

### ELK Stack

- **Elasticsearch:** распределённое хранилище и поисковый движок для логов. Индексирует JSON-документы, поддерживает полнотекстовый поиск
- **Logstash:** приём, трансформация и пересылка логов. Парсинг, фильтрация, обогащение
- **Kibana:** UI для поиска, визуализации и анализа логов. Дашборды, графики, алерты
- Альтернатива Logstash: Filebeat (легковесный агент для отправки логов)

### Loki + Grafana

- **Loki:** система логирования от Grafana Labs. Хранит только метаданные (labels), а не содержимое — значительно дешевле ELK
- **Grafana:** визуализация логов из Loki, метрик из Prometheus — всё в одном UI
- **Promtail:** агент для сбора и отправки логов в Loki
- Loki + Grafana — лёгковесная альтернатива ELK для небольших и средних проектов

### Graylog

- Система централизованного логирования с встроенным UI
- Поддержка GELF (Graylog Extended Log Format)
- Streams, pipelines, алерты
- Альтернатива ELK с более простой настройкой

### Как искать нужное сообщение, применять фильтры

- Поиск по полям: `level="error" AND service="order-service" AND user_id=123`
- Поиск по времени: логи за последний час, за конкретный период
- Агрегация: количество ошибок по сервисам, распределение по времени
- Корреляция: все логи с одним request_id — восстановление пути запроса

### Анализ и поиск причины сбоя

- Шаг 1: получить alert или жалобу пользователя
- Шаг 2: найти ошибку по trace_id / request_id / user_id
- Шаг 3: просмотреть все логи этого запроса — восстановить путь
- Шаг 4: определить, какой сервис и какая операция сломались
- Шаг 5: проанализировать причину (ошибка БД, таймаут внешнего сервиса, невалидные данные)

### Практическое задание 24.4

- Развернуть Loki + Grafana + Promtail через Docker Compose
- Настроить Go-приложение для отправки JSON-логов в stdout, Promtail для сбора и отправки в Loki
- Открыть Grafana, подключить Loki как data source, выполнить запросы: все ERROR-логи за последний час, логи конкретного request_id
- Развернуть ELK Stack через Docker Compose (опционально). Сравнить с Loki по удобству и ресурсоёмкости
- Описать процесс расследования инцидента: от алерта до нахождения root cause, используя систему логирования

---

## 24.5. Мониторинг — основы

### Зачем нужен мониторинг

- Мониторинг показывает состояние системы в реальном времени
- Позволяет обнаружить проблемы до того, как их заметят пользователи
- Позволяет планировать масштабирование на основе данных
- Помогает оценить влияние изменений (деплой, оптимизация)
- Без мониторинга вы узнаёте о проблемах от пользователей

### Что такое метрики приложения

- Метрика — это числовое значение, описывающее аспект работы системы
- Метрики собираются периодически (каждые 15-60 секунд)
- Метрики хранятся как временные ряды (time series): метка времени + значение + labels

### Виды метрик

- **Технические:**
  - CPU utilization: загрузка процессора
  - Memory usage: потребление памяти (heap, stack)
  - Goroutines: количество активных горутин
  - GC pause: длительность пауз сборщика мусора
  - Open file descriptors: количество открытых файловых дескрипторов
  - DB connection pool: количество активных/idle соединений

- **Бизнес:**
  - RPS (Requests Per Second): количество запросов в секунду
  - Error rate: процент ошибочных ответов
  - Latency: время ответа (p50, p95, p99)
  - Active users: количество активных пользователей
  - Orders per minute: количество заказов в минуту

### Практическое задание 24.5

- Определить 10 ключевых метрик для блог-платформы: 5 технических и 5 бизнес-метрик. Для каждой указать: название, тип (counter/gauge/histogram), описание, почему важна
- Описать, какие метрики помогут обнаружить: утечку горутин, медленные SQL-запросы, рост error rate после деплоя
- Описать разницу между мониторингом и логированием: когда какой инструмент использовать

---

## 24.6. Prometheus

### Что такое Prometheus

- Система мониторинга и алертинга с открытым кодом
- Pull-модель: Prometheus периодически опрашивает приложения по HTTP (`/metrics`)
- Хранение: встроенная time series database
- PromQL: язык запросов для анализа метрик
- Алерты: правила на основе PromQL, интеграция с Alertmanager

### Типы метрик

- **Counter** — монотонно растущий счётчик. Только увеличивается (или сбрасывается при рестарте). Примеры: количество HTTP-запросов, количество ошибок, количество обработанных сообщений

```go
httpRequestsTotal := prometheus.NewCounterVec(
    prometheus.CounterOpts{
        Name: "http_requests_total",
        Help: "Total number of HTTP requests",
    },
    []string{"method", "path", "status"},
)
```

- **Gauge** — значение, которое может расти и уменьшаться. Примеры: текущее количество горутин, температура, размер очереди, количество активных соединений

```go
activeConnections := prometheus.NewGauge(prometheus.GaugeOpts{
    Name: "db_active_connections",
    Help: "Number of active database connections",
})
```

- **Histogram** — распределение значений по бакетам. Считает количество наблюдений, попавших в каждый бакет. Примеры: время ответа (latency), размер запроса

```go
requestDuration := prometheus.NewHistogramVec(
    prometheus.HistogramOpts{
        Name:    "http_request_duration_seconds",
        Help:    "HTTP request duration in seconds",
        Buckets: []float64{0.01, 0.05, 0.1, 0.25, 0.5, 1, 2.5, 5},
    },
    []string{"method", "path"},
)
```

- **Summary** — похож на Histogram, но вычисляет квантили на стороне клиента. Менее гибкий, чем Histogram, но не требует бакетов

### Экспорт метрик из Go-приложения

- Библиотека `prometheus/client_golang`
- Регистрация метрик: `prometheus.MustRegister(metric)`
- HTTP-хендлер: `promhttp.Handler()` на эндпоинте `/metrics`
- Стандартные метрики Go (горутины, GC, память) экспортируются автоматически

### Эндпоинт /metrics

- Prometheus-формат: текстовый, каждая метрика на отдельной строке
- `# HELP metric_name Description`
- `# TYPE metric_name counter|gauge|histogram|summary`
- `metric_name{label1="value1",label2="value2"} value`

### Кастомные метрики

- Определить метрику (Counter, Gauge, Histogram)
- Зарегистрировать через `prometheus.MustRegister`
- Обновлять в коде: `counter.Inc()`, `gauge.Set(value)`, `histogram.Observe(duration)`
- Labels: добавляют измерения (method, path, status)

### PromQL: базовые запросы

- `http_requests_total` — текущее значение счётчика
- `rate(http_requests_total[5m])` — RPS за последние 5 минут
- `histogram_quantile(0.95, rate(http_request_duration_seconds_bucket[5m]))` — p95 latency
- `sum(rate(http_requests_total{status=~"5.."}[5m]))` — RPS ошибок 5xx
- `go_goroutines` — количество горутин

### Практическое задание 24.6

- Добавить Prometheus в Go-приложение: подключить `prometheus/client_golang`, экспортировать эндпоинт `/metrics`
- Создать кастомные метрики:
  - Counter: `http_requests_total` с labels method, path, status
  - Histogram: `http_request_duration_seconds` с labels method, path
  - Gauge: `active_users` (или `active_connections`)
- Написать middleware, который обновляет метрики для каждого HTTP-запроса
- Развернуть Prometheus через Docker, настроить scrape_config для сбора метрик из приложения
- Написать PromQL-запросы: RPS, error rate, p95 latency

---

## 24.7. Grafana

### Что такое Grafana

- Платформа для визуализации метрик, логов, трейсов
- Поддерживает множество data sources: Prometheus, Loki, Elasticsearch, InfluxDB
- Дашборды: набор графиков (panels) с автоматическим обновлением
- Алерты: уведомления по условиям (email, Slack, PagerDuty)

### Подключение Prometheus как data source

- В Grafana: Configuration → Data Sources → Add Prometheus
- URL: `http://prometheus:9090` (если в Docker)
- Запросы: PromQL прямо в панелях Grafana

### Создание дашбордов

- Dashboard: набор панелей (графиков, таблиц, статусов)
- Panel: один график, использующий PromQL-запрос
- Variables: параметры дашборда (выбор сервиса, окружения)
- Row: группировка панелей

### Настройка простых графиков

- **RPS:** `sum(rate(http_requests_total[5m]))` — график запросов в секунду
- **Latency:** `histogram_quantile(0.95, sum(rate(http_request_duration_seconds_bucket[5m])) by (le))` — p95 latency
- **Error rate:** `sum(rate(http_requests_total{status=~"5.."}[5m])) / sum(rate(http_requests_total[5m])) * 100` — процент ошибок
- **Goroutines:** `go_goroutines` — количество горутин
- **Memory:** `go_memstats_alloc_bytes` — выделенная память

### Алерты

- Условие: PromQL-запрос, порог, длительность
- Пример: алерт если error rate > 5% в течение 5 минут
- Пример: алерт если p99 latency > 1s в течение 10 минут
- Каналы уведомлений: email, Slack, Telegram, PagerDuty
- Severity: warning, critical

### Практическое задание 24.7

- Развернуть Grafana через Docker Compose (вместе с Prometheus)
- Подключить Prometheus как data source
- Создать дашборд "Service Overview" с панелями: RPS (по методам), Latency (p50, p95, p99), Error Rate, Goroutines, Memory
- Настроить два алерта: (1) error rate > 5% в течение 5 минут, (2) p99 latency > 2s в течение 5 минут
- Провести нагрузочный тест (k6/hey) и наблюдать за дашбордом в реальном времени

---

## 24.8. Latency и квантили

### Что такое latency

- Latency — время от отправки запроса до получения ответа
- Включает: сетевую задержку, обработку на сервере, ожидание в очереди
- Latency — ключевая метрика для пользовательского опыта

### Квантили

- **p50 (медиана)** — 50% запросов быстрее этого значения. Показывает "типичный" опыт пользователя
- **p90** — 90% запросов быстрее. 10% пользователей ждут дольше
- **p95** — 95% запросов быстрее. Часто используется в SLA
- **p99** — 99% запросов быстрее. Показывает "хвост" распределения
- **p99.9** — для критичных систем (платежи, авторизация)

### Почему p99 важнее среднего

- Среднее скрывает хвосты распределения: если 99% запросов за 10ms, а 1% за 10s, среднее = ~110ms — выглядит нормально, но 1% пользователей ждёт 10 секунд
- p99 показывает опыт 1% "наихудших" пользователей
- В микросервисах: если один сервис вызывает 5 других, вероятность попасть в "хвост" хотя бы одного растёт
- Правило: мониторь p99, оптимизируй p99

### Как считать квантили через Histogram

- Prometheus Histogram собирает данные в бакеты (например: 10ms, 50ms, 100ms, 250ms, 500ms, 1s)
- PromQL: `histogram_quantile(0.99, rate(http_request_duration_seconds_bucket[5m]))` — p99 за 5 минут
- Точность зависит от выбора бакетов: бакеты должны покрывать ожидаемый диапазон latency

### RED-метрики

- **Rate:** количество запросов в секунду (RPS)
- **Errors:** количество ошибок в секунду (или error rate в %)
- **Duration:** время обработки запроса (latency, обычно p95/p99)
- RED — стандартный набор метрик для мониторинга микросервисов
- Для каждого сервиса и каждого эндпоинта нужны все три метрики

### USE-метрики

- **Utilization:** процент использования ресурса (CPU 80%, memory 60%)
- **Saturation:** степень перегрузки (длина очереди, количество ожидающих запросов)
- **Errors:** количество ошибок ресурса (disk I/O errors, network drops)
- USE — стандартный набор метрик для мониторинга инфраструктуры (серверы, БД, сети)

### Практическое задание 24.8

- Создать Histogram-метрику для HTTP-запросов с бакетами: 5ms, 10ms, 25ms, 50ms, 100ms, 250ms, 500ms, 1s, 2.5s, 5s
- Написать PromQL-запросы для: p50, p90, p95, p99 latency. Визуализировать все четыре квантиля на одном графике в Grafana
- Создать дашборд "RED Metrics" для одного сервиса: три панели (Rate, Errors, Duration)
- Описать USE-метрики для PostgreSQL: какие метрики отслеживать, как их интерпретировать
- Провести нагрузочный тест с постепенным увеличением нагрузки. Наблюдать, как меняются квантили: при какой нагрузке p99 начинает расти

---

## Ресурсы для изучения

- Prometheus документация: https://prometheus.io/docs/
- Grafana документация: https://grafana.com/docs/
- zap документация: https://pkg.go.dev/go.uber.org/zap
- slog документация: https://pkg.go.dev/log/slog
- "Observability Engineering" — Charity Majors, Liz Fong-Jones, George Miranda: комплексный подход к наблюдаемости
- "Site Reliability Engineering" — Google SRE Book: мониторинг, алертинг, SLA/SLO/SLI
- RED Method: https://www.weave.works/blog/the-red-method-key-metrics-for-microservices-architecture/
- USE Method: https://www.brendangregg.com/usemethod.html

---

## Проект модуля: Observability стек для микросервисов

### Описание

Добавить полноценный observability стек к микросервисам из модуля 23 (e-commerce система).

### Требования

- **Structured logging:**
  - slog или zap с JSON-форматом
  - Logging middleware: request_id, user_id, trace_id, method, path, status, duration
  - Правила: один лог на ошибку, маскирование чувствительных данных
  - Логи в stdout (для сбора Promtail)

- **Prometheus метрики:**
  - Counter: `http_requests_total` (method, path, status)
  - Histogram: `http_request_duration_seconds` (method, path)
  - Gauge: `active_goroutines`, `db_connections_active`, `db_connections_idle`
  - Counter: `kafka_messages_processed_total` (topic, status)
  - Counter: `grpc_requests_total` (method, status)
  - Metrics middleware для HTTP и gRPC

- **Grafana дашборд:**
  - Панель "Service Overview": RPS, Latency (p50, p95, p99), Error Rate
  - Панель "Infrastructure": Goroutines, Memory, GC, DB connections
  - Панель "Business": Orders per minute, Registrations per day
  - Variables: выбор сервиса, временного окна

- **Алерты:**
  - Error rate > 5% в течение 5 минут → warning
  - Error rate > 10% в течение 2 минут → critical
  - p99 latency > 2s в течение 5 минут → warning
  - Goroutines > 10000 → warning (подозрение на утечку)
  - DB connections > 90% пула → warning

- **Docker Compose:**
  - Приложение (микросервисы из модуля 23)
  - Prometheus (со scrape_config для всех сервисов)
  - Grafana (с предустановленными дашбордами)
  - Loki + Promtail (сбор логов)

### Бизнес-применение

- Быстрое обнаружение проблем: алерты уведомляют до жалоб пользователей
- Быстрая диагностика: логи и метрики связаны через request_id и trace_id
- Принятие решений на основе данных: дашборды показывают реальную картину
- Планирование масштабирования: метрики показывают, когда текущих ресурсов недостаточно
