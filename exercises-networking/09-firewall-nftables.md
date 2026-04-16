# 09. Файрвол: nftables (или ufw)

## Цель
Понимать таблицы, цепочки, правила фильтрации; открыть только нужные порты; не потерять доступ по SSH.

---

## Задания

### Задание 1. Концепция

1. Разница stateless и stateful фильтрации; зачем conntrack для `ct state`.

**Stateless** проверяет каждый пакет независимо (src IP, dst IP, порт, протокол). **Stateful** знает о соединении и пропускает ответные пакеты автоматически через `conntrack`.

```text
# Stateful: разрешить установленные соединения — не надо прописывать обратный трафик вручную
ct state established,related accept
ct state invalid drop
```

Без `ct state established,related accept` при разрешении только входящего SSH ответы от сервера блокировались бы.

### Задание 2. ufw (упрощённый фронт)

1. `sudo ufw status verbose` — текущее состояние.
2. `sudo ufw allow OpenSSH` **перед** `sudo ufw enable` — порядок действий на удалённом сервере.

> 💡 Подсказка: на удалённом сервере **всегда** сначала `ufw allow OpenSSH`, только потом `ufw enable`. Иначе потеряешь SSH-доступ.

```bash
sudo ufw status verbose
# Status: inactive   (или active)

sudo ufw allow OpenSSH          # разрешить SSH (port 22)
sudo ufw allow 80/tcp           # HTTP
sudo ufw allow 443/tcp          # HTTPS
sudo ufw enable
sudo ufw status numbered        # пронумерованный список правил
```

Типичный вывод `ufw status verbose`:
```
Status: active
Logging: on (low)
Default: deny (incoming), allow (outgoing), disabled (routed)
New profiles: skip

To                         Action      From
--                         ------      ----
22/tcp                     ALLOW IN    Anywhere
80/tcp                     ALLOW IN    Anywhere
443/tcp                    ALLOW IN    Anywhere
```

### Задание 3. nftables: просмотр

1. `sudo nft list ruleset` — текущий набор правил (если используется nft).
2. Сравни с `iptables-nft` legacy.

```bash
sudo nft list ruleset
# Пример вывода:
# table inet filter {
#     chain input {
#         type filter hook input priority filter; policy drop;
#         ct state established,related accept
#         iif "lo" accept
#         tcp dport 22 accept
#     }
# }

# legacy iptables через nft-backend:
sudo iptables-legacy-save   # или iptables -L -n -v
sudo nft list tables        # список таблиц
```

**Отличия nftables от iptables:**
- Одна утилита `nft` вместо `iptables`/`ip6tables`/`arptables`
- Семейство `inet` охватывает IPv4 и IPv6 одновременно
- Поддержка наборов (`set`), map, счётчиков нативно
- Атомарная перезагрузка правил

### Задание 4. Минимальное правило INPUT

1. На **локальной VM** добавь правило: разрешить SSH (22), дропать остальное по умолчанию — **с консолью спасения**.
2. Проверь доступ с другой машины.

> 💡 Подсказка: перед применением правил убедись, что есть резервный способ войти (консоль провайдера, физический доступ). Добавь `at now + 5 minutes` → `nft flush ruleset` для автоматического отката.

```bash
# Создай файл конфигурации
cat > /tmp/firewall.nft << 'EOF'
table inet filter {
    chain input {
        type filter hook input priority filter; policy drop;

        # Loopback всегда разрешён
        iif lo accept

        # Установленные и связанные соединения
        ct state established,related accept

        # Невалидные пакеты сбрасываем
        ct state invalid drop

        # SSH — разрешить
        tcp dport 22 accept

        # ICMP для ping и диагностики
        ip protocol icmp accept
        ip6 nexthdr icmpv6 accept
    }

    chain forward {
        type filter hook forward priority filter; policy drop;
    }

    chain output {
        type filter hook output priority filter; policy accept;
    }
}
EOF

# Применить (временно, для теста):
sudo nft -f /tmp/firewall.nft

# Проверить:
sudo nft list ruleset

# Для постоянного сохранения (Debian/Ubuntu):
sudo cp /tmp/firewall.nft /etc/nftables.conf
sudo systemctl enable nftables
sudo systemctl restart nftables
```

### Задание 5. Loopback

1. Почему lo обычно разрешают полностью?

Интерфейс `lo` (loopback) используется для внутренней коммуникации на хосте: localhost, Unix-сокеты через TCP/IP, Docker-сети, приложения, слушающие `127.0.0.1`. Блокировка loopback сломает многие сервисы.

```bash
# В nftables:
iif lo accept   # принять всё с loopback

# Без этого правила, например, curl localhost:8080 может не работать,
# если приложение подключается к 127.0.0.1:postgres
```

### Задание 6. NAT (обзор)

1. `nft` masquerade для выхода в интернет — где в типичном home router?

