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

# 내려받기가 느리거나 응답이 끊겨도, 한 번의 시도를 제한 시간에 끊고 다시 한다. 이미 받은 층은 남는다.
attempt() { # 제한 초, 이름, 명령
  local limit="$1" name="$2" i rc
  shift 2
  for i in $(seq 1 "${TRIES:-8}"); do
    echo "$name try $i $(date -Is)"
    rc=0
    timeout -k 10 "$limit" "$@" || rc=$?
    if [ "$rc" = 0 ]; then return 0; fi
    echo "$name retry $i exit=$rc"
    sleep 10
  done
  echo "$name failed"
  return 1
}
up() {
  attempt 420 pull bash "$here/dc.sh" pull -q --ignore-buildable
  attempt 600 build bash "$here/dc.sh" build
  attempt 240 up bash "$here/dc.sh" up -d --remove-orphans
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
