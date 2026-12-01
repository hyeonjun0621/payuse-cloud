#!/usr/bin/env bash
# bootstrap.sh를 처음부터 끝까지 두 번 실행해 본다. 인자: VM 이름
# 컨테이너에는 systemd와 docker 데몬이 없어 systemctl과 docker만 흉내 낸다. 저장소는 /src.git을 쓴다.
set -euo pipefail
python3 /tests/extract.py "/rendered/$1.yaml"
[ "$(stat -c %a /etc/payuse/secrets.env)" = 600 ]
rm -rf /run/sshd
printf '#!/bin/sh\nexit 0\n' >/usr/local/bin/systemctl
printf '#!/bin/sh\necho "$*" >>/tmp/docker.log\n' >/usr/local/bin/docker
chmod +x /usr/local/bin/systemctl /usr/local/bin/docker
run() { bash /opt/payuse/bootstrap.sh >/tmp/setup.txt 2>&1; }
sed -i 's#^REPO_URL=.*#REPO_URL="file:///src.git"#' /etc/payuse/node.env

# 없는 태그면 실패 표시를 남겨야 한다. 오래 기다리지 않게 sleep만 없앤다.
sed 's/^\( *\)sleep .*/\1:/; s/"v0.0.1"/"v9.9.9"/' /opt/payuse/bootstrap.sh >/tmp/boot-fail.sh
sed -i 's/^REPO_REF=.*/REPO_REF="v9.9.9"/' /etc/payuse/node.env
if bash /tmp/boot-fail.sh >/tmp/fail.txt 2>&1; then echo "missing tag accepted"; exit 1; fi
[ -f /var/lib/payuse/failed ] && [ ! -f /var/lib/payuse/ready ]
# 브랜치 이름도 거절해야 한다.
sed -i 's/^REPO_REF=.*/REPO_REF="main"/' /etc/payuse/node.env
if bash /tmp/boot-fail.sh >/tmp/fail.txt 2>&1; then echo "branch accepted"; exit 1; fi

sed -i 's/^REPO_REF=.*/REPO_REF="v0.0.1"/' /etc/payuse/node.env
for i in 1 2; do run || { cat /tmp/setup.txt; exit 1; }; done
[ -f /var/lib/payuse/ready ] && [ ! -f /var/lib/payuse/failed ]
grep -q '^v0.0.1 [0-9a-f]\{40\}$' /var/lib/payuse/version
grep -q 'compose.*up -d --build' /tmp/docker.log
grep -qE '[0-9a-f]{64}' /var/log/payuse-setup.log && { echo "secret-like value in log"; exit 1; }
cat /var/lib/payuse/versions.txt
echo "SETUP OK $1"
