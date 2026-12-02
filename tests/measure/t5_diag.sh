#!/usr/bin/env bash
# 읽기 전용 진단: 복구용 인스턴스를 주어진 시각으로 만들어 share_links를 읽어 보고 오류와 로그를 남긴다. 운영 DB는 건드리지 않는다.
# 사용자가 실행: bash tests/measure/t5_diag.sh 기록폴더 시각...
#   예: bash tests/measure/t5_diag.sh evidence/T5/20261203-013657-pitr "2026-12-02 16:38:27.972301+00" "2026-12-02 16:38:20+00"
set -uo pipefail
cd "$(dirname "$0")/../.."
. tests/cloud/env.sh
d="$1"; shift
out="$d/diag${OPEN:+-open}.txt"
o() { ops "$@" </dev/null; }
{
  B="$(o 'sudo docker exec payuse-ops-wal-1 sh -c "ls /backup/base"' | tr -d '\r')"
  echo "== base backups"; echo "$B"
  all="$B"
  echo "== wal files (last 6)"; o 'sudo docker exec payuse-ops-wal-1 sh -c "ls -l /backup/wal | tail -n 6"'
  for t in "$@"; do
    B="$(echo "$all" | awk -v t="$(date -u -d "$t" +%Y%m%dT%H%M%SZ)" '$0 < t' | tail -n1)"
    echo "######## target=$t base=$B"
    o "sudo docker rm -fv payuse-pitr >/dev/null 2>&1 || true"
    o "cd /opt/payuse/src/deploy && sudo BASE='$B' TARGET='$t' bash dc.sh run -d --name payuse-pitr pitr >/dev/null 2>&1"
    s=""
    for i in $(seq 1 120); do
      s="$(o "sudo timeout 10 docker exec -u postgres payuse-pitr psql -d payuse -Atqc 'select pg_get_wal_replay_pause_state()'" 2>&1)"
      [ "$s" = paused ] && break
      sleep 1
    done
    echo "pause_state=$s after ${i}s"
    echo "== query share_links"
    o "sudo timeout 30 docker exec -u postgres payuse-pitr psql -d payuse -Atc 'select count(*), max(created_at) from share_links'" 2>&1
    echo "== to_regclass, last replay"
    o "sudo timeout 30 docker exec -u postgres payuse-pitr psql -d payuse -Atc \"select to_regclass('public.share_links'), pg_last_xact_replay_timestamp(), pg_last_wal_replay_lsn()\"" 2>&1
    echo "== pitr log (last 25)"
    o "sudo docker logs --tail 25 payuse-pitr" 2>&1
    if [ "${OPEN:-0}" = 1 ]; then
      echo "== resume (복구용 인스턴스만 승격)"
      o "sudo timeout 30 docker exec -u postgres payuse-pitr psql -d payuse -Atc 'select pg_wal_replay_resume()'" 2>&1
      sleep 8
      o "sudo timeout 30 docker exec -u postgres payuse-pitr psql -d payuse -Atc \"select pg_is_in_recovery(), to_regclass('public.share_links')\"" 2>&1
      o "sudo timeout 30 docker exec -u postgres payuse-pitr psql -d payuse -Atc 'select count(*), max(created_at) from share_links'" 2>&1
      echo "== pitr log after resume (last 15)"
      o "sudo docker logs --tail 15 payuse-pitr" 2>&1
    fi
  done
  o "sudo docker rm -fv payuse-pitr >/dev/null 2>&1 || true"
} 2>&1 | tr -d '\r' | sed -E "s/${PUB//./\\.}/x.x.x.x/g" >"$out"
wc -l "$out"
echo "DIAG SAVED: $out"
