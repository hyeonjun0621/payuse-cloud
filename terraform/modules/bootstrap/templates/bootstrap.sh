#!/usr/bin/env bash
# cloud-init이 첫 부팅에 한 번 실행한다. 다시 실행해도 안전하다.
# 방화벽을 먼저 켜고, 공개 저장소의 고정 태그를 받아 deploy/setup.sh를 실행한다.
set -euo pipefail

exec > >(tee -a /var/log/payuse-setup.log) 2>&1
mkdir -p /var/lib/payuse
rm -f /var/lib/payuse/ready /var/lib/payuse/failed
trap 'echo "line $LINENO" >/var/lib/payuse/failed; echo "SETUP FAILED at line $LINENO"' ERR

. /etc/payuse/node.env
echo "setup start role=$(cat /etc/payuse/role) ref=$REPO_REF $(date -Is)"

# 24.04는 소켓 방식이라 접속 전에는 /run/sshd가 없을 수 있고, 그러면 sshd -t가 실패한다.
mkdir -p /run/sshd
sshd -t
systemctl try-reload-or-restart ssh || true

# 방화벽은 패키지 설치를 기다리지 않고 먼저 켠다 (Ubuntu에는 ufw가 들어 있다).
if command -v ufw >/dev/null; then
  /opt/payuse/firewall.sh
fi
/opt/payuse/apt.sh ufw git ca-certificates
/opt/payuse/firewall.sh

src=/opt/payuse/src
if [ "$(git -C "$src" describe --tags --exact-match 2>/dev/null || true)" != "$REPO_REF" ]; then
  rm -rf "$src.new"
  for attempt in $(seq 1 20); do
    if timeout 120 git -c advice.detachedHead=false clone -q --depth 1 --branch "$REPO_REF" "$REPO_URL" "$src.new"; then
      break
    fi
    rm -rf "$src.new"
    if [ "$attempt" = 20 ]; then
      echo "clone failed"
      false
    fi
    echo "clone retry $attempt"
    sleep 15
  done
  # 브랜치가 아니라 태그인지 확인한다.
  [ "$(git -C "$src.new" describe --tags --exact-match)" = "$REPO_REF" ]
  rm -rf "$src"
  mv "$src.new" "$src"
fi
echo "$REPO_REF $(git -C "$src" rev-parse HEAD)" >/var/lib/payuse/version

bash "$src/deploy/setup.sh"

date -Is >/var/lib/payuse/ready
echo "setup done $(date -Is)"
