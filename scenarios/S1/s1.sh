#!/usr/bin/env bash
# S1: 5 RPS 중 web-1과 data-1(Primary) 동시 정지. 사용자가 실행 (README 4장):
#   bash scenarios/S1/s1.sh run before|after     본 실행 (동시 정지 → 승격 → web-1 재시작 → data-1 재합류)
#   bash scenarios/S1/s1.sh web2 before|after    계량 유실 실행 (web-2 정지 → terraform으로 web-2만 재생성)
# VM 정지·시작과 terraform은 사용자가 한다. 스크립트는 시각을 남기고, 승격·재합류·기록을 한다.
. "$(dirname "$0")/../../tests/measure/lib.sh"
MODE="${1:-}" PHASE="${2:-}"
case "$MODE:$PHASE" in run:before | run:after | web2:before | web2:after) ;; *) stop "usage: s1.sh run|web2 before|after" ;; esac
MAX="${MAX:-3000}" # 로그인 토큰이 1시간이므로 그보다 짧게
UPLOAD_GOAL=900    # 업로드 복구 목표 15분
CYCLE="ready list share link upload"
# 개선 후에는 data-3이 있다.
if terraform -chdir=terraform output -json private_ips 2>/dev/null | grep -q '"data-3"'; then NODES="web-1 web-2 data-1 data-2 data-3 ops"; fi
case "$PHASE" in
  before) [[ "$NODES" != *data-3* ]] || stop "data-3 exists: this is not the before state" ;;
  after) [[ "$NODES" == *data-3* ]] || stop "no data-3: apply the S1 improvement first" ;;
esac

recent_ok() { # 종류: 최근 25번이 모두 성공인가 (종류마다 초당 1회라 25초)
  [ "$(o "grep ',$1,' $R/out/probe.csv | tail -n 25 | cut -d, -f4 | sort | uniq -c | awk '{print \$1\":\"\$2}' | tr '\n' ' '" | tr -d ' ')" = "25:1" ]
}
wait_ok() { # 초, 종류...
  local max="$1" k i; shift
  for k in "$@"; do
    for i in $(seq 1 $((max / 5))); do
      if recent_ok "$k"; then say "$k ok"; break; fi
      [ $((i % 12)) = 0 ] && say "waiting for $k"
      [ "$i" = $((max / 5)) ] && { say "$k did not recover in ${max}s"; return 1; }
      sleep 5
    done
  done
}
cleanup() { o "touch $R/out/stop" 2>/dev/null || true; }
trap cleanup EXIT

start_load() { # 이름
  bash scenarios/S1/precheck.sh "$RUN" >/dev/null || stop "precheck failed: $RUN/precheck.txt"
  prep --files 20 --links 10
  echo "python3 probe.py $BASE target.json out/probe.csv --cycle '$CYCLE' --rps 5 --seconds $MAX --stop-file out/stop" | rrun "$1"
  mark load_start
  say "정상 상태를 60초 기록합니다"
  sleep 60
  wait_ok 60 $CYCLE || stop "not healthy before the test"
}
end_load() { # 이름
  sleep 30
  o "touch $R/out/stop"
  rwait "$1" 120 || true
  mark load_stop
  fetch probe.csv
  say "계량 수집을 기다립니다(150초, 수집 주기 60초)"
  sleep 150
  o "cd $R && python3 meter_check.py $BASE target.json out/probe.csv" | tee "$RUN/meter.txt"
  mark meter_checked
  o "curl -sf -m 10 http://$MASTER/dir/status" >"$RUN/dir-status.txt" || true
  finish
  local s e
  s="$(date -u -d "@$((START - 60))" +%Y-%m-%dT%H:%M:%SZ)" e="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  bash scenarios/S1/collect_logs.sh "$RUN" "$s" "$e" || say "log collection failed"
  purge
  bash tests/cloud/health.sh | tee "$RUN/health.txt" || say "health failed. 전달하세요"
}

rejoin_data1() { # T4와 같은 재합류 절차 (docs/runbooks/G5.md)
  local s i
  for i in $(seq 1 60); do
    s="$(v data-1 'sudo docker exec payuse-data-pg-1 cat /var/lib/postgresql/data/status' 2>/dev/null || true)"
    case "$s" in fenced*) break ;; esac
    sleep 5
  done
  echo "data-1 status: $s" | tee -a "$RUN/rejoin.txt"
  case "$s" in fenced*) ;; *) stop "data-1 is not fenced. 고치지 말고 전달하세요" ;; esac
  confirm "data-1의 옛 데이터 이름을 바꾸고 새 Standby로 다시 복제합니다(옛 데이터는 남음)." REJOIN
  v data-1 'cd /opt/payuse/src/deploy && sudo bash dc.sh stop pg && sudo bash dc.sh run --rm -T --no-deps --entrypoint bash pg -c "mv /var/lib/postgresql/data/main /var/lib/postgresql/data/old-primary.$(date +%s)" && sudo bash dc.sh up -d pg' >>"$RUN/rejoin.txt" 2>&1
  for i in $(seq 1 60); do
    [ "$(pgq data-2 "select count(*) from pg_stat_replication where state='streaming'" </dev/null || true)" = 2 ] && break
    sleep 5
  done
  pgq data-2 "select application_name, state from pg_stat_replication" </dev/null | tee -a "$RUN/rejoin.txt"
  mark rejoined
}

