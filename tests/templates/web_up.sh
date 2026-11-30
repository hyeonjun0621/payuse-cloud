#!/usr/bin/env bash
# VIP 시험용 컨테이너를 켠다. systemd 대신 프로세스를 직접 실행한다.
set -euo pipefail
python3 /tests/extract.py "/rendered/$1.yaml"
/opt/payuse/firewall.sh >/dev/null
/opt/payuse/web.sh
nginx
keepalived --dont-fork --log-console --vrrp &
sleep infinity
