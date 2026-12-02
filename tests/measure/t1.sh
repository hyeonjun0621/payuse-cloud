#!/usr/bin/env bash
# T1: 목록 API 50→300 RPS (ops의 k6). web 2대와 1대로 각각 잰다. 사용자가 실행: bash tests/measure/t1.sh [pc]
# web 1대는 web-2의 nginx와 api 컨테이너를 멈춘 상태다. 끝나거나 중단되면 다시 켠다.
. "$(dirname "$0")/lib.sh"
RUNS="${RUNS:-2}" STEPS="${STEPS:-50,100,150,200,250,300}" STEP_SECONDS="${STEP_SECONDS:-60}" NOTE="${NOTE:-baseline}"
stopped=0
restore() {
  if [ "$stopped" = 1 ]; then
    v web-2 'sudo docker start payuse-web-api-1 payuse-web-nginx-1 >/dev/null' && stopped=0 || echo "web-2 컨테이너를 다시 켜지 못했습니다. 이 줄을 전달하세요."
  fi
}
trap restore EXIT

if [ "${1:-}" = pc ]; then
  # PC(VPN)와 ops를 같은 시각에 초당 5회로 비교한다. 한 번만 잰다.
  precheck 0
  # 앞서 멈춘 회차가 ops에 남긴 시험 팀이 있으면 먼저 지운다.
  # PC 쪽 대상 정보(토큰 포함)는 evidence가 아닌 ~/.payuse에 둔다.
  pt="$HOME/.payuse/t1pc-target.json"
  mkdir -p -m 700 "$HOME/.payuse"
  if [ -f "$pt" ]; then python tests/measure/ops/trash.py "https://$PUB" "$(cygpath -m "$pt")" || true; rm -f "$pt"; fi
  if o "test -f $R/target.json"; then say "앞 회차의 시험 파일을 지웁니다"; purge; fi
  SETTINGS='{"case":"pc-compare","rps":5,"seconds":120}'
  begin T1 pc-compare
  python tests/measure/ops/prep.py "https://$PUB" "$(cygpath -m "$pt")" --files 50 --links 1
  prep --files 50 --links 1
  echo "python3 probe.py $BASE target.json out/probe-ops.csv --cycle list --rps 5 --seconds 120" | rrun t1pc
  python tests/measure/ops/probe.py "https://$PUB" "$(cygpath -m "$pt")" "$RUN/probe-pc.csv" --cycle list --rps 5 --seconds 120 --max-disk 100 # 디스크 검사는 서버용. PC 기록은 약 40 KB
  rwait t1pc 300
  fetch probe-ops.csv
  python tests/measure/ops/trash.py "https://$PUB" "$(cygpath -m "$pt")"
  rm -f "$pt"
  finish
  purge
  echo "T1 PC OK: $RUN"
  exit 0
fi

precheck 100000
one() { # web 수, 순서
  SETTINGS="{\"case\":\"list\",\"web\":$1,\"run\":$2,\"steps\":[$STEPS],\"step_seconds\":$STEP_SECONDS,\"note\":\"$NOTE\",\"k6\":\"${K6%%@*}\"}"
  begin T1 "$NOTE-web$1-run$2"
  prep --files 50 --links 1
  rrun t1 <<EOF
set -e
cd $R
umask 077
{ echo "KEY=\$(python3 -c 'import json; print(json.load(open("target.json"))["key"])')"; echo "BASE=$BASE"; } >k6.env
rc=0
sudo docker run --rm --network host --memory 700m --env-file k6.env -e STEPS=$STEPS -e STEP_SECONDS=$STEP_SECONDS -e K6_CSV_TIME_FORMAT=unix_milli \
  -v $R/list.js:/list.js:ro -v $R/out:/out $K6 run --quiet --out csv=/out/raw.csv.gz /list.js || rc=\$?
sudo zcat out/raw.csv.gz | awk -F, 'NR==1||\$1=="http_req_duration"||\$1=="http_req_failed"||\$1=="dropped_iterations"||\$1=="vus_max"' | gzip -n >out/k6.csv.gz
sudo rm -f out/raw.csv.gz
exit \$rc
EOF
  local rc=0
  rwait t1 $((180 + (STEP_SECONDS + 15) * 12)) || rc=1
  fetch k6.csv.gz
  fetch k6-summary.json
  finish
  purge
  [ "$rc" = 0 ] || say "k6가 0이 아닌 코드로 끝났습니다(중단 조건일 수 있음). 원본은 남겼습니다."
}
for i in $(seq 1 "$RUNS"); do say "web 2대, $i번째"; one 2 "$i"; sleep 60; done
confirm "web-2의 nginx와 api 컨테이너를 잠시 멈춥니다(서비스는 web-1로 계속)." YES
[ "$(v web-1 "ip -4 -o addr show | grep -c '192.168.10.10/' || true")" = 1 ] || stop "VIP is not on web-1"
stopped=1
v web-2 'sudo docker stop payuse-web-nginx-1 payuse-web-api-1 >/dev/null'
sleep 15
for i in $(seq 1 "$RUNS"); do say "web 1대, $i번째"; one 1 "$i"; sleep 60; done
restore
echo "T1 OK"
