#!/usr/bin/env bash
# VIP 시험용 컨테이너를 켠다. systemd 대신 프로세스를 직접 실행한다.
set -euo pipefail
python3 /tests/extract.py "/rendered/$1.yaml"
/opt/payuse/firewall.sh >/dev/null
git clone -q --branch v0.0.1 file:///src.git /opt/payuse/src 2>/dev/null
bash /opt/payuse/src/deploy/web.sh
haproxy -D -f /etc/haproxy/haproxy.cfg
keepalived --dont-fork --log-console --vrrp &
sleep infinity
