# 템플릿 시험 전용 이미지. 배포에는 쓰지 않는다.
FROM ubuntu:24.04
RUN apt-get update -q && DEBIAN_FRONTEND=noninteractive apt-get install -y -q --no-install-recommends \
    ufw curl keepalived haproxy openssl git ca-certificates logrotate iproute2 iptables cloud-init python3-yaml openssh-server procps netcat-openbsd \
    && rm -rf /var/lib/apt/lists/*
