# Упражнения по сетям (Linux)

Практика на хосте Linux: адресация, маршрутизация, DNS, сокеты, диагностика, HTTP, SSH, файрвол, типичные production-сценарии.

## Окружение

- Linux-хост или VM с двумя интерфейсами (для части заданий по маршрутизации) — по возможности.
- Установи: `iproute2`, `dnsutils`/`bind9-dnsutils`, `curl`, `tcpdump`, `iperf3`, `mtr`, `nftables` или `iptables-nft`.

```bash
sudo apt update && sudo apt install -y iproute2 dnsutils curl tcpdump iperf3 mtr-tiny nftables
```

## Структура

| #  | Тема | Фокус |
|----|------|-------|
| 01 | Модель OSI и TCP/IP | уровни, инкапсуляция, порты |
| 02 | IP, маска, маршрутизация | `ip addr`, `ip route`, policy routing (обзор) |
| 03 | DNS | `dig`, `/etc/resolv.conf`, кэш, TTL |
| 04 | Сокеты и прослушивание | `ss`, `lsof`, backlog |
| 05 | Диагностика пути | `ping`, `traceroute`, `mtr`, MTU, фрагментация |
| 06 | Трафик и отладка | `tcpdump`, фильтры BPF, корреляция с приложением |
| 07 | HTTP(S) и TLS | `curl`, заголовки, SNI, цепочка сертификатов |
| 08 | SSH и туннели | ключи, `ProxyJump`, local/remote port forward |
| 09 | Файрвол | nftables: таблицы, цепочки, базовые правила |
| 10 | Сводка: отказоустойчивость и наблюдаемость | NAT (обзор), балансировка, чеклист |

Каждый файл — практические шаги и чекпоинты.

## Связь с другими модулями

- Базовый Linux: `../exercises-linux/`
- Изоляция в контейнерах: `../exercises-docker/`
