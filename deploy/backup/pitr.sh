#!/usr/bin/env bash
# 시점 복구 시험용 인스턴스. 운영 DB를 건드리지 않고, 네트워크 없이 로컬 접속만 받는다.
# BASE=백업 이름, TARGET=되돌릴 시각(시간대 포함). 목표 시각까지 WAL이 없으면 실패로 끝난다.
. /payuse/common.sh
[ -n "${BASE:-}" ] && [ -n "${TARGET:-}" ] && [ -s "/backup/base/$BASE/base.tar.gz" ] || { say "usage: BASE=<backup> TARGET=<time>"; exit 2; }
d=/tmp/pitr
mkdir -m 700 "$d"
tar -xzf "/backup/base/$BASE/base.tar.gz" -C "$d"
tar -xzf "/backup/base/$BASE/pg_wal.tar.gz" -C "$d/pg_wal"
rm -f "$d/standby.signal"
: >"$d/postgresql.auto.conf"
touch "$d/recovery.signal"
echo "local all postgres peer" >/tmp/pg_hba.conf
exec "$bin/postgres" -D "$d" -c listen_addresses= -c hba_file=/tmp/pg_hba.conf \
  -c max_connections=60 -c max_wal_senders=8 -c shared_buffers=64MB \
  -c "restore_command=cp /backup/wal/%f %p 2>/dev/null || cp /backup/wal/%f.partial %p 2>/dev/null" \
  -c recovery_target_timeline=latest -c "recovery_target_time=$TARGET" -c recovery_target_action=pause
