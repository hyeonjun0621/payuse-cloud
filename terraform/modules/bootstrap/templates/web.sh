#!/usr/bin/env bash
# G1용 web 구성: 시험용 HTTPS 응답과 keepalived.
# HAProxy, 앱, 계량은 다음 단계에서 추가한다.
set -euo pipefail

vip="$(cat /etc/payuse/vip)"
tls=/etc/payuse/tls
iface="$(ip -o -4 route show default | awk '{print $5; exit}')"

install -d -m 0700 "$tls"
if [ ! -s "$tls/key.pem" ]; then
  openssl req -x509 -newkey rsa:2048 -nodes -days 30 -subj "/CN=payuse-g1" \
    -addext "subjectAltName=IP:$vip" -keyout "$tls/key.pem" -out "$tls/cert.pem" 2>/dev/null
  chmod 0600 "$tls/key.pem"
fi

rm -f /etc/nginx/sites-enabled/default
install -m 0644 /etc/payuse/nginx-g1.conf /etc/nginx/conf.d/payuse-g1.conf
nginx -t

sed "s/__IFACE__/$iface/" /etc/payuse/keepalived.conf >/etc/keepalived/keepalived.conf
chmod 0600 /etc/keepalived/keepalived.conf
keepalived -t -f /etc/keepalived/keepalived.conf

if [ -d /run/systemd/system ]; then
  systemctl enable nginx keepalived
  systemctl restart nginx
  systemctl restart keepalived
fi
