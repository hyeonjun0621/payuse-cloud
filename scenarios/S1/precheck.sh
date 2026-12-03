#!/usr/bin/env bash
# S1 실행 전 확인 (읽기 전용): 서버 시간, 백업, 복제, 파일 2벌, T6 종료. 아무것도 바꾸지 않는다.
# 사용자가 실행: bash scenarios/S1/precheck.sh [기록폴더]
# 결과는 기록폴더/precheck.txt (기본: evidence/S1/precheck-시각). 공용 IP는 x.x.x.x로 가린다.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tests/cloud/env.sh
d="${1:-evidence/S1/precheck-$(date +%Y%m%d-%H%M%S)}"
mkdir -p "$d"
out="$d/precheck.txt"
fail=0
bad() { echo "FAIL $*"; fail=1; }
nodes="web-1 web-2 data-1 data-2 ops"
# data-3은 개선 후에만 있다.
if vm data-3 true </dev/null 2>/dev/null; then nodes="$nodes data-3"; fi
{
  echo "== T6"
  t6="$(ops 'systemctl is-active payuse-t6' </dev/null 2>/dev/null | tr -d '\r')"
  echo "payuse-t6: ${t6:-unknown}"
  [ "$t6" = active ] && bad "T6 is still running"

  echo "== 서버 시간 (NTP 동기화, 오차)"
  for n in $nodes; do
    r="$(vm "$n" 'echo "$(timedatectl show -p NTPSynchronized --value) $(timedatectl timesync-status 2>/dev/null | awk "/Offset/{print \$2}")"' </dev/null 2>/dev/null | tr -d '\r')"
    echo "$n synced/offset: ${r:-no answer}"
    case "$r" in yes*) ;; *) bad "$n clock not synchronized" ;; esac
  done
  # PC와 ops의 차이: 왕복 시간의 절반을 빼서 어림한다.
  a="$(date +%s%3N)"; b="$(ops 'date +%s%3N' </dev/null | tr -d '\r')"; c="$(date +%s%3N)"
  diff=$((b - (a + c) / 2))
  echo "pc-ops difference: ${diff} ms (round trip $((c - a)) ms)"
  [ "${diff#-}" -le 1000 ] || bad "pc and ops clocks differ by more than 1s"

  echo "== 백업"
  ops 'sudo docker exec payuse-ops-wal-1 sh -c "echo latest base: \$(ls /backup/base | tail -n 1); ls -l --time-style=+%F_%T /backup/wal | tail -n 2"' </dev/null
  ops 'sudo docker ps --filter name=payuse-ops-wal-1 --format "{{.Names}} {{.Status}}"' </dev/null

  echo "== 복제, 파일 2벌, 컨테이너 (tests/cloud/health.sh)"
  WAIT_TRIES=1 bash tests/cloud/health.sh || bad "health"

  echo "== volume 서버"
  ops 'curl -sf -m 10 http://192.168.10.31:9333/dir/status' </dev/null |
    python -c 'import json,sys; t=json.load(sys.stdin)["Topology"]; ns=[n for dc in t["DataCenters"] for r in dc["Racks"] for n in r["DataNodes"]]; [print(n["Url"], "volumes=%s max=%s" % (n["Volumes"], n["Max"])) for n in ns]' ||
    bad "volume status"

  [ "$fail" = 0 ] && echo "PRECHECK OK" || echo "PRECHECK FAILED"
} 2>&1 | tr -d '\r' | sed -E "s/${PUB//./\\.}/x.x.x.x/g" | tee "$out"
grep -q "PRECHECK OK" "$out"
