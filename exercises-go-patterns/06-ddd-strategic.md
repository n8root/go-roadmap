# 06. DDD: стратегическое проектирование

## Цель
Выделять bounded context, строить ubiquitous language, связывать контексты (ACL, OHS, shared kernel) на концептуальном уровне.

---

## Задания

### Задание 1. Предметная область

1. Выбери домен (например, маркетплейс или подписка на SaaS) и опиши 5 подсистем как кандидатов в bounded context.

Пример для SaaS-маркетплейса:

| Контекст | Ответственность | Ключевые термины |
|---|---|---|
| **Catalog** | Управление товарами и категориями | Product, SKU, Category, Price |
| **Orders** | Жизненный цикл заказа | Order, OrderLine, Checkout |
| **Payments** | Проведение платежей | Payment, Charge, Refund |
| **Logistics** | Доставка и складской учёт | Shipment, Warehouse, Parcel |
| **Notifications** | Уведомления пользователей | Notification, Template, Channel |

> 💡 Подсказка: хороший признак границы контекста — разные команды отвечают за разные части, или одно слово имеет принципиально разный смысл в разных частях системы.

---

### Задание 2. Ubiquitous language

1. Составь глоссарий из 15 терминов: «Order» в контексте оплаты vs логистики — разные значения?

Глоссарий — живой документ, который ведётся совместно с предметными экспертами (domain experts). Ниже шаблон таблицы:

| Термин | Контекст | Определение | Синонимы/Омонимы |
|---|---|---|---|
| **Order** | Orders | Заявка покупателя с позициями и суммой | ≠ Shipment в логистике |
| **Order** | Logistics | Задача на сборку и доставку | ≠ Order в оплате |
| **Payment** | Payments | Факт списания денег с карты | ≠ Invoice |
| **Product** | Catalog | Описание товара с характеристиками | ≠ SKU (конкретный экземпляр) |
| **Customer** | CRM | Профиль клиента с историей | ≠ User (технический аккаунт) |
| **Price** | Catalog | Розничная цена без скидок | ≠ Amount (фактически оплачено) |
| **Discount** | Pricing | Правило снижения цены | может быть промокодом или сегментной |
| **Inventory** | Logistics | Физические остатки на складе | ≠ Availability (Catalog может показывать доступность иначе) |
| **Shipment** | Logistics | Физическая отправка посылки | состоит из Parcel'ов |
| **Invoice** | Billing | Документ для бухгалтерии | генерируется из Payment |
| **Notification** | Notifications | Сообщение, отправленное пользователю | Template + Channel + Recipient |
| **Event** | (общее) | Факт изменения состояния в системе | доменное событие, не HTTP-event |
| **User** | Auth | Аккаунт в системе с ролями | ≠ Customer |
| **Seller** | Catalog | Продавец, размещающий товары | ≠ Customer |
| **Fulfillment** | Orders | Весь процесс исполнения заказа | оплата + сборка + доставка |

**Ключевой вывод**: слово «Order» означает разное в Orders и Logistics — это признак, что это должны быть отдельные bounded contexts с разными моделями.

---

### Задание 3. Карта контекстов

1. Нарисуй диаграмму (на бумаге или Mermaid): контексты и отношения upstream/downstream.

```mermaid
graph TD
    Catalog["📦 Catalog\n(upstream)"]
    Orders["🛒 Orders\n(downstream/upstream)"]
    Payments["💳 Payments\n(downstream)"]
    Logistics["🚚 Logistics\n(downstream)"]
    Notifications["🔔 Notifications\n(downstream)"]
    Auth["🔑 Auth\n(upstream)"]

    Catalog -->|"OHS: ProductAvailability"| Orders
    Auth -->|"OHS: UserIdentity"| Orders
    Orders -->|"ACL: OrderPlaced event"| Payments
    Orders -->|"ACL: OrderConfirmed event"| Logistics
    Payments -->|"Domain Event: PaymentCaptured"| Orders
    Logistics -->|"Domain Event: ShipmentCreated"| Notifications
    Orders -->|"Domain Event: OrderDelivered"| Notifications
```

