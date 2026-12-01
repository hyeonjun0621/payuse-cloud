#!/usr/bin/env bash
# web: 인증서, HAProxy, keepalived 설정을 만들고 켠다. 다시 실행해도 안전하다.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
set -a
. /etc/payuse/node.env
. /etc/payuse/secrets.env
set +a

umask 077
if [ ! -s /etc/haproxy/payuse.pem ]; then
  t="$(mktemp -d)"
  openssl req -x509 -newkey rsa:2048 -nodes -days 90 -subj "/CN=payuse" -addext "subjectAltName=IP:$VIP" \
    -keyout "$t/key" -out "$t/cert" 2>/dev/null
  cat "$t/cert" "$t/key" >/etc/haproxy/payuse.pem
  rm -rf "$t"
fi

sed -e "s/@NODE@/$NODE/g" -e "s/@WEB_1_IP@/$WEB_1_IP/g" -e "s/@WEB_2_IP@/$WEB_2_IP/g" \
  "$here/web/haproxy.cfg.template" >/etc/haproxy/haproxy.cfg
haproxy -c -q -f /etc/haproxy/haproxy.cfg

install -m 0755 "$here/web/check-web.sh" /usr/local/bin/payuse-check-web
iface="$(ip -o -4 route show default | awk '{print $5; exit}')"
if [ "$NODE" = web-1 ]; then state=MASTER priority=110; else state=BACKUP priority=100; fi
sed -e "s/@IFACE@/$iface/" -e "s/@STATE@/$state/" -e "s/@PRIORITY@/$priority/" -e "s/@VIP@/$VIP/" \
  -e "s/@VRRP_AUTH_PASS@/$VRRP_AUTH_PASS/" "$here/web/keepalived.conf.template" >/etc/keepalived/keepalived.conf
keepalived -t -f /etc/keepalived/keepalived.conf

install -m 0644 "$here/web/logrotate" /etc/logrotate.d/payuse
install -d -m 0755 /etc/systemd/system/logrotate.timer.d
# 크기 상한(maxsize)을 한 시간마다 확인한다.
printf '[Timer]\nOnCalendar=\nOnCalendar=hourly\nAccuracySec=1m\n' >/etc/systemd/system/logrotate.timer.d/payuse.conf
chmod 0644 /etc/systemd/system/logrotate.timer.d/payuse.conf

if [ -d /run/systemd/system ]; then
  systemctl daemon-reload
  systemctl restart logrotate.timer
  systemctl enable haproxy keepalived
  systemctl restart haproxy
  systemctl restart keepalived
fi
