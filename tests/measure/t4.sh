#!/usr/bin/env bash
# T4: VM 한 대를 정지하고 0.2초 간격 요청으로 중단 시간을 잰다. 사용자가 실행: bash tests/measure/t4.sh web-1|data-2|data-1
# VM 정지와 시작은 사용자가 콘솔에서 한다. 요청 종류마다 첫 실패부터 연속 성공(25회, 5초)까지를 report.py가 계산한다.
. "$(dirname "$0")/lib.sh"
CASE="${1:-}"
case "$CASE" in web-1 | data-1 | data-2) ;; *) stop "usage: t4.sh web-1|data-2|data-1" ;; esac
MAX="${MAX:-3000}" # 로그인 토큰이 1시간이므로 그보다 짧게
pc=""
cleanup() {
  o "touch $R/out/stop" 2>/dev/null || true
  if [ -n "$pc" ]; then kill "$pc" 2>/dev/null || true; fi
}
trap cleanup EXIT
recent_ok() { # 종류: 최근 25번이 모두 성공인가
  [ "$(o "grep ',$1,' $R/out/probe.csv | tail -n 25 | cut -d, -f4 | sort | uniq -c | awk '{print \$1\":\"\$2}' | tr '\n' ' '" | tr -d ' ')" = "25:1" ]
}
wait_ok() { # 초, 종류...
  local max="$1" k i; shift
  for k in "$@"; do
    for i in $(seq 1 $((max / 5))); do
      if recent_ok "$k"; then say "$k ok"; break; fi
      [ $((i % 6)) = 0 ] && say "waiting for $k"
      [ "$i" = $((max / 5)) ] && { say "$k did not recover in ${max}s"; return 1; }
      sleep 5
    done
  done
}

rejoin() {
  if [ "$CASE" = data-1 ]; then
    for i in $(seq 1 60); do
      s="$(v data-1 'sudo docker exec payuse-data-pg-1 cat /var/lib/postgresql/data/status' 2>/dev/null || true)"
      case "$s" in fenced*) break ;; esac
      sleep 5
    done
    echo "data-1 status: $s" | tee -a "$RUN/rejoin.txt"
    case "$s" in fenced*) ;; *) stop "data-1 is not fenced. 고치지 말고 전달하세요" ;; esac # 상태 파일은 "fenced 시각"
    confirm "data-1의 옛 데이터 이름을 바꾸고 새 Standby로 다시 복제합니다(옛 데이터는 남음)." REJOIN
    v data-1 'cd /opt/payuse/src/deploy && sudo bash dc.sh stop pg && sudo bash dc.sh run --rm -T --no-deps --entrypoint bash pg -c "mv /var/lib/postgresql/data/main /var/lib/postgresql/data/old-primary.$(date +%s)" && sudo bash dc.sh up -d pg' >>"$RUN/rejoin.txt" 2>&1
    for i in $(seq 1 60); do
      [ "$(pgq data-2 "select count(*) from pg_stat_replication where state='streaming'" || true)" = 2 ] && break
      sleep 5
    done
    pgq data-2 "select application_name, state from pg_stat_replication" | tee -a "$RUN/rejoin.txt"
    mark rejoined
  fi
}
finish_t4() {
  if [ -z "${RESUME:-}" ]; then # 이어서 할 때는 요청 기록이 이미 끝나 회복을 기다릴 수 없다
    wait_ok 600 ready list share link upload || true
    mark recovered
  fi
  sleep 30
  o "touch $R/out/stop"
  rwait t4 120 || true
  touch "$RUN/pc.stop"
  sleep 8
  rm -f "$RUN/pc.stop"
  pc=""
  fetch probe.csv
  finish
  purge
  bash tests/cloud/health.sh | tee "$RUN/health.txt" || say "health failed. 전달하세요"
  echo "T4 DONE: $RUN"
}

