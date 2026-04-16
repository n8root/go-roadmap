# 10. Сводка: надёжность, наблюдаемость, типичные схемы

## Цель
Собрать целостную картину: от хоста до балансировщика; чеклисты для инцидентов и проектирования.

---

## Задания

### Задание 1. Отказоустойчивость L3/L4

1. Опиши разницу между active-passive и active-active на уровне маршрутизации (VRRP/Anycast — концептуально).

**VRRP (Virtual Router Redundancy Protocol) — концепция:**

```
Active-Passive (VRRP):
──────────────────────
      Virtual IP: 192.168.1.1 (VIP)
           ↓
  ┌────────────────┐     ┌────────────────┐
  │  Router A      │     │  Router B      │
  │  (MASTER)      │     │  (BACKUP)      │
  │  prio=200      │     │  prio=100      │
  │  реально       │     │  пассивный,    │
  │  держит VIP    │     │  слушает VRRP  │
  └────────────────┘     └────────────────┘
         ↕ VRRP advertisement (224.0.0.18)
         
  Failover: если Router A упал → Router B захватывает VIP
  Время переключения: 3× advertisement interval ≈ 3 секунды

Active-Active (ECMP / Anycast):
───────────────────────────────
  Один и тот же IP объявляется несколькими узлами.
  Маршрутизаторы используют ECMP (Equal-Cost Multi-Path).
  
  [Клиенты] → anycast 1.1.1.1
                    ↓ BGP
          ┌─────────┴──────────┐
    [ЦОД Москва]         [ЦОД Берлин]
    1.1.1.1 сервер       1.1.1.1 сервер
    
  Каждый клиент попадает к ближайшему узлу (по метрике BGP).
  При падении одного ЦОД — BGP перестаёт анонсировать его маршрут.
```

**keepalived** — популярная реализация VRRP для Linux:

```bash
# /etc/keepalived/keepalived.conf (упрощённый пример для MASTER)
vrrp_instance VI_1 {
    state MASTER
    interface eth0
    virtual_router_id 51        # ID группы (одинаковый на MASTER и BACKUP)
    priority 200                # MASTER имеет больший приоритет
    advert_int 1                # интервал VRRP advertisement (секунды)
    authentication {
        auth_type PASS
        auth_pass secret123     # пароль для предотвращения ложных MASTER
    }
    virtual_ipaddress {
        192.168.1.100/24        # VIP, который перемещается при failover
    }
    # Скрипт проверки здоровья: если падает nginx → понизить приоритет
    track_script {
        chk_nginx
    }
}

vrrp_script chk_nginx {
    script "/usr/bin/systemctl is-active nginx"
    interval 2
    weight -100     # при падении уменьшить приоритет на 100 (BACKUP станет MASTER)
}
```

### Задание 2. Балансировка L7

1. Зачем health check у балансировщика; что проверять (TCP vs HTTP GET)?

**Виды health check с примерами:**

```
TCP health check:
─────────────────
Балансировщик открывает TCP-соединение к backend:port
✓ Успех: соединение установлено (3-way handshake)
✗ Провал: connection refused или timeout
Минус: не проверяет, что приложение реально работает
       (порт открыт, но nginx отдаёт 502)

HTTP health check (рекомендуется):
────────────────────────────────────
Балансировщик делает GET /health к backend
✓ Успех: HTTP 200 OK
✗ Провал: HTTP 5xx, timeout, connection refused

Пример endpoint /health (Go):
```

```go
// Минимальный health check endpoint
http.HandleFunc("/health", func(w http.ResponseWriter, r *http.Request) {
    // Проверяем критические зависимости
    if err := db.PingContext(r.Context()); err != nil {
        http.Error(w, "db unavailable", http.StatusServiceUnavailable)
        return
    }
    if err := redisClient.Ping(r.Context()).Err(); err != nil {
        http.Error(w, "redis unavailable", http.StatusServiceUnavailable)
        return
    }
    w.WriteHeader(http.StatusOK)
    json.NewEncoder(w).Encode(map[string]string{"status": "ok"})
})
```

