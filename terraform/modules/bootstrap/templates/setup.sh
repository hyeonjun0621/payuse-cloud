#!/usr/bin/env bash
# cloud-init이 첫 부팅에 한 번 실행한다. 다시 실행해도 안전하다.
set -euo pipefail

exec > >(tee -a /var/log/payuse-setup.log) 2>&1
mkdir -p /var/lib/payuse
rm -f /var/lib/payuse/ready /var/lib/payuse/failed
trap 'echo "line $LINENO" >/var/lib/payuse/failed; echo "SETUP FAILED at line $LINENO"' ERR

role="$(cat /etc/payuse/role)"
echo "setup start role=$role $(date -Is)"

# 24.04는 소켓 방식이라 접속 전에는 /run/sshd가 없을 수 있고, 그러면 sshd -t가 실패한다.
mkdir -p /run/sshd
sshd -t
systemctl try-reload-or-restart ssh || true

# 방화벽은 패키지 설치를 기다리지 않고 먼저 켠다 (Ubuntu에는 ufw가 들어 있다).
if command -v ufw >/dev/null; then
  /opt/payuse/firewall.sh
fi

# 아웃바운드 규칙이 VM보다 늦게 적용될 수 있어 최대 약 10분 동안 다시 시도한다.
packages=(ufw curl)
if [ "$role" = web ]; then packages+=(keepalived nginx openssl); fi
export DEBIAN_FRONTEND=noninteractive
for attempt in $(seq 1 30); do
  if apt-get -o DPkg::Lock::Timeout=60 update -q && apt-get -o DPkg::Lock::Timeout=60 install -y -q "${packages[@]}"; then
    break
  fi
  if [ "$attempt" = 30 ]; then
    echo "package install failed"
    false
  fi
  echo "package install retry $attempt"
  sleep 20
done

/opt/payuse/firewall.sh

if [ "$role" = web ]; then
  /opt/payuse/web.sh
fi

date -Is >/var/lib/payuse/ready
echo "setup done role=$role $(date -Is)"