```bash
# SNAT через masquerade (IP назначается динамически с интерфейса):
table ip nat {
    chain postrouting {
        type nat hook postrouting priority srcnat; policy accept;
        oif "eth0" masquerade   # "eth0" — внешний интерфейс
    }
}

# Включить IP forwarding (обязательно!):
echo 1 > /proc/sys/net/ipv4/ip_forward
# Постоянно: в /etc/sysctl.conf
# net.ipv4.ip_forward = 1

# DNAT (proxypass порта 80 внутрь):
table ip nat {
    chain prerouting {
        type nat hook prerouting priority dstnat; policy accept;
        tcp dport 80 dnat to 192.168.1.10:8080
    }
}
```

### Задание 7. Логирование

1. Добавь логирование дропов (rate-limited) — осторожно с объёмом логов.

```bash
# В цепочке input перед финальным drop:
chain input {
    type filter hook input priority filter; policy drop;
    # ... accept rules ...

    # Логировать дропы (не более 5 пакетов в секунду):
    limit rate 5/second log prefix "nft drop: " level warn
    drop
}

# Просмотр логов:
journalctl -k | grep "nft drop"
# или dmesg | grep "nft drop"
```

> 💡 Подсказка: rate limit обязателен — без него лавинообразный трафик заполнит диск логами за минуты.

### Задание 8. IPv6

1. Убедись, что не открыл только IPv4, забыв про `ip6 tables` / inet family в nft.

```bash
# Неправильно: только IPv4
table ip filter { ... }   # только IPv4

# Правильно: и IPv4, и IPv6 через семейство inet
table inet filter { ... }   # охватывает оба стека

# Проверить:
sudo nft list ruleset | grep "table"
# table inet filter  ← правильно
# table ip filter    ← только IPv4, IPv6 не защищён!

# Проверить IPv6-доступность:
curl -6 https://ipv6.google.com    # только через IPv6
ip -6 addr show
```

Типичная ошибка: блокируешь порт 22 в `iptables`, но оставляешь его открытым в `ip6tables`. Сканер находит его через IPv6.

### Задание 9. Docker и firewall

1. Кратко: почему правила Docker могут обходить ufw — где искать конфликт?

Docker вставляет правила в цепочку `DOCKER` (iptables) с более высоким приоритетом, обходя пользовательские `INPUT`/`FORWARD` правила ufw. Это известная проблема.

```bash
# Проблема: Docker публикует порт 8080, хотя ufw его блокирует
docker run -p 8080:80 nginx   # порт всё равно доступен снаружи!

# Диагностика:
sudo iptables -L DOCKER -n -v       # правила Docker
sudo iptables -L FORWARD -n -v      # ufw forward rules

# Решение 1: binding только на localhost
docker run -p 127.0.0.1:8080:80 nginx   # только локально

# Решение 2: Docker с --iptables=false в /etc/docker/daemon.json
# (требует ручного управления маршрутизацией)

# Решение 3: ufw-docker инструмент (третья сторона)
```

> 💡 Подсказка: если нужна строгая изоляция контейнеров через ufw, используй `127.0.0.1:host_port:container_port` при публикации портов.

### Задание 10. Чеклист

1. Перед изменением firewall: консоль провайдера, таймер отката, бэкап правил.

**Чеклист безопасного изменения firewall:**

```bash
# 1. Сохрани текущие правила (бэкап)
sudo nft list ruleset > /root/firewall-backup-$(date +%Y%m%d-%H%M).nft
# или для ufw:
sudo ufw show raw > /root/ufw-backup-$(date +%Y%m%d-%H%M).txt

# 2. Убедись, что есть консоль спасения (OOB access)
# - VPS: консоль провайдера (Hetzner, DO, AWS EC2 Console)
# - Физический сервер: IPMI/iDRAC

# 3. Добавь таймер отката (at job)
echo "nft flush ruleset; nft -f /root/firewall-backup-*.nft" | at now + 10 minutes

# 4. Применяй изменения итеративно, проверяя каждый шаг

# 5. После проверки — отменить таймер
atq          # список заданий
atrm <job#>  # удалить задание
```

---

## Полезные ссылки

- [nftables wiki — Quick reference](https://wiki.nftables.org/wiki-nftables/index.php/Quick_reference-nftables_in_10_minutes)
- [nftables — Configuring chains](https://wiki.nftables.org/wiki-nftables/index.php/Configuring_chains)
- [ufw документация Ubuntu](https://help.ubuntu.com/community/UFW)
- [Docker и iptables](https://docs.docker.com/network/iptables/)
- [ArchWiki: nftables](https://wiki.archlinux.org/title/nftables)

---

## Чекпоинты готовности

- [ ] Понимаю stateful фильтрацию и порядок правил
- [ ] Безопасно включаю ufw/nft на тестовой машине
- [ ] Знаю про loopback и IPv6
- [ ] Понимаю место NAT
- [ ] Осторожен с удалённым доступом при экспериментах
