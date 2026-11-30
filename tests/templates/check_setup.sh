#!/usr/bin/env bash
# setup.sh를 처음부터 끝까지 실행해 본다. 컨테이너에는 systemd가 없어 systemctl만 흉내 낸다. 인자: VM 이름
set -euo pipefail
python3 /tests/extract.py "/rendered/$1.yaml"
rm -rf /run/sshd
printf '#!/bin/sh\nexit 0\n' >/usr/local/bin/systemctl
chmod +x /usr/local/bin/systemctl
bash /opt/payuse/setup.sh >/tmp/setup.txt 2>&1 || { cat /tmp/setup.txt; exit 1; }
[ -f /var/lib/payuse/ready ] && [ ! -f /var/lib/payuse/failed ]
echo "SETUP OK $1"
