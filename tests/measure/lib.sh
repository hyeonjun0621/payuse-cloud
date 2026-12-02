# 측정 스크립트가 함께 쓴다. 저장소 폴더에서 . tests/measure/lib.sh 로 불러온다.
# 부하와 기록은 ops에서 systemd 작업으로 돌리므로 VPN이 끊겨도 계속된다. 공용 IP와 토큰은 기록하지 않는다.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../.."
. tests/cloud/env.sh
R=/home/ubuntu/payuse-measure
BASE=https://192.168.10.10
MASTER=192.168.10.31:9333
NODES="web-1 web-2 data-1 data-2 ops"
LIMIT_BYTES=4500000000 # 테스트 데이터 상한(논리)
K6=grafana/k6:2.4.0@sha256:d41bb79cd8de5a7ad619b53570e3712633e8bff0937010a5c6c57a4747e7a276
RUN="" START="" SETTINGS="{}"

stop() { echo "STOP: $*"; exit 1; }
say() { echo "$(date +%T) $*"; }
v() { vm "$@" </dev/null; }
o() { ops "$@" </dev/null; }
confirm() { # 안내, 입력할 낱말
  local a
  if [ "$2" = YES ] && [ "${ASSUME_YES:-0}" = 1 ]; then return 0; fi # all_load.sh가 처음에 한 번 물었다
  read -rp "$1 계속하려면 $2 를 입력: " a
  [ "$a" = "$2" ] || stop "cancelled"
}
primary() {
  local n
  for n in data-1 data-2; do
    if [ "$(v "$n" 'sudo docker exec -u postgres payuse-data-pg-1 psql -d payuse -Atqc "select pg_is_in_recovery()"' 2>/dev/null)" = f ]; then echo "$n"; return; fi
  done
  return 1
}
firing() { o "curl -sf http://127.0.0.1:9090/api/v1/alerts" | python -c 'import json,sys; print(" ".join(sorted({a["labels"]["alertname"] for a in json.load(sys.stdin)["data"]["alerts"] if a["state"]=="firing"})))' | tr -d '\r'; }

# 시작 전 확인. 인자는 이번에 새로 만들 논리 바이트.
check() {
  local planned="${1:-0}" n d used p a ver="" vip
  [ -n "$PUB" ] || stop "no public ip"
  ssh-add -l >/dev/null 2>&1 || stop "ssh key is not loaded (ssh-agent, ssh-add)"
  [ -z "$(git status --porcelain -- tests/measure deploy app config)" ] || stop "commit the code first"
  [ "${ALLOW_T6:-0}" = 1 ] || [ "$(o 'systemctl is-active payuse-t6' || true)" != active ] || stop "T6 is running"
  # 대상이 내 서버인지: 다섯 VM의 이름과 배포 버전, VIP 인증서가 web-1이나 web-2의 것인지
  for n in $NODES; do
    d="$(v "$n" '. /etc/payuse/node.env; echo "$NODE $(cat /var/lib/payuse/version)"; df -B1 --output=avail,pcent / | tail -n1; ls /var/lib/payuse/ready')" || stop "$n is not ready"
    echo "$d" | tr '\n' ' '; echo
    [ "$(echo "$d" | head -n1 | cut -d' ' -f1)" = "$n" ] || stop "$n is not my server"
    [ -z "$ver" ] || [ "$ver" = "$(echo "$d" | head -n1 | cut -d' ' -f2-)" ] || stop "$n has another version"
    ver="$(echo "$d" | head -n1 | cut -d' ' -f2-)"
    [ "$(echo "$d" | sed -n 2p | awk '{print $2+0}')" -lt 75 ] || stop "$n disk over 75%"
    case "$n" in data-*) [ "$(echo "$d" | sed -n 2p | awk '{printf "%d", $1/1e6}')" -gt 6000 ] || stop "$n free disk under 6 GB" ;; esac
  done
  vip="$(o 'echo | openssl s_client -connect 192.168.10.10:443 2>/dev/null | openssl x509 -noout -fingerprint -sha256')"
  [ -n "$vip" ] || stop "no certificate on VIP"
  [ "$vip" = "$(v web-1 'sudo openssl x509 -in /etc/haproxy/payuse.pem -noout -fingerprint -sha256')" ] ||
    [ "$vip" = "$(v web-2 'sudo openssl x509 -in /etc/haproxy/payuse.pem -noout -fingerprint -sha256')" ] || stop "VIP is not my server"
  echo "VIP certificate matches my web server"
  p="$(primary)" || stop "no primary"
  used="$(pgq "$p" "select coalesce(sum(size),0) from files")"
  echo "primary=$p test_data=$used planned=$planned limit=$LIMIT_BYTES"
  [ $((used + planned)) -le "$LIMIT_BYTES" ] || stop "test data limit 4.5 GB"
  [ "$(pgq "$p" "select count(*) from pg_stat_replication where state='streaming'")" = 2 ] || stop "replication is not healthy"
  for n in $(seq 1 40); do
    a="$(firing)"
    [ -z "$a" ] && break
    say "waiting for alerts to clear: $a"
    sleep 15
  done
  [ -z "$a" ] || stop "alerts firing: $a"
  echo "CHECK OK"
}