# data-1 시험이 상태 확인 단계에서 멈췄을 때 이어서 한다: RESUME=evidence/T4/…-data-1 bash tests/measure/t4.sh data-1
# 요청 기록(probe)은 멈출 때 끝났으므로 다시 시작하지 않는다. 재합류와 마무리만 한다.
if [ -n "${RESUME:-}" ]; then
  [ "$CASE" = data-1 ] && [ -f "$RESUME/facts-before.txt" ] || stop "RESUME needs an existing data-1 folder"
  [ "$(primary)" = data-2 ] || stop "primary is not data-2. 전달하세요"
  RUN="$RESUME"
  d="$(basename "$RUN")"
  START="$(date -d "${d:0:4}-${d:4:2}-${d:6:2} ${d:9:2}:${d:11:2}:${d:13:2}" +%s)"
  SETTINGS='{"case":"data-1","interval_seconds":0.2,"timeout_seconds":5,"kinds":["ready","list","share","link","upload"],"stop":"console stop (not forced)","primary_before":"data-1","resumed":"fence status check stopped the script; probe ended at that point"}'
  echo "resumed,$(o 'date +%s%3N')" | tee -a "$RUN/marks.csv"
  rejoin
  finish_t4
  exit 0
fi

precheck 20000000
p="$(primary)"
if [ "$CASE" = data-1 ] && [ "$p" != data-1 ]; then stop "data-1 is not primary (primary=$p)"; fi
if [ "$CASE" = data-2 ] && [ "$p" != data-1 ]; then stop "run data-2 while data-1 is primary (primary=$p)"; fi
confirm "$CASE VM을 정지하는 시험입니다. 다른 사용자가 없을 때만 실행하세요." YES
SETTINGS="{\"case\":\"$CASE\",\"interval_seconds\":0.2,\"timeout_seconds\":5,\"kinds\":[\"ready\",\"list\",\"share\",\"link\",\"upload\"],\"stop\":\"console stop (not forced)\",\"primary_before\":\"$p\"}"
begin T4 "$CASE"
prep --files 20 --links 10
echo "python3 probe.py $BASE target.json out/probe.csv --cycle 'ready list share link upload' --rps 25 --seconds $MAX --stop-file out/stop" | rrun t4
if [ "$CASE" = web-1 ]; then # PC(VPN) 비교는 이때 한 번만
  python tests/measure/ops/probe.py "https://$PUB" - "$RUN/probe-pc.csv" --cycle ready --rps 5 --seconds "$MAX" --stop-file "$RUN/pc.stop" --max-disk 100 >"$RUN/probe-pc.log" 2>&1 &
  pc=$!
fi
say "정상 상태를 60초 기록합니다"
sleep 60
wait_ok 60 ready list share link upload || stop "not healthy before the test"

read -rp "콘솔에서 $CASE 를 Stop(강제 아님)하고, 확인 단추를 누른 순간 Enter: " _
mark stop_pressed
read -rp "콘솔에 Stopped가 보이면 Enter: " _
mark stopped_seen

if [ "$CASE" = data-1 ]; then
  wait_ok 120 ready list share || true
  confirm "data-1이 Stopped인 것을 확인했습니까? data-2를 새 Primary로 승격합니다(되돌릴 수 없음, data-1은 다시 복제해야 함)." PROMOTE
  mark promote_start
  v data-2 'sudo docker exec -u postgres payuse-data-pg-1 /usr/lib/postgresql/16/bin/pg_ctl promote -D /var/lib/postgresql/data/main'
  mark promoted
  wait_ok 600 link || stop "writes did not recover"
  mark db_write_ok
  v ops 'sudo bash /opt/payuse/src/deploy/dc.sh run --rm -T base' || say "base backup failed"
else
  sleep 60
fi

[ "$(primary)" = "$([ "$CASE" = data-1 ] && echo data-2 || echo data-1)" ] || stop "unexpected primary. VM을 켜지 말고 전달하세요"
read -rp "콘솔에서 $CASE 를 Start하고, 누른 순간 Enter: " _
mark start_pressed
read -rp "콘솔에 Running이 보이면 Enter: " _
mark running_seen
if [ "$CASE" = data-1 ]; then rejoin; fi
finish_t4
