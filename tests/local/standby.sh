#!/usr/bin/env bash
# 처음 한 번 Primary를 복제한 뒤 Standby로 시작한다. 데이터가 있으면 다시 받지 않는다.
set -euo pipefail
export PGDATA=/var/lib/postgresql/data
if [ ! -s "$PGDATA/PG_VERSION" ]; then
  until pg_basebackup -h pg1 -U payuse_repl -D "$PGDATA" -R -X stream -C -S standby1; do
    sleep 2
  done
  chmod 700 "$PGDATA"
fi
exec /usr/lib/postgresql/16/bin/postgres -D "$PGDATA" -c listen_addresses='*'
