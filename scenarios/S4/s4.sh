#!/usr/bin/env bash
# S4: 더미 키 유출, 공유 링크 대량 다운로드, web-1 → ops:4444 연결 시도 한 번. 사용자가 실행 (README 4장):
#   bash scenarios/S4/s4.sh before|after
#   bash scenarios/S4/s4.sh source     출발지 차단 단계만 (개선 후 상태에서)
# 모든 요청은 ops에서 내 서비스(VIP)로만 보낸다. 키·링크 토큰은 ops의 시험 폴더와 PC 임시 파일에만 두고 기록하지 않는다.
# 대량 다운로드 상한은 MAX_REQ, MAX_BYTES, ABUSE_SECONDS, RPS로 바꿀 수 있다 (README 7장).
. "$(dirname "$0")/../../tests/measure/lib.sh"
PHASE="${1:-}"
case "$PHASE" in before | after | source) ;; *) stop "usage: s4.sh before|after|source" ;; esac
MAX_REQ="${MAX_REQ:-1200}" MAX_BYTES="${MAX_BYTES:-12000000000}" ABUSE_SECONDS="${ABUSE_SECONDS:-600}" RPS="${RPS:-4}"
TEAM_LIMIT=1000000000 # 개선 후 시험 팀 상한 1 GB
OPS=192.168.10.31
if terraform -chdir=terraform output -json private_ips 2>/dev/null | grep -q '"data-3"'; then NODES="web-1 web-2 data-1 data-2 data-3 ops"; fi
k() { o "cd $R && python3 s4.py $BASE target.json $*"; }
tmp="$(mktemp -d)"
cleanup() {
  o "touch $R/out/stop; rm -f $R/k.json $R/k.json.txt $R/l.json" 2>/dev/null || true
  rm -rf "$tmp"
}
trap cleanup EXIT
wait_alert() { # 이름 최대초: firing이 되면 0
  local i
  for i in $(seq 1 $(($2 / 10))); do
    case " $(firing 2>/dev/null) " in *" $1 "*) return 0 ;; esac
    [ $((i % 6)) = 0 ] && say "waiting for $1 alert"
    sleep 10
  done
  return 1
}
# 출발지 차단(README 4장 5번). web마다 이미 'ops → any 443 허용' 규칙이 있어, 같은 조건의 거부는
# ufw가 "Skipping inserting existing rule"로 넣지 않는다(개선 전·후 실행에서 막히지 않은 원인, ai-log 57).
# 그래서 목적지를 VIP와 그 web의 주소로 적어 다른 규칙으로 만들고 맨 앞에 넣는다.
src_rules() { # web: 그 web에 넣을 목적지 주소
  case "$1" in web-1) echo "192.168.10.10 192.168.10.11" ;; web-2) echo "192.168.10.10 192.168.10.12" ;; esac
}
source_block() {
  local w d
  confirm "출발지 차단: web 2대의 ufw 맨 앞에 'ops → VIP·자기 주소 443 거부'를 임시로 넣고, 막히는지 본 뒤 바로 뺍니다(그동안 Availability 알림이 뜰 수 있음)." SOURCE
  for w in web-1 web-2; do
    for d in $(src_rules "$w"); do echo "$w insert to $d: $(v "$w" "sudo ufw insert 1 deny proto tcp from $OPS to $d port 443" 2>&1)"; done
  done | tee "$RUN/source-block.txt"
  mark source_blocked
  # 넣은 규칙과 연결 결과를 남긴다 (ai-log 56)
  for w in web-1 web-2; do echo "== $w"; v "$w" "sudo ufw status numbered | head -n 8; sudo iptables -S ufw-user-input | head -n 5"; done >>"$RUN/source-block.txt" 2>&1 || true
  for d in 192.168.10.10 192.168.10.11 192.168.10.12; do
    echo "$d $(o "curl -sk -o /dev/null -m 5 -w '%{http_code} %{remote_ip}' https://$d/readyz; echo ' exit='\$?" 2>&1)"
  done | tee -a "$RUN/source-block.txt"
  if o "curl -sk -o /dev/null -m 5 https://192.168.10.10/readyz"; then say "still reachable from ops"; else mark source_block_verified; fi
  for w in web-1 web-2; do
    for d in $(src_rules "$w"); do echo "$w delete to $d: $(v "$w" "sudo ufw delete deny proto tcp from $OPS to $d port 443" 2>&1)"; done
  done | tee -a "$RUN/source-block.txt"
  mark source_unblocked
  o "curl -skf -o /dev/null -m 5 https://192.168.10.10/readyz" && mark service_reachable_again || say "VIP not reachable after unblock. 전달하세요"
}