```
Пример конфигурации nginx upstream с health check:

upstream app_servers {
    server 10.0.1.10:8080 max_fails=3 fail_timeout=30s;
    server 10.0.1.11:8080 max_fails=3 fail_timeout=30s;
    server 10.0.1.12:8080 max_fails=3 fail_timeout=30s;
}
# fail_timeout: исключить backend на 30 сек после 3 провалов
```

### Задание 3. NAT и hairpin

1. Проблема: клиент во внутренней сети не может зайти на публичный IP сервиса — hairpin NAT.

```
Проблема (без hairpin NAT):
────────────────────────────
[Клиент 10.0.1.5] → пакет к 203.0.113.10 (pub IP сервера)
                    ↓
             [Роутер 10.0.1.1]
             Роутер видит: dst = 203.0.113.10 (это его собственный IP!)
             Зависимость от реализации: некоторые роутеры дропают такой трафик
             или не делают DNAT назад в LAN

Решение — Hairpin NAT (NAT loopback):
───────────────────────────────────────
[Клиент 10.0.1.5] → 203.0.113.10:80
         ↓
[Роутер] DNAT: dst=203.0.113.10:80 → 10.0.1.50:80 (внутренний сервер)
         SNAT: src=10.0.1.5 → 203.0.113.10 (чтобы ответ вернулся через роутер)
         ↓
[Сервер 10.0.1.50] видит src=203.0.113.10, отвечает роутеру
         ↓
[Роутер] обратный SNAT → доставляет ответ клиенту

# В nftables:
nft add rule ip nat prerouting iifname "eth1" tcp dport 80 dnat to 10.0.1.50:80
nft add rule ip nat postrouting iifname "eth1" oifname "eth1" masquerade
```

> 💡 Подсказка: более чистое решение — split DNS: внутри сети `myservice.com` резолвится в `10.0.1.50` (внутренний IP), снаружи — в `203.0.113.10` (публичный). Тогда hairpin NAT не нужен.

### Задание 4. Мониторинг

1. Какие метрики сети критичны: ошибки интерфейса, дискарды, retransmit TCP, RTT?

**Таблица ключевых сетевых метрик с порогами:**

| Метрика                          | Команда сбора                             | Нормально      | Требует внимания   |
|----------------------------------|-------------------------------------------|----------------|--------------------|
| **Ошибки на интерфейсе (RX/TX)** | `ip -s link show eth0`                   | 0              | > 0/мин            |
| **Дискарды пакетов**             | `ip -s link` → `RX dropped`              | 0              | > 0.1% от трафика  |
| **TCP ретрансмиты**              | `ss -s` или `netstat -s | grep retrans`  | < 0.1% сегментов| > 1%              |
| **RTT к шлюзу**                  | `ping -c 100 gateway`                    | < 5 мс (LAN)   | > 10 мс (LAN)      |
| **RTT к внешним серверам**       | `mtr --report`                           | зависит от пути| > 2× нормального   |
| **Потери пакетов**               | `ping -c 100` или mtr Loss%              | 0%             | > 0.5%             |
| **Использование полосы**         | `iftop`, `nethogs`, `vnstat`             | < 80% linespeed| > 90%              |
| **Conntrack таблица**            | `wc -l /proc/net/nf_conntrack`           | < 80% max      | > 80% max          |
| **TIME_WAIT количество**         | `ss -s | grep "time-wait"`               | < 10 000       | > 50 000           |
| **SYN flood индикатор**          | `netstat -s | grep "SYN flood"`          | 0              | > 0                |

```bash
# Быстрый дашборд сетевых метрик
$ watch -n 1 'echo "=== Interface Errors ===" && ip -s link show eth0 | grep -A4 "RX:\|TX:" && \
              echo "=== TCP Stats ===" && ss -s && \
              echo "=== Connections ===" && ss -s | grep -E "estab|time-wait"'

# TCP ретрансмиты (из /proc/net/snmp)
$ awk '/^Tcp:/{getline; print "Retrans:", $13, "OutSegs:", $11}' /proc/net/snmp
```

### Задание 5. Инцидент playbook

