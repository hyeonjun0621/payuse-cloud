#!/usr/bin/env bash
# T3: 같은 공유 파일(5 MB)을 300번, 동시 5명. 캐시 끔/켬을 번갈아 두 번씩 잰다. 사용자가 실행: bash tests/measure/t3.sh
# 캐시는 nginx 컨테이너만 환경 변수 CACHE_OFF로 다시 만들어 바꾼다. 끝나거나 중단되면 켠 상태(기본)로 되돌린다.
. "$(dirname "$0")/lib.sh"
NOTE="${NOTE:-baseline}" TOTAL="${TOTAL:-300}" USERS="${USERS:-5}" SIZE=5000000
changed=0
set_cache() { # 0=켬 1=끔
  local n i
  for n in web-1 web-2; do
    v "$n" "cd /opt/payuse/src/deploy && sudo CACHE_OFF=$1 bash dc.sh up -d --no-deps nginx" >/dev/null 2>&1
    for i in $(seq 1 30); do
      v "$n" '. /etc/payuse/node.env; curl -sf -m 3 "http://$NODE_IP:8080/readyz" >/dev/null' && break
      [ "$i" = 30 ] && stop "$n nginx is not ready"
      sleep 2
    done
    sleep 8 # HAProxy가 다시 정상으로 볼 때까지
  done
}
trap 'if [ "$changed" = 1 ]; then set_cache 0 || echo "캐시 설정을 되돌리지 못했습니다. 이 줄을 전달하세요."; fi' EXIT
v web-1 'grep -q CACHE_OFF /opt/payuse/src/deploy/compose.web.yml' || stop "deployed version has no cache switch"
precheck 50000000
confirm "web 두 대의 nginx를 차례로 다시 만듭니다(각 몇 초, 나머지 한 대가 응답)." YES
changed=1
for round in 1 2; do
  for off in 1 0; do
    name="$([ "$off" = 1 ] && echo off || echo on)"
    set_cache "$off"
    SETTINGS="{\"case\":\"share\",\"cache\":\"$name\",\"round\":$round,\"size\":$SIZE,\"total\":$TOTAL,\"concurrency\":$USERS,\"note\":\"$NOTE\"}"
    begin T3 "$NOTE-cache-$name-$round"
    prep --files 1 --large "$SIZE" --links 1
    echo "python3 load.py $BASE target.json out/load.csv --mode share --total $TOTAL --concurrency $USERS" | rrun t3
    rwait t3 900 || say "중단 조건으로 끝났을 수 있습니다. 원본은 남깁니다."
    fetch load.csv
    finish
    purge
  done
done
set_cache 0
changed=0
echo "T3 OK"
