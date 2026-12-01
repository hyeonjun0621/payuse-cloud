# wal.sh, base.sh, pitr.sh가 함께 쓴다.
set -euo pipefail
bin=/usr/lib/postgresql/16/bin
if [ "$(id -u)" = 0 ]; then
  mkdir -p /backup/wal /backup/base /backup/status
  chown postgres: /backup /backup/wal /backup/base /backup/status
  chmod 700 /backup
  exec gosu postgres bash "$0" "$@"
fi
# 승격 뒤에도 새 Primary를 스스로 찾는다.
conn="host=${DATA_DB_CSV:-} user=payuse_repl target_session_attrs=read-write connect_timeout=3"
say() { echo "payuse-backup: $(date -Is) $*"; }

segments() { find /backup/wal -maxdepth 1 -type f -regextype posix-extended -regex '.*/[0-9A-F]{24}' -printf '%f
' | sort -k1.9; }

# 상한을 넘으면 오래된 WAL부터 지우고 표시를 남긴다. 그보다 앞선 시점으로는 복구할 수 없게 된다.
# 받는 중인 조각(.partial)은 세지도 지우지도 않는다.
prune_wal_size() {
  local max=$((WAL_LIMIT_MB / 16)) oldest
  while [ "$(segments | wc -l)" -gt "$max" ]; do
    oldest="$(segments | head -n1)"
    rm -f "/backup/wal/$oldest"
    echo "$oldest $(date -Is)" >/backup/status/wal_pruned
    say "WARNING: WAL limit reached, removed $oldest"
  done
}
