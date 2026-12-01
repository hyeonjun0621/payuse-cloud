#!/usr/bin/env bash
# bootstrap.sh를 처음부터 끝까지 두 번 실행해 본다. 인자: VM 이름
# 컨테이너에는 systemd와 docker 데몬이 없어 systemctl과 docker만 흉내 낸다. 저장소는 /src.git을 쓴다.
set -euo pipefail
python3 /tests/extract.py "/rendered/$1.yaml"
[ "$(stat -c %a /etc/payuse/secrets.env)" = 600 ]
rm -rf /run/sshd
printf '#!/bin/sh\nexit 0\n' >/usr/local/bin/systemctl
printf '#!/bin/sh\necho "$*" >>/tmp/docker.log\ncase "$*" in *" pull "*) [ -e /tmp/hung ] || { touch /tmp/hung; sleep 1000; } ;; esac\n' >/usr/local/bin/docker
chmod +x /usr/local/bin/systemctl /usr/local/bin/docker
# 시험에서는 제한 시간만 짧게 한다.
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
grep -q 'compose.*up -d' /tmp/docker.log && grep -q 'compose.* build' /tmp/docker.log
grep -q 'pull retry 1 exit=124' /var/log/payuse-setup.log && grep -q 'pull try 2' /var/log/payuse-setup.log && echo "hung download was cut and retried"
# 실제 시크릿 값이 로그에 있으면 실패. 64자 16진수는 apt의 해시일 수 있어 값을 가리고 보여 주기만 한다.
while IFS= read -r v; do
  if grep -qF -- "$v" /var/log/payuse-setup.log; then echo "secret value in log"; exit 1; fi
done < <(grep = /etc/payuse/secrets.env | cut -d'"' -f2)
grep -E '[0-9a-f]{64}' /var/log/payuse-setup.log | sed -E 's/[0-9a-f]{64}/<hex64>/g' | sort | uniq -c | head -3 || true
cat /var/lib/payuse/versions.txt
echo "SETUP OK $1"