Типы отношений:
- **OHS (Open Host Service)** — контекст предоставляет стабильный API для других.
- **ACL (Anti-Corruption Layer)** — потребитель транслирует чужую модель в свою.
- **Shared Kernel** — общий код (пакет) с явным договором на изменения.

---

### Задание 4. Anti-Corruption Layer

1. Опиши сценарий: интеграция с legacy ERP — какие поля транслируются в вашей модели?

ACL — слой трансляции, который не пускает «загрязнение» чужой модели в домен:

```go
// Внешняя модель ERP (не под нашим контролем)
type ERPProduct struct {
    ArticleNo   string  `xml:"ArticleNo"`
    Description string  `xml:"Desc"`
    PriceGross  float64 `xml:"PriceGross"`
    VATPercent  float64 `xml:"VAT"`
    StockQty    int     `xml:"Stock"`
}

// Наша доменная модель
type Product struct {
    ID          uuid.UUID
    SKU         string
    Name        string
    PriceNet    Money
    InStock     bool
}

// ACL-транслятор — живёт в infra/erp/
type ERPAdapter struct {
    client ERPClient
}

func (a *ERPAdapter) GetProduct(ctx context.Context, articleNo string) (*domain.Product, error) {
    erpProduct, err := a.client.FetchArticle(ctx, articleNo)
    if err != nil {
        return nil, fmt.Errorf("erp fetch: %w", err)
    }

    // Трансляция: ERP-специфика не попадает в домен
    netPrice := erpProduct.PriceGross / (1 + erpProduct.VATPercent/100)
    return &domain.Product{
        ID:       uuid.New(),
        SKU:      erpProduct.ArticleNo,
        Name:     erpProduct.Description,
        PriceNet: NewMoney(int64(netPrice*100), "RUB"),
        InStock:  erpProduct.StockQty > 0,
    }, nil
}
```

> 💡 Подсказка: ACL должен быть единственным местом, где используются типы внешней системы. Домен никогда не должен знать про `ERPProduct`.

---

### Задание 5. Open Host Service

1. Придумай публичный API одного контекста для других (REST/gRPC событийно) — только контракты, без кода.

Контекст **Orders** публикует OHS для потребителей:

**REST API (синхронный)**:
```
GET  /api/v1/orders/{id}           → OrderSummary
POST /api/v1/orders                ← PlaceOrderRequest
POST /api/v1/orders/{id}/cancel    → CancelOrderResult
```

**Kafka Events (асинхронный)**:
```
Topic: orders.events
  - OrderPlaced      { order_id, user_id, total_amount, items[], placed_at }
  - OrderCancelled   { order_id, reason, cancelled_at }
  - OrderDelivered   { order_id, delivered_at }
```

Принципы OHS-контракта:
- Версионирование — breaking changes только с новой версией.
- Стабильность — контракт не меняется без согласования с потребителями.
- Минимум деталей реализации — не экспортируй внутреннее состояние.

---

### Задание 6. Shared Kernel

1. Когда делить общую библиотеку допустимо, а когда лучше дублировать модели?

**Допустим Shared Kernel когда**:
- Типы действительно общие: `Money`, `UUID`, `Pagination`.
- Небольшая стабильная часть доменной модели.
- Обе команды готовы координировать изменения (ретроспективы, review).

**Лучше дублировать когда**:
- Модели похожи, но эволюционируют независимо (например, `OrderLine` в Payments и Logistics).
- Команды работают в разном темпе — изменение Shared Kernel блокирует одну из них.
- «Дублирование» — это 3-4 строки простой структуры, а не сложная логика.

> 💡 Подсказка: правило «копируй, не делись» (share nothing) допустимо для простых DTO. Делись только тем, что меняется редко и стабильно.

---

