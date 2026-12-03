#!/usr/bin/env bash
# S1 로그 수집 (읽기 전용): 실행 구간의 API·nginx 오류·SeaweedFS·PostgreSQL·keepalived 로그, 알림 이력, 저장소와 계량 상태.
# 사용자가 실행: bash scenarios/S1/collect_logs.sh 기록폴더 시작UTC 끝UTC
#   예: bash scenarios/S1/collect_logs.sh evidence/S1/20261204-101500-before 2026-12-04T01:14:00Z 2026-12-04T01:40:00Z
# 멈춰 있는 VM은 "no answer"로 남는다. 공용 IP는 x.x.x.x로 가린다. 공유 토큰은 nginx가 기록하지 않는다.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tests/cloud/env.sh
d="$1" since="$2" until="$3"
se="$(date -u -d "$since" +%s)" ue="$(date -u -d "$until" +%s)" # journalctl은 @초 형식을 받는다
[ -d "$d" ] || { echo "STOP: no folder $d"; exit 1; }
nodes="data-1 data-2"
if vm data-3 true </dev/null 2>/dev/null; then nodes="$nodes data-3"; fi
q() { vm "$@" </dev/null 2>&1 || echo "no answer"; }
{
  for n in web-1 web-2; do
    echo "== $n api (201·200 응답 줄 제외)"
    q "$n" "sudo docker logs --since $since --until $until payuse-web-api-1 2>&1 | grep -v ' 20[01] ' | tail -n 80"
    echo "== $n meter"
    q "$n" "sudo docker logs --since $since --until $until payuse-web-meter-1 2>&1 | tail -n 40"
    echo "== $n keepalived, haproxy"
    q "$n" "sudo journalctl -u keepalived -u haproxy --since @$se --until @$ue --no-pager -o short-iso | tail -n 60"
  done
  for n in $nodes; do
    for c in master volume pg; do
      echo "== $n $c"
      q "$n" "sudo docker logs --since $since --until $until payuse-data-$c-1 2>&1 | tail -n 80"
    done
  done
  echo "== ops master, wal"
  q ops "sudo docker logs --since $since --until $until payuse-ops-master-1 2>&1 | tail -n 60"
  q ops "sudo docker logs --since $since --until $until payuse-ops-wal-1 2>&1 | tail -n 40"
  echo "== 알림 상태 변화 (Prometheus ALERTS, 구간)"
  q ops "curl -sfG -m 20 http://127.0.0.1:9090/api/v1/query_range --data-urlencode 'query=ALERTS{alertstate=\"firing\"}' --data-urlencode start=$since --data-urlencode end=$until --data-urlencode step=5s" |
    python -c '
import json, sys, datetime
try:
    r = json.load(sys.stdin)["data"]["result"]
except Exception:
    print("no alert data"); sys.exit()
for s in r:
    ts = [float(v[0]) for v in s["values"]]
    f = lambda t: datetime.datetime.fromtimestamp(t, datetime.timezone.utc).strftime("%H:%M:%SZ")
    print(s["metric"].get("alertname"), s["metric"].get("node", ""), "first", f(min(ts)), "last", f(max(ts)))
'
  echo "== volume 상태 지금"
  q ops "curl -sf -m 10 http://192.168.10.31:9333/dir/status"
  echo
  echo "== DB 상태 지금"
  for n in data-1 data-2; do
    echo "$n in_recovery=$(pgq "$n" 'select pg_is_in_recovery()' </dev/null 2>/dev/null || echo 'no answer')"
  done
} 2>&1 | tr -d '\r' | sed -E "s/${PUB//./\\.}/x.x.x.x/g" >"$d/logs.txt"
wc -l "$d/logs.txt"
echo "LOGS SAVED: $d/logs.txt"