precheck 20000000
p="$(primary)"
# 본 실행은 data-1(Primary)을 멈추므로 data-1이 Primary여야 한다. web-2 실행은 DB를 건드리지 않으므로 Primary가 한 대이기만 하면 된다.
if [ "$MODE" = run ]; then
  [ "$p" = data-1 ] || stop "data-1 is not primary (primary=$p). README 6장 결정 1: 다시 배포해 data-1을 Primary로 만든 뒤 실행"
else
  case "$p" in data-1 | data-2) ;; *) stop "no single primary (primary=$p)" ;; esac
fi

if [ "$MODE" = run ]; then
  confirm "web-1과 data-1을 강제 정지하고 data-2를 승격하는 시나리오입니다. 다른 사용자가 없을 때만 실행하세요." YES
  SETTINGS="{\"scenario\":\"S1\",\"phase\":\"$PHASE\",\"rps\":5,\"cycle\":\"$CYCLE\",\"timeout_seconds\":5,\"stop\":\"console force stop\",\"primary_before\":\"$p\",\"nodes\":\"$NODES\"}"
  begin S1 "$PHASE"
  start_load s1

  read -rp "콘솔에서 web-1과 data-1을 강제 정지(Force stop)하고, 두 번째 확인 단추를 누른 순간 Enter: " _
  mark stop_pressed
  stop_ms="$(tail -n1 "$RUN/marks.csv" | cut -d, -f2)"
  read -rp "콘솔에 두 VM이 Stopped로 보이면 Enter (지금 알림 화면을 캡처하세요: 2-alerts-firing.png): " _
  mark stopped_seen
  wait_ok 60 share list || true
  mark read_checked

  confirm "data-1이 Stopped인 것을 콘솔에서 다시 확인했습니까? data-2를 새 Primary로 승격합니다(되돌릴 수 없음, data-1은 다시 복제)." PROMOTE
  mark promote_start
  v data-2 'sudo docker exec -u postgres payuse-data-pg-1 /usr/lib/postgresql/16/bin/pg_ctl promote -D /var/lib/postgresql/data/main'
  mark promoted
  wait_ok 600 link && mark db_write_ok || mark db_write_timeout
  v ops 'sudo bash /opt/payuse/src/deploy/dc.sh run --rm -T base' >"$RUN/base-after-promote.txt" 2>&1 || say "base backup failed"

  # 업로드: 정지부터 15분까지 기다린다. 못 지키면 미달로 남기고 계속한다.
  left=$(((stop_ms + UPLOAD_GOAL * 1000 - $(o 'date +%s%3N')) / 1000))
  if [ "$left" -gt 5 ] && wait_ok "$left" upload; then mark upload_ok; else mark upload_timeout; fi
  o "curl -sf -m 10 http://$MASTER/dir/status" >"$RUN/dir-status-during.txt" || true

  [ "$(primary)" = data-2 ] || stop "unexpected primary. VM을 켜지 말고 전달하세요"
  read -rp "콘솔에서 web-1을 Start(재생성 아님)하고, 누른 순간 Enter: " _
  mark web1_start
  read -rp "web-1이 Running으로 보이면 Enter: " _
  mark web1_running
  read -rp "콘솔에서 data-1을 Start하고, 누른 순간 Enter: " _
  mark data1_start
  read -rp "data-1이 Running으로 보이면 Enter (4-console-running.png): " _
  mark data1_running
  rejoin_data1
  wait_ok 600 $CYCLE && mark recovered || mark not_recovered
  end_load s1
  echo "S1 RUN DONE: $RUN"
else
  confirm "web-2를 강제 정지하고 terraform으로 web-2만 다시 만드는 계량 유실 시험입니다." YES
  SETTINGS="{\"scenario\":\"S1\",\"phase\":\"$PHASE\",\"case\":\"web-2 replace\",\"rps\":5,\"cycle\":\"$CYCLE\",\"nodes\":\"$NODES\"}"
  begin S1 "$PHASE-web2"
  start_load s1w
  say "web-2를 거친 요청이 쌓이도록 2분 더 기록합니다"
  sleep 120
  read -rp "콘솔에서 web-2를 강제 정지하고, 누른 순간 Enter: " _
  mark web2_stop
  cat <<'EOF'
다른 Git Bash 창의 project 폴더에서 web-2만 다시 만듭니다 (plan을 먼저 보고 1 add, 1 destroy인지 확인):
  terraform -chdir=terraform plan -replace='module.compute.cloudstack_instance.node["web-2"]' -out=tfplan-web2
  terraform -chdir=terraform apply tfplan-web2 && rm -f terraform/tfplan-web2
  ssh-keygen -R 192.168.10.12 -f ~/.ssh/payuse_known_hosts
EOF
  read -rp "apply가 끝나면 Enter: " _
  mark web2_replaced
  for i in $(seq 1 90); do
    v web-2 'test -f /var/lib/payuse/ready' 2>/dev/null && break
    [ $((i % 6)) = 0 ] && say "waiting for web-2 setup"
    sleep 20
  done
  v web-2 'test -f /var/lib/payuse/ready' || stop "web-2 is not ready. 전달하세요"
  mark web2_ready
  end_load s1w
  echo "S1 WEB-2 DONE: $RUN"
fi
