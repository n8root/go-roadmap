# 04. Сеть Docker

## Цель
Понимать bridge-сеть по умолчанию, DNS-имена сервисов, publish портов, изоляцию сетей.

---

## Задания

### Задание 1. Порт publishing
1. Запусти `docker run -d -p 8080:80 nginx:alpine`.
2. С хоста: `curl -I http://127.0.0.1:8080` — статус 200?

```sh
docker run -d --name web -p 8080:80 nginx:alpine
curl -I http://127.0.0.1:8080
# HTTP/1.1 200 OK
# Server: nginx/1.25.4
# Content-Type: text/html
# Content-Length: 615
```

> 💡 Подсказка: синтаксис `-p host_port:container_port`. Можно привязать к конкретному интерфейсу: `-p 127.0.0.1:8080:80` — тогда порт доступен только локально, не из внешней сети.

### Задание 2. Список сетей
1. `docker network ls` — сети bridge, host, none.
2. `docker network inspect bridge` — подсеть и контейнеры.

```sh
docker network ls
# NETWORK ID     NAME      DRIVER    SCOPE
# a1b2c3d4e5f6   bridge    bridge    local    ← дефолтная bridge-сеть
# b2c3d4e5f6a7   host      host      local    ← сеть хоста
# c3d4e5f6a7b8   none      null      local    ← изоляция

docker network inspect bridge --format '{{json .IPAM.Config}}'
# [{"Subnet":"172.17.0.0/16","Gateway":"172.17.0.1"}]
```

**Схема bridge-сети по умолчанию:**
```
  Хост (eth0: 192.168.1.10)
    │
    │  docker0 (bridge): 172.17.0.1/16
    ├─────────────────────────────────────┐
    │                                     │
  veth0 ──► Container A: 172.17.0.2    veth1 ──► Container B: 172.17.0.3
  (nginx)                               (app)

  Трафик A → B идёт через docker0
  Трафик хост → A: iptables DNAT 0.0.0.0:8080 → 172.17.0.2:80
```

### Задание 3. DNS в user-defined network
1. `docker network create labnet`
2. Запусти два alpine в `labnet` с именами `--name a` и `--name b`.
3. Из `a`: `ping -c2 b` — резолвится ли имя?

```sh
docker network create labnet
# Создаётся сеть 172.18.0.0/16 (или следующая свободная подсеть)

docker run -d --name a --network labnet alpine sleep 300
docker run -d --name b --network labnet alpine sleep 300

# DNS-резолюция между контейнерами:
docker exec a ping -c2 b
# PING b (172.18.0.3): 56 data bytes
# 64 bytes from 172.18.0.3: icmp_seq=0 ttl=64 time=0.094 ms
# 64 bytes from 172.18.0.3: icmp_seq=1 ttl=64 time=0.078 ms

# Резолвинг через getent:
docker exec a getent hosts b
# 172.18.0.3      b
```

**Важно**: DNS-резолюция по имени контейнера работает **только** в user-defined сетях. В дефолтной bridge-сети (`172.17.0.0/16`) DNS не работает — контейнеры могут общаться только по IP-адресам.

> 💡 Подсказка: Docker запускает встроенный DNS-резолвер на `127.0.0.11:53` внутри каждого контейнера в user-defined сети. Он резолвит имена контейнеров, сервисов Compose и алиасы.

### Задание 4. DNS в docker compose

```sh
# Посмотреть DNS-разрешение в сети compose:
docker compose up -d

# Подключиться к сети compose и проверить DNS:
docker run --rm \
  --network exercises-docker_default \
  alpine getent hosts redis
# 172.20.0.2    redis

# Или exec в существующий контейнер:
docker exec docker-lab-whoami getent hosts redis
# 172.20.0.2    redis
```

> 💡 Подсказка: имя сети compose формируется как `<папка_проекта>_default`. Можно задать явно: `networks: mynet: name: mynet`.

### Задание 5. host network
1. `docker run --rm --network host alpine ip addr` — сравни с bridge: когда уместен host network?

```sh
# Bridge: контейнер видит только свои виртуальные интерфейсы
docker run --rm alpine ip addr
# 1: lo: ... 127.0.0.1/8
# 14: eth0@if15: ... 172.17.0.4/16   ← виртуальный veth

# Host: контейнер видит все интерфейсы хоста
docker run --rm --network host alpine ip addr
# 1: lo: ... 127.0.0.1/8
# 2: eth0: ... 192.168.1.10/24       ← реальный интерфейс хоста
# 3: docker0: ... 172.17.0.1/16      ← bridge Docker
```

**Когда использовать host network**:
- Максимальная производительность сети (без NAT overhead) — для высоконагруженных сервисов
- Приложения, которые сами управляют сетевыми интерфейсами (мониторинг, VPN)
- Доступ к сервисам на портах хоста без expose (`localhost:5432` PostgreSQL)

