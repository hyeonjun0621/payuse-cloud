#!/usr/bin/env bash
# 읽기 전용: 시험 구간의 API·SeaweedFS 로그와 현재 저장소 상태를 기록 폴더에 모은다. 아무것도 바꾸지 않는다.
# 사용자가 실행: bash tests/measure/logs.sh 기록폴더 시작UTC 끝UTC
#   예: bash tests/measure/logs.sh evidence/T2/20261202-215314-baseline 2026-12-02T12:53:00Z 2026-12-02T12:57:00Z
set -euo pipefail
cd "$(dirname "$0")/../.."
. tests/cloud/env.sh
d="$1" since="$2" until="$3"
[ -d "$d" ] || { echo "STOP: no folder $d"; exit 1; }
out="$d/logs.txt"
{
  for n in web-1 web-2; do
    echo "== $n api (201 응답 줄 제외)"
    vm "$n" "sudo docker logs --since $since --until $until payuse-web-api-1 2>&1 | grep -v ' 201 ' | tail -n 60" </dev/null || echo "no answer"
  done
  for n in data-1 data-2; do
    for c in master volume; do
      echo "== $n $c"
      vm "$n" "sudo docker logs --since $since --until $until payuse-data-$c-1 2>&1 | tail -n 80" </dev/null || echo "no answer"
    done
  done
  echo "== ops master"
  ops "sudo docker logs --since $since --until $until payuse-ops-master-1 2>&1 | tail -n 80" </dev/null || echo "no answer"
  echo "== volume status now"
  ops "curl -sf -m 10 http://192.168.10.31:9333/dir/status" </dev/null || echo "no answer"
  echo
  echo "== volume server limits now"
  for n in data-1 data-2; do
    vm "$n" "curl -sf -m 10 http://\$(. /etc/payuse/node.env; echo \$NODE_IP):8080/status" </dev/null || echo "no answer"
    echo
  done
} 2>&1 | tr -d '\r' | sed -E "s/${PUB//./\\.}/x.x.x.x/g" >"$out"
wc -l "$out"
echo "LOGS SAVED: $out"