### Задание 7. Big Ball of Mud

1. Признаки «спагетти» в модуле Go — как DDD помогает планировать распил монолита?

**Признаки Big Ball of Mud в Go-коде**:
- Пакет `util` или `common` с функциями на все случаи жизни.
- `OrderService` содержит методы `SendNotification`, `UpdateInventory`, `ChargeCard`.
- Циклические импорты, обходимые через `interface{}` или рефлексию.
- SQL-запросы с JOIN по 5+ таблицам из разных «доменов».
- Тест требует поднять всю систему целиком.

**DDD как план распила**:
1. Нарисуй карту контекстов — где границы?
2. Выдели наиболее изолированный контекст (обычно Notifications).
3. Введи ACL вместо прямых вызовов.
4. Замени прямые вызовы на события.
5. Переноси контексты один за одним.

---

### Задание 8. События между контекстами

1. Список доменных событий `OrderPlaced`, `PaymentCaptured` — кто publisher, кто consumer?

| Событие | Publisher | Consumer(s) | Действие потребителя |
|---|---|---|---|
| `OrderPlaced` | Orders | Payments | Инициировать списание |
| `OrderPlaced` | Orders | Notifications | Отправить подтверждение |
| `PaymentCaptured` | Payments | Orders | Перевести заказ в статус Paid |
| `PaymentFailed` | Payments | Orders | Отменить заказ |
| `PaymentFailed` | Payments | Notifications | Уведомить о неудаче |
| `OrderShipped` | Logistics | Orders | Обновить статус |
| `OrderShipped` | Logistics | Notifications | Отправить трекинг |
| `OrderDelivered` | Logistics | Orders | Завершить заказ |

> 💡 Подсказка: события — самый слабосвязанный способ интеграции. Publisher не знает про consumers. Это особенно важно при распиле монолита — можно добавить нового consumer без изменения publisher.

---

### Задание 9. CQRS на уровне контекстов

1. В каком bounded context разделение read/write моделей оправдано с первого дня?

CQRS оправдан когда:
- **Catalog**: тысячи запросов на чтение (поиск, фильтрация) против редких записей (обновление товаров) — разные оптимизации.
- **Orders (reporting)**: аналитические отчёты требуют денормализованной проекции.
- **Notifications**: только запись (append-only log уведомлений), чтение для аудита.

CQRS избыточен для:
- **Auth**: простые CRUD-операции, низкая нагрузка.
- **Settings**: редкие изменения, редкое чтение.

---

### Задание 10. Ретроспектива

1. Один абзац: что бы ты изменил в границах контекстов после первой интеграции?

После первой интеграции часто обнаруживается, что некоторые контексты слишком велики (Orders поглощает Pricing) или слишком мелки (отдельный контекст для Email vs SMS уведомлений — лишний overhead). Граница между Catalog и Inventory часто оказывается размытой: доступность товара нужна в Catalog, но остатки управляются в Logistics. Ретроспективный вывод — начинать с более широких границ и дробить по мере роста команды, а не дробить заранее «на вырост».

---

## Полезные ссылки

- [Domain-Driven Design Reference — Eric Evans (PDF)](https://www.domainlanguage.com/ddd/reference/)
- [Context Mapping — Martin Fowler](https://martinfowler.com/bliki/BoundedContext.html)
- [Strategic DDD — Vaughn Vernon](https://vaughnvernon.com/)
- [DDD в Go — примеры от ThreeDots Labs](https://github.com/ThreeDotsLabs/wild-workouts-go-ddd-example)
- [Карта контекстов — онлайн инструмент Context Mapper](https://contextmapper.org/)

---

## Чекпоинты готовности

- [ ] Объясняю bounded context и ubiquitous language
- [ ] Строю карту контекстов и потоков данных
- [ ] Знаю ACL, OHS, shared kernel
- [ ] Связываю стратегический DDD с интеграциями
- [ ] Понимаю компромиссы shared kernel vs дублирование
