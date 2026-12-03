#!/usr/bin/env bash
# S4 로그 수집 (읽기 전용): 실행 구간의 nginx 접근 로그(공유 경로는 토큰 없이 /s/-), API 오류, ufw 차단 로그, 알림 이력, 감사 기록.
# 사용자가 실행: bash scenarios/S4/collect_logs.sh 기록폴더 시작UTC 끝UTC
# 공용 IP는 x.x.x.x로 가린다. 키와 토큰 값은 서버에 해시로만 있어 기록되지 않는다.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tests/cloud/env.sh
d="$1" since="$2" until="$3"
se="$(date -u -d "$since" +%s)" ue="$(date -u -d "$until" +%s)" # journalctl은 @초 형식을 받는다
[ -d "$d" ] || { echo "STOP: no folder $d"; exit 1; }
q() { vm "$@" </dev/null 2>&1 || echo "no answer"; }
p=data-1
[ "$(pgq data-2 "select pg_is_in_recovery()" </dev/null 2>/dev/null)" = f ] && p=data-2
{
  for n in web-1 web-2; do
    echo "== $n nginx 공유 경로 응답 코드별 건수 (구간)"
    q "$n" "sudo docker exec payuse-web-nginx-1 cat /var/log/payuse/access.log" | python -c '
import json, sys, collections, datetime
lo, hi = (datetime.datetime.fromisoformat(a.replace("Z", "+00:00")) for a in sys.argv[1:3])
c = collections.Counter()
for line in sys.stdin:
    try:
        r = json.loads(line)
        t = datetime.datetime.fromisoformat(r["time"])
    except (ValueError, KeyError):
        continue
    if lo <= t <= hi and r["uri"] == "/s/-":
        c[r["status"]] += 1
print(dict(sorted(c.items())) or "none")
' "$since" "$until"
    echo "== $n api 오류 (2xx 제외)"
    q "$n" "sudo docker logs --since $since --until $until payuse-web-api-1 2>&1 | grep -v ' 2[0-9][0-9] ' | tail -n 40"
  done
  for n in web-1 ops; do
    echo "== $n ufw 로그 (구간)"
    q "$n" "sudo journalctl -k --since @$se --until @$ue --no-pager -o short-iso -g 'UFW' | tail -n 40"
  done
  echo "== 알림 상태 변화 (Prometheus ALERTS, 구간)"
  q ops "curl -sfG -m 20 http://127.0.0.1:9090/api/v1/query_range --data-urlencode 'query=ALERTS{alertstate=\"firing\"}' --data-urlencode start=$since --data-urlencode end=$until --data-urlencode step=5s" |
    python -c '
import json, sys, datetime
try:
    r = json.load(sys.stdin)["data"]["result"]
except Exception:
    print("no alert data"); sys.exit()
f = lambda t: datetime.datetime.fromtimestamp(t, datetime.timezone.utc).strftime("%H:%M:%SZ")
for s in r:
    ts = [float(v[0]) for v in s["values"]]
    print(s["metric"].get("alertname"), s["metric"].get("node", ""), "first", f(min(ts)), "last", f(max(ts)))
'
  echo "== 감사 기록 (구간, Primary=$p)"
  pgq "$p" "select at, action, target from audit_log where at between '$since' and '$until' order by at" </dev/null 2>&1 || echo "no answer"
} 2>&1 | tr -d '\r' | sed -E "s/${PUB//./\\.}/x.x.x.x/g" >"$d/logs.txt"
wc -l "$d/logs.txt"
echo "LOGS SAVED: $d/logs.txt"
