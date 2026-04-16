# Лаборатория на Alpine: OpenRC + apk + rsyslog + openssh (без systemd/Ubuntu).
# Упражнения про systemctl/journalctl/apt см. README — часть шагов лучше на VM Debian/Ubuntu.
# Сборка: docker compose build
# Запуск: docker compose up -d && ssh -p 2222 lab@localhost  (пароль: lab)

FROM alpine:3.21

ENV LANG=C.UTF-8 \
    LC_ALL=C.UTF-8

RUN apk add --no-cache \
        bash sudo shadow \
        openssh \
        openrc \
        acl attr \
        findutils tree \
        procps psmisc \
        coreutils grep sed gawk less curl ca-certificates \
        vim nano \
        util-linux parted gptfdisk \
        e2fsprogs e2fsprogs-extra dosfstools lvm2 lsof \
        logrotate rsyslog \
        iproute2 iputils bind-tools net-tools \
    && mkdir -p /run/openrc /run/lock \
    && touch /run/openrc/softlevel \
    && groupadd -f wheel \
    && useradd -m -s /bin/bash -G wheel lab \
    && echo 'lab ALL=(ALL) NOPASSWD:ALL' > /etc/sudoers.d/lab \
    && chmod 0440 /etc/sudoers.d/lab \
    && echo 'lab:lab' | chpasswd \
    && mkdir -p /var/run/sshd \
    && sed -i 's/^#\?PasswordAuthentication.*/PasswordAuthentication yes/' /etc/ssh/sshd_config \
    && sed -i 's/^#\?PermitRootLogin.*/PermitRootLogin no/' /etc/ssh/sshd_config \
    && sed -i 's/^#\?UsePAM.*/UsePAM no/' /etc/ssh/sshd_config \
    && rc-update add rsyslog default \
    && rm -rf /var/cache/apk/*

COPY entrypoint.sh /entrypoint.sh
RUN chmod +x /entrypoint.sh

EXPOSE 22

STOPSIGNAL SIGTERM

ENTRYPOINT ["/entrypoint.sh"]