1. Составь 10 шагов: «сайт недоступен» — dig, curl, mtr, ss на сервере, логи приложения.

**Пошаговый playbook: «сайт недоступен»**

```bash
# ШАГ 1: Базовая связность с нашей стороны
$ ping -c 3 8.8.8.8
# → работает: наш интернет OK
# → не работает: проблема с нашим интернетом/роутером

# ШАГ 2: DNS разрешение
$ dig mysite.com A +short
$ dig @8.8.8.8 mysite.com A +short    # без кэша резолвера
# → нет ответа: DNS-сервер недоступен или запись удалена
# → разные IP: кэш устарел, TTL истёк

# ШАГ 3: Доступность по IP (ping и traceroute)
$ ping -c 5 93.184.216.34
$ mtr -rwzc 20 93.184.216.34
# → timeout: нет маршрута или файрвол блокирует ICMP
# → потери на конкретном хопе: нашли проблемный узел

# ШАГ 4: TCP-доступность порта
$ curl -v --connect-timeout 5 https://mysite.com -o /dev/null -w '%{http_code}'
# → "Connection refused": сервис не слушает на порту
# → timeout: файрвол дропает пакеты (не RST)
# → HTTP 5xx: сервис слушает, но ошибка приложения

# ШАГ 5: На сервере — слушает ли сервис?
$ ssh user@server
$ ss -lntp sport = :80
$ ss -lntp sport = :443
# → нет LISTEN: сервис упал

# ШАГ 6: Статус процесса/сервиса
$ systemctl status nginx      # или: docker ps, pm2 status
$ journalctl -u nginx --since "10 minutes ago" | tail -50

# ШАГ 7: Файрвол на сервере
$ sudo nft list ruleset | grep -E "accept|drop|reject"
$ sudo ufw status

# ШАГ 8: Ресурсы сервера
$ free -h          # память
$ df -h            # диск (логи забили?)
$ uptime           # нагрузка
$ ss -s            # количество соединений

# ШАГ 9: Логи приложения
$ tail -100 /var/log/nginx/error.log
$ journalctl -u myapp --since "30 minutes ago"

# ШАГ 10: Внешняя проверка
$ curl -v https://downforeveryoneorjustme.com/mysite.com
# или: ping от разных регионов через https://ping.pe/
```

### Задание 6. Zero trust (обзор)

1. Одним абзацем: чем дополняет классический perimeter firewall.

Классический perimeter: «всё внутри — доверенное, всё снаружи — нет». Взлом одного хоста внутри даёт доступ ко всему. **Zero Trust** исходит из принципа «никому не доверяй по умолчанию», даже внутри сети: каждый запрос аутентифицируется и авторизуется, трафик шифруется даже между сервисами (mTLS), доступ предоставляется только к конкретным ресурсам (least privilege). Реализуется через: service mesh (Istio, Linkerd), VPN (WireGuard с identity-based routing), SPIFFE/SPIRE для идентификации сервисов.

### Задание 7. DDoS (обзор)

1. Разница volumetric vs application-layer flood; где защита (провайдер, CDN, rate limit).

```
Типы DDoS:

Volumetric (объёмный):
  Цель: забить канал провайдера (100+ Gbps UDP flood, ICMP flood)
  Симптом: канал насыщен, весь трафик к хосту не проходит
  Защита: провайдер (null-routing/scrubbing), Anycast CDN (Cloudflare absorbs)

Protocol attack:
  Цель: истощить ресурсы сетевого стека (SYN flood → исчерпание backlog)
  Симптом: сервер недоступен, но канал свободен
  Защита: SYN cookies (sysctl net.ipv4.tcp_syncookies=1), CDN, правила файрвола

Application-layer (L7):
  Цель: HTTP flood — имитация легитимных запросов
  Симптом: сервер перегружен CPU, БД, normal-looking трафик
  Защита: rate limiting (nginx limit_req), CAPTCHA, WAF, CDN (bot detection)

Защита по уровням:
Провайдер → CDN/Anycast → WAF → Rate Limiting → Приложение
(volumetric)  (L3/L4)   (L7)   (приложение)   (код)
```

### Задание 8. Сегментация