push() { tar -C tests/measure/ops --exclude=__pycache__ -cf - . | ops "mkdir -p -m 700 $R && tar -xf - -C $R"; }
facts() { # before|after
  local n
  for n in $NODES; do
    echo "== $n pc_before=$(date +%s.%N)"
    vm "$n" 'bash -s' <tests/measure/ops/facts.sh 2>/dev/null || echo "no answer"
    echo "== $n pc_after=$(date +%s.%N)"
  done | tr -d '\r' >"$RUN/facts-$1.txt"
}
# begin T번호 이름: 기록 폴더를 만들고 시작 상태를 남긴다.
begin() {
  RUN="evidence/$1/$(date +%Y%m%d-%H%M%S)-$2"
  mkdir -p "$RUN"
  push
  o "rm -rf $R/out; mkdir -p -m 777 $R/out; chmod 777 $R/out"
  cp "$CHECK_LOG" "$RUN/check.txt" 2>/dev/null || true
  facts before
  START="$(o 'date +%s')"
}
mark() { echo "$1,$(o 'date +%s%3N')" | tee -a "$RUN/marks.csv"; }
fetch() { o "cat $R/out/$1" >"$RUN/$1"; }
# finish: 끝난 상태, Prometheus 값, 실행 조건을 남긴다. 마지막 수집(15초)까지 기다린다.
finish() {
  local end
  end="$(o 'date +%s')"
  sleep 35
  facts after
  o "python3 $R/prom.py $((START - 60)) $((end + 30))" >"$RUN/metrics.json" && gzip -nf "$RUN/metrics.json" || { rm -f "$RUN/metrics.json"; echo "metrics failed" | tee "$RUN/metrics-failed.txt"; }
  python - "$RUN/meta.json" "$RUN" "$START" "$end" "$SETTINGS" "$(git rev-parse HEAD)" <<'PY'
import datetime, json, re, sys
out, run, start, end, settings, commit = sys.argv[1:7]
facts = open(f"{run}/facts-before.txt", encoding="utf-8").read()
kst = datetime.timezone(datetime.timedelta(hours=9))
t = lambda s: datetime.datetime.fromtimestamp(int(s), kst).isoformat()
nodes, name = {}, None
for line in facts.splitlines():
    m = re.match(r"== (\S+) pc_before=(\S+)", line)
    if m:
        name, b = m[1], float(m[2]); nodes[name] = {"containers": []}; continue
    m = re.match(r"== (\S+) pc_after=(\S+)", line)
    if m:
        n = nodes[m[1]]
        if "epoch" in n:
            mid, n["clock_minus_pc_ms"], n["clock_error_ms"] = (b + float(m[2])) / 2, 0, round((float(m[2]) - b) * 500)
            n["clock_minus_pc_ms"] = round((n.pop("epoch") - mid) * 1000)
        continue
    w = line.split()
    if not w or name is None: continue
    n = nodes[name]
    if w[0] == "epoch": n["epoch"] = float(w[1])
    elif w[0] == "version": n["version"] = " ".join(w[1:])
    elif w[0] == "cpu": n["vcpu"], n["memory_kb"] = int(w[1]), int(w[3])
    elif w[0] == "container": n["containers"].append(w[1])
    elif w[0] == "vip": n["vip"] = True
    elif line.startswith("pg recovery"): n["pg"] = "standby" if w[2] == "t" else "primary"
for n in nodes.values(): n["containers"].sort()
json.dump({"start": t(start), "end": t(end), "start_epoch": int(start), "end_epoch": int(end), "tool_commit": commit,
           "settings": json.loads(settings), "nodes": nodes}, open(out, "w", encoding="utf-8", newline="\n"), ensure_ascii=False, indent=1)
PY
  say "saved $RUN"
}
# rrun 이름: 표준 입력의 스크립트를 ops에서 systemd 작업으로 실행한다.
rrun() {
  ops "cat >$R/$1.sh; rm -f $R/$1.rc"
  o "sudo systemd-run -q --collect --unit=payuse-$1 -p User=ubuntu -p WorkingDirectory=$R bash $R/run.sh $1"
}
# rwait 이름 최대초: 끝날 때까지 기다린다. 연결이 끊겨도 다시 시도한다.
rwait() {
  local i rc=""
  for i in $(seq 1 $(($2 / 10))); do
    rc="$(o "cat $R/$1.rc 2>/dev/null" 2>/dev/null || true)"
    [ -n "$rc" ] && break
    [ $((i % 6)) = 0 ] && say "$1 running ($((i * 10))s)"
    sleep 10
  done
  [ -n "$rc" ] || stop "$1 did not finish"
  o "cat $R/$1.log" >"$RUN/$1.log" || true
  [ "$rc" = 0 ] || { say "$1 exit code $rc"; return 1; }
}
prep() { o "cd $R && python3 prep.py $BASE target.json $*"; }
vacuum() { o "curl -sf -m 300 'http://$MASTER/vol/vacuum?garbageThreshold=0.0001' >/dev/null" || say "vacuum request failed"; }
# 시험 파일을 완전히 지운다. 휴지통 전체를 비우므로 시험 데이터만 있는 서버에서만 쓴다.
purge() {
  o "cd $R && python3 trash.py $BASE target.json"
  v web-1 'sudo docker exec -e TRASH_DAYS=0 payuse-web-api-1 python -m payuse.jobs cleanup'
  vacuum
  o "rm -f $R/target.json $R/k6.env"
}
storage_point() { # 이름: data 두 대의 volume 폴더와 디스크 사용량
  local n
  [ -s "$RUN/storage.csv" ] || echo "point,node,volume_bytes,disk_used_bytes" >"$RUN/storage.csv"
  for n in data-1 data-2; do
    echo "$1,$n,$(v "$n" 'sudo du -s -B1 /var/lib/docker/volumes/payuse-data_volume/_data | cut -f1'),$(v "$n" 'df -B1 --output=used / | tail -n1 | tr -d " "')" | tee -a "$RUN/storage.csv"
  done
}
CHECK_LOG="$(mktemp)"
precheck() { check "$@" 2>&1 | tee "$CHECK_LOG"; }
# 도구 시험(test_local.sh)에서만 쓴다.
if [ -n "${MEASURE_TEST:-}" ]; then . "$MEASURE_TEST"; fi
