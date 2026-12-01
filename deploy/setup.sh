#!/usr/bin/env bash
# 고정 태그를 받은 뒤 cloud-init(/opt/payuse/bootstrap.sh)이 실행한다. 다시 실행해도 안전하다.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
role="$(cat /etc/payuse/role)"
. /etc/payuse/node.env

packages=(docker.io docker-compose-v2)
if [ "$role" = web ]; then packages+=(haproxy keepalived openssl curl logrotate); fi
/opt/payuse/apt.sh "${packages[@]}"
dpkg-query -W -f '${Package} ${Version}\n' "${packages[@]}" >/var/lib/payuse/versions.txt

# 이미지 저장소가 잠깐 거절하거나 네트워크가 늦어도 다시 시도한다.
up() {
  local i
  for i in $(seq 1 20); do
    if bash "$here/dc.sh" up -d --build --remove-orphans; then return 0; fi
    echo "compose retry $i"
    sleep 15
  done
  return 1
}

bash "$here/node.sh"
case "$role" in
  web)
    up
    bash "$here/web.sh"
    ;;
  data) up ;;
  ops)
    bash "$here/ops.sh" render
    up
    bash "$here/ops.sh" timer
    ;;
  *)
    echo "unknown role $role"
    exit 1
    ;;
esac
