#!/bin/sh
set -e

# OpenRC в контейнере: без этого rc-service не стартует сервисы
mkdir -p /run/openrc /run/lock
: > /run/openrc/softlevel

ssh-keygen -A

# Логи в файлы (аналог части сценариев с rsyslog/journal)
rc-service rsyslog start 2>/dev/null || true

exec /usr/sbin/sshd -D -e