1. Зачем отдельная VLAN для БД и только ACL между app и db tier?

```
Без сегментации:
[Интернет] → [App server] ←→ [DB server] ←→ [Cache]
                    ↑
       Если App взломан — атакующий видит всё

С сегментацией (Network Segmentation):
             ACL: только 5432/tcp         ACL: только 6379/tcp
[Интернет] → [DMZ VLAN] ──────────────► [App VLAN] ──────────────► [DB VLAN]
              80, 443                    только от App tier           PostgreSQL
                                         к DB VLAN

Преимущества:
- Взлом App-сервера не даёт прямого доступа к БД (ACL блокирует)
- Можно логировать и инспектировать трафик между тирами
- Соответствие compliance (PCI DSS, HIPAA требуют изоляции данных)
```

### Задание 9. Документация сети

1. Создай схему своей учебной среды: подсети, шлюзы, сервисы, порты (без секретов).

```bash
# Полезные команды для сбора информации о сети
ip -br addr           # все интерфейсы и адреса
ip route              # таблица маршрутизации
ss -lntp              # listening сервисы
docker network ls     # docker сети
docker network inspect bridge  # подсети docker
cat /etc/resolv.conf  # DNS серверы
```

**Шаблон документации:**

```
Учебная среда:
═══════════════
Хост: Ubuntu 22.04, hostname=dev-server
LAN: 192.168.1.0/24, шлюз: 192.168.1.1
DNS: 1.1.1.1, 8.8.8.8

Интерфейсы:
  eth0: 192.168.1.10/24  (LAN)
  lo:   127.0.0.1/8

Сервисы:
  nginx:    0.0.0.0:80, 0.0.0.0:443
  postgres: 127.0.0.1:5432 (только loopback)
  redis:    127.0.0.1:6379 (только loopback)
  sshd:     0.0.0.0:22

Docker:
  docker0: 172.17.0.0/16
  myapp:   172.18.0.0/16
```

### Задание 10. Самопроверка

1. Пройдись по всем чекпоинтам модулей 01–09 и отметь, что ещё требует повторения.

**Сводная карта тем:**

| Модуль | Тема | Ключевые инструменты |
|--------|------|---------------------|
| 01 | OSI, TCP/IP, инкапсуляция | `ping`, `traceroute`, RFC |
| 02 | IP, маршруты, NAT | `ip addr`, `ip route`, `ip neigh` |
| 03 | DNS | `dig`, `resolvectl`, `/etc/resolv.conf` |
| 04 | Сокеты, TCP-состояния | `ss`, `lsof`, `nc` |
| 05 | Диагностика пути | `ping`, `mtr`, `traceroute`, `iperf3` |
| 06 | Захват трафика | `tcpdump`, Wireshark, BPF |
| 07 | HTTP, TLS, curl | `curl`, `openssl s_client` |
| 08 | SSH, туннели | `ssh -L/R/J`, `~/.ssh/config` |
| 09 | Файрвол | `nft`, `ufw`, conntrack |
| 10 | Продакшн | мониторинг, playbook, VRRP |

---

## Полезные ссылки

- [The Linux Network Administrator's Guide](https://tldp.org/LDG/nag2/) — полный гайд по сетям Linux
- [Brendan Gregg — Linux Performance](https://www.brendangregg.com/linuxperf.html) — инструменты диагностики производительности
- [Google SRE Book — Chapter on Monitoring](https://sre.google/sre-book/monitoring-distributed-systems/) — принципы мониторинга от Google SRE
- [RFC 7348 — VXLAN](https://www.rfc-editor.org/rfc/rfc7348) — сетевая виртуализация в датацентрах
- [Cloudflare Learning Center](https://www.cloudflare.com/learning/) — сети, безопасность, DDoS — понятным языком

---

## Чекпоинты готовности

- [ ] Понимаю уровни отказоустойчивости и health checks
- [ ] Знаю типичные симптомы NAT и TCP retransmit
- [ ] Есть личный playbook диагностики
- [ ] Понимаю роль CDN и провайдера при DDoS
- [ ] Могу описать сегментацию и мониторинг на высоком уровне