**Риски**: контейнер может занять любой порт хоста, нет сетевой изоляции.

### Задание 6. none
1. `docker run --rm --network none alpine ip addr` — зачем изолировать сеть полностью?

```sh
docker run --rm --network none alpine ip addr
# 1: lo: <LOOPBACK,UP,LOWER_UP> mtu 65536
#     inet 127.0.0.1/8     ← только loopback, никакой внешней сети!

docker run --rm --network none alpine ping -c1 google.com
# ping: bad address 'google.com'
```

**Применение `--network none`**:
- Обработка данных без сетевого доступа (data processing pipelines)
- Безопасное выполнение недоверенного кода
- Тестирование поведения приложения при отсутствии сети
- Cryptographic operations — чтобы гарантировать отсутствие утечки данных

### Задание 7. Порт конфликтует

```sh
# Первый контейнер — работает:
docker run -d --name web1 -p 8080:80 nginx:alpine

# Второй контейнер на том же порту — ошибка:
docker run -d --name web2 -p 8080:80 nginx:alpine
# docker: Error response from daemon: driver failed programming external
# connectivity on endpoint web2 (...):
# Bind for 0.0.0.0:8080 failed: port is already allocated.

# Решение: использовать разные host-порты:
docker run -d --name web2 -p 8081:80 nginx:alpine
```

> 💡 Подсказка: каждый host-порт может слушать только один процесс. Для балансировки нескольких реплик используй reverse proxy (nginx, traefik) или диапазон портов: `-p 8080-8082:80`.

### Задание 8. IPv6 (обзор)

```sh
# Проверка включения IPv6 в Docker daemon:
cat /etc/docker/daemon.json
# {"ipv6": true, "fixed-cidr-v6": "fd00::/80"}

# Без IPv6 в daemon:
docker run --rm alpine ip -6 addr
# (нет IPv6 адресов кроме ::1)
```

IPv6 в проде нужен при работе с ISP/CDN, требующими IPv6, или в Kubernetes-кластерах с dual-stack конфигурацией.

### Задание 9. Связь с iptables/NAT

Docker автоматически добавляет правила iptables для publish портов. Пример для `-p 8080:80`:

```sh
# Просмотр правил NAT:
sudo iptables -t nat -L DOCKER -n --line-numbers
# Chain DOCKER (2 references)
# num  target     prot  opt  source     destination
# 1    RETURN     all   --   0.0.0.0/0  0.0.0.0/0    /* ... */
# 2    DNAT       tcp   --   0.0.0.0/0  0.0.0.0/0    tcp dpt:8080 to:172.17.0.2:80

# DNAT: пакет на порт 8080 хоста перенаправляется на 172.17.0.2:80 (контейнер)
```

Цепочка обработки пакета:
```
Входящий пакет → PREROUTING (DNAT 8080→172.17.0.2:80)
             → Маршрутизация → FORWARD (DOCKER-USER, DOCKER chain)
             → Контейнер на 172.17.0.2:80
```

> 💡 Подсказка: `docker run -p 8080:80` добавляет правило DNAT в iptables. Docker управляет этими правилами автоматически — не редактируй их вручную, иначе после рестарта Docker они будут перезаписаны.

### Задание 10. Сводка: схема коммуникации

```
  Браузер (хост) ──► :8080 ──► iptables DNAT ──► Container A (nginx :80)
                                                        │
                                               Docker DNS (127.0.0.11)
                                                        │
                                              Container B (app :3000)
                                              (по имени: http://app:3000)
                                                        │
                                              Container C (redis :6379)
                                              (по имени: redis:6379)

  Все контейнеры — в одной user-defined сети (labnet / compose default)
  DNS резолвит имена: nginx → 172.20.0.2, app → 172.20.0.3, redis → 172.20.0.4
```

Создание кастомной сети с заданной подсетью:
```sh
docker network create \
  --driver bridge \
  --subnet 10.10.0.0/24 \
  --gateway 10.10.0.1 \
  --opt "com.docker.network.bridge.name=mybridge" \
  mynetwork
```

---

## Полезные ссылки

- [Docker networking overview](https://docs.docker.com/network/)
- [Use bridge networks](https://docs.docker.com/network/bridge/)
- [Docker and iptables](https://docs.docker.com/network/packet-filtering-firewalls/)
- [Networking in Compose](https://docs.docker.com/compose/networking/)
- [Container networking — deep dive](https://www.youtube.com/watch?v=6v_BDHIgOY8)

---

## Чекпоинты готовности

- [ ] Понимаю publish `-p host:container`
- [ ] Знаю DNS между контейнерами в одной сети
- [ ] Различаю bridge, host, none
- [ ] Понимаю конфликт портов и NAT
- [ ] Связываю compose-сервисы по имени