if [ "$PHASE" = source ]; then # 출발지 차단만 다시 확인한다 (ai-log 57). 시험 팀·파일은 만들지 않는다
  precheck 0
  SETTINGS="{\"scenario\":\"S4\",\"phase\":\"after\",\"step\":\"source block only\",\"nodes\":\"$NODES\"}"
  begin S4 after-source
  source_block
  finish
  bash tests/cloud/health.sh | tee "$RUN/health.txt" || say "health failed. 전달하세요"
  echo "S4 SOURCE DONE: $RUN"
  exit 0
fi

precheck 10000000
confirm "S4 모의 사고 시험입니다(더미 키, 내 서비스로만 대량 다운로드, web-1 → ops:4444 한 번). 다른 사용자가 없을 때만 실행하세요." YES
SETTINGS="{\"scenario\":\"S4\",\"phase\":\"$PHASE\",\"abuse\":{\"rps\":$RPS,\"max_req\":$MAX_REQ,\"max_bytes\":$MAX_BYTES,\"seconds\":$ABUSE_SECONDS},\"file_bytes\":10000000,\"nodes\":\"$NODES\"}"
begin S4 "$PHASE"
bash scenarios/S1/precheck.sh "$RUN" >/dev/null || stop "precheck failed: $RUN/precheck.txt"
prep --files 1 --size 10000000 --links 0
if [ "$PHASE" = after ]; then
  k limit "$TEAM_LIMIT" | tee "$RUN/team-limit.json"
  mark team_limit_set
fi

say "== 1. 더미 키 유출"
k key-new k.json | tee "$RUN/key.json"
kid="$(python -c 'import json,sys; print(json.load(open(sys.argv[1]))["key_id"])' "$RUN/key.json")"
(umask 077; o "cat $R/k.json.txt" >"$tmp/key")
o "rm -f $R/k.json.txt"
OUT="$RUN/leak" bash scenarios/S4/leak_test.sh "$tmp/key" | grep -v "LF will be replaced" || stop "leak test failed"
rm -f "$tmp/key"
mark key_detected
k key-revoke "$kid" | tee "$RUN/key-revoke.json"
mark key_revoked
k key-check k.json | tee "$RUN/key-check.json"
grep -q '"status": 401' "$RUN/key-check.json" && mark key_blocked || say "revoked key was not refused. 전달하세요"

say "== 2. 공유 링크 유출과 대량 다운로드"
k link-new l.json | tee "$RUN/link.json"
mark abuse_start
echo "python3 s4.py $BASE target.json abuse l.json out/abuse.csv --rps $RPS --max-req $MAX_REQ --max-bytes $MAX_BYTES --seconds $ABUSE_SECONDS --stop-file out/stop" | rrun s4a
if wait_alert LinkAbuse 600; then mark link_detected; else mark link_not_detected; fi
read -rp "지금 LinkAbuse 알림과 링크별 다운로드 그래프를 캡처하고 Enter (2-linkabuse-firing.png, 3-dashboard-download.png): " _
k link-revoke l.json | tee "$RUN/link-revoke.json"
mark link_revoked
for i in $(seq 1 30); do
  k link-check l.json >"$RUN/link-check.json"
  grep -q '"status": 410' "$RUN/link-check.json" && break
  sleep 2
done
grep -q '"status": 410' "$RUN/link-check.json" && mark link_blocked || say "revoked link still answers: $(cat "$RUN/link-check.json")"

source_block
o "touch $R/out/stop"
rwait s4a 700 || true
mark abuse_stop
fetch abuse.csv
o "cat $R/s4a.log" | tee "$RUN/abuse-result.json"

say "== 3. web-1 → ops:4444 연결 시도 한 번"
mark probe_4444
v web-1 "timeout 3 bash -c '</dev/tcp/$OPS/4444' 2>&1; echo exit=\$?" | tee "$RUN/probe-4444.txt"
say "ufw 지표가 모일 때까지 2분 기다립니다(1분 주기 + 수집)"
sleep 120
f="$(firing)"
echo "firing after 120s: ${f:-none}" | tee "$RUN/alerts-after-4444.txt"
case " $f " in *" UfwOutBlocks "* | *" UfwBlocks "*) mark probe_4444_alerted ;; *) mark probe_4444_not_alerted ;; esac

say "== 4. 전송량과 청구 (계량 수집 150초 대기)"
sleep 150
k usage | tee "$RUN/usage.json"
finish
s="$(date -u -d "@$((START - 60))" +%Y-%m-%dT%H:%M:%SZ)" e="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
bash scenarios/S4/collect_logs.sh "$RUN" "$s" "$e" || say "log collection failed"
purge
bash tests/cloud/health.sh | tee "$RUN/health.txt" || say "health failed. 전달하세요"
echo "S4 DONE: $RUN"
