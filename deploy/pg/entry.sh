#!/usr/bin/env bash
# PostgreSQL 시작. 두 Primary를 막고, 이미 있는 데이터는 절대 초기화하지 않는다 (ISSUES H6).
# 자동 승격은 하지 않는다. 승격은 docs/runbooks/db-failover.md를 사람이 실행한다.
set -euo pipefail

root=/var/lib/postgresql/data
export PGDATA="$root/main"
bin=/usr/lib/postgresql/16/bin

if [ "$(id -u)" = 0 ]; then
  chown postgres: "$root"
  chmod 700 "$root"
  exec gosu postgres bash "$0" "$@"
fi

say() { echo "payuse-pg: $*"; }
status() { echo "$1 $(date -Is)" >"$root/status"; }
repl() { PGPASSWORD="$PG_REPL_PASSWORD" PGCONNECT_TIMEOUT=3 timeout 8 psql -h "$PEER_IP" -U payuse_repl -d payuse -Atqc "$1" 2>/dev/null; }

# primary | standby | down | unknown. 응답은 하지만 확인할 수 없으면 unknown이며, 이때는 시작하지 않고 기다린다.
peer() {
  local ready=0 r
  timeout 5 pg_isready -q -t 3 -h "$PEER_IP" || ready=$?
  if [ "$ready" = 2 ] || [ "$ready" = 124 ]; then echo down; return; fi
  r="$(repl 'SELECT pg_is_in_recovery()')" || true
  case "$r" in t) echo standby ;; f) echo primary ;; *) echo unknown ;; esac
}

write_hba() {
  {
    echo "local all postgres peer"
    for h in 127.0.0.1 $DATA_IPS; do echo "host payuse payuse_owner $h/32 scram-sha-256"; done
    for h in $WEB_IPS; do echo "host payuse payuse_app $h/32 scram-sha-256"; done
    # S1 개선: ops의 계량 수집기 (meter_to_ops)
    if [ "${METER_RELAY:-0}" = 1 ]; then echo "host payuse payuse_app $OPS_IP/32 scram-sha-256"; fi
    echo "host payuse payuse_monitor $OPS_IP/32 scram-sha-256"
    for h in $DATA_IPS $OPS_IP; do
      echo "host payuse payuse_repl $h/32 scram-sha-256"
      echo "host replication payuse_repl $h/32 scram-sha-256"
    done
  } >/tmp/pg_hba.conf
}

# 다른 이름으로 만든 뒤 끝나면 이름을 바꾼다. 중간에 끊겨도 완성되지 않은 데이터로 시작하지 않는다.
init_primary() {
  say "initialize new primary"
  rm -rf "$root/init"
  "$bin/initdb" -D "$root/init" -U postgres -E UTF8 --locale=C.UTF-8 --data-checksums --auth-local=peer --auth-host=scram-sha-256 >/dev/null
  "$bin/pg_ctl" -D "$root/init" -s -w -o "-c listen_addresses='' -c unix_socket_directories=/tmp" start
  psql -h /tmp -U postgres -v ON_ERROR_STOP=1 -q -f /payuse/init.sql
  "$bin/pg_ctl" -D "$root/init" -s -w -m fast stop
  sync
  mv "$root/init" "$PGDATA"
}

clone_standby() {
  local slot="standby_${NODE//-/_}"
  say "clone from $PEER_IP slot=$slot"
  rm -rf "$root/clone"
  repl "SELECT pg_drop_replication_slot(slot_name) FROM pg_replication_slots WHERE slot_name = '$slot' AND NOT active" >/dev/null || return 1
  PGPASSWORD="$PG_REPL_PASSWORD" "$bin/pg_basebackup" -h "$PEER_IP" -U payuse_repl -D "$root/clone" -R -X stream -C -S "$slot" -c fast --no-password || return 1
  chmod 700 "$root/clone"
  sync
  mv "$root/clone" "$PGDATA"
}

write_hba

if [ ! -s "$PGDATA/PG_VERSION" ]; then
  if [ -e "$PGDATA" ]; then
    say "REFUSED: $PGDATA exists but is not a database"
    status refused
    sleep 30
    exit 1
  fi
  down=0
  while [ ! -s "$PGDATA/PG_VERSION" ]; do
    p="$(peer)"
    if [ "$p" = primary ]; then
      clone_standby || { say "clone failed, retry"; sleep 5; }
    elif [ "$PG_ROLE" = primary ] && [ "$p" = down ]; then
      # 상대가 잠깐 안 보인 것일 수 있어 세 번 확인한다.
      down=$((down + 1))
      if [ "$down" -ge 3 ]; then init_primary; else sleep 3; fi
    else
      down=0
      # primary 역할인데 상대가 standby면 데이터가 상대에만 있다. 새로 만들지 않는다.
      if [ "$PG_ROLE" = primary ] && [ "$p" = standby ]; then status refused-peer-has-data; else status "waiting-peer-$p"; fi
      say "waiting for primary (peer=$p)"
      sleep 5
    fi
  done
fi

if [ ! -e "$PGDATA/standby.signal" ]; then
  # Primary로 시작하게 되는 데이터. 상대가 이미 Primary면 시작하지 않는다.
  while :; do
    p="$(peer)"
    case "$p" in
      primary) say "FENCED: peer is already primary. See docs/runbooks/db-failover.md"; status fenced ;;
      unknown) say "waiting: peer answers but its role is unknown"; status waiting-peer-unknown ;;
      *) break ;;
    esac
    sleep 10
  done
fi

if [ -e "$PGDATA/standby.signal" ]; then status standby; else status primary; fi
exec "$bin/postgres" -D "$PGDATA" \
  -c listen_addresses="127.0.0.1,$NODE_IP" -c hba_file=/tmp/pg_hba.conf \
  -c max_connections=60 -c shared_buffers=128MB -c work_mem=4MB -c maintenance_work_mem=32MB \
  -c wal_level=replica -c hot_standby=on -c max_wal_senders=8 -c max_replication_slots=8 \
  -c max_slot_wal_keep_size=1GB -c max_wal_size=512MB -c wal_keep_size=64MB
