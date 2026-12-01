#!/usr/bin/env bash
# WAL 연속 수신. Primary가 없거나 바뀌면 다시 연결한다.
. /payuse/common.sh
(while sleep 60; do prune_wal_size || true; done) &
while :; do
  prune_wal_size || true
  if "$bin/pg_receivewal" -d "$conn" -S ops_wal --create-slot --if-not-exists --no-password; then
    say "receiving"
    # 받는 대로 디스크에 확정한다. 없으면 16 MB 조각이 찰 때까지 확정하지 않아 ops가 갑자기 꺼지면 최근 WAL을 잃을 수 있다.
    "$bin/pg_receivewal" -d "$conn" -S ops_wal -D /backup/wal --no-loop --synchronous --status-interval=5 --no-password 2>&1 | tee /tmp/err || true
    # 새 Primary에 필요한 WAL이 없으면 이어 받을 수 없다. 사람이 확인하도록 표시한다.
    if grep -q "already been removed" /tmp/err; then
      say "GAP: required WAL is gone. See docs/runbooks/db-failover.md"
      date -Is >/backup/status/wal_gap
      sleep 30
    fi
  fi
  sleep 3
done
