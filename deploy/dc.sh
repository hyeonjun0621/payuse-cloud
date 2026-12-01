#!/usr/bin/env bash
# 이 VM의 역할에 맞는 docker compose를 실행한다. 예: sudo bash /opt/payuse/src/deploy/dc.sh ps
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
etc="${PAYUSE_ETC:-/etc/payuse}"
role="$(cat "$etc/role")"
exec docker compose --env-file "$etc/node.env" --env-file "$etc/secrets.env" -f "$here/compose.$role.yml" "$@"
