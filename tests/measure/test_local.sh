#!/usr/bin/env bash
# 측정 도구 시험. tests/local의 서비스를 켜고, SSH와 systemd를 흉내 낸 컨테이너 안에서 실제 스크립트를 작은 크기로 실행한다.
# 여기서 나온 숫자는 측정값이 아니다. VM, 실제 SSH, VIP는 시험하지 않는다. Git Bash: bash tests/measure/test_local.sh
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/../.." && pwd)"
host() { if command -v cygpath >/dev/null; then cygpath -m "$1"; else echo "$1"; fi; }
d() { MSYS_NO_PATHCONV=1 docker "$@"; }
K6=grafana/k6:2.4.0@sha256:d41bb79cd8de5a7ad619b53570e3712633e8bff0937010a5c6c57a4747e7a276
NET=payuse-local_default
out="$(mktemp -d)"
state="$(mktemp -d)"; chmod 777 "$state" "$out"
for v in PG_SUPER_PASSWORD PG_OWNER_PASSWORD PG_APP_PASSWORD PG_REPL_PASSWORD PG_MONITOR_PASSWORD JWT_SECRET INTERNAL_KEY; do
  export "$v=$(python -c 'import secrets; print(secrets.token_hex(24))' | tr -d '\r')"
done
export STATE_DIR="$(host "$state")"
dc() { MSYS_NO_PATHCONV=1 docker compose -f "$(host "$root/tests/local/compose.yml")" "$@"; }
cleanup() {
  docker rm -f payuse-measure-pc payuse-measure-prom >/dev/null 2>&1
  [ "${KEEP:-0}" = 1 ] || dc --profile tests --profile meter down -v --remove-orphans >/dev/null 2>&1
  rm -rf "$out"
}
trap cleanup EXIT
fail=0
eq() { [ "$2" = "$3" ] && echo "ok: $1 = $2" || { echo "FAIL: $1: got '$2' want '$3'"; fail=1; }; }
yes() { local m="$1"; shift; "$@" >/dev/null 2>&1 && echo "ok: $m" || { echo "FAIL: $m"; fail=1; }; }

dc up -d --build --wait --wait-timeout 240 api1 api2 nginx >"$out/up.log" 2>&1 || { tail -5 "$out/up.log"; exit 1; }
dc --profile meter up -d meter1 >/dev/null 2>&1
for i in $(seq 1 60); do
  dc exec -T api1 python -c "import json,urllib.request as u; assert json.load(u.urlopen('http://m1:9333/dir/assign?replication=001',timeout=3)).get('fid')" >/dev/null 2>&1 && break
  sleep 2
done

# 저장소 사본에서 실행해 실제 evidence를 건드리지 않는다.
mkdir -p "$out/w" && (cd "$root" && tar -cf - tests/measure tests/unit docs/PLAN.md) | tar -xf - -C "$out/w"
mkdir -p "$out/w/tests/cloud" "$out/w/evidence" "$out/bin" "$out/ops"
cat >"$out/w/tests/cloud/env.sh" <<'EOF'
PUB=nginx:8080
ops() { bash -c "$*"; }
vm() { shift; bash -c "$*"; }
pgq() { echo 0; }
EOF
cat >"$out/hook.sh" <<'EOF'
BASE=http://nginx:8080
MASTER=m1:9333
check() { echo "CHECK SKIPPED"; }
primary() { echo data-1; }
EOF
printf '#!/bin/sh\nexec env "$@"\n' >"$out/bin/sudo"
printf '#!/bin/bash\nwhile [ "$1" != bash ]; do shift; done\ncd /home/ubuntu/payuse-measure\nsetsid "$@" >/dev/null 2>&1 &\n' >"$out/bin/systemd-run"
# k6는 따로 실행한 원본을 돌려주고, 나머지 docker 명령은 기록만 한다.
printf '#!/bin/bash\necho "$*" >>/tmp/docker.log\ncase "$*" in *k6*) cp /fake/raw.csv.gz /home/ubuntu/payuse-measure/out/raw.csv.gz; echo "{}" >/home/ubuntu/payuse-measure/out/k6-summary.json ;; esac\n' >"$out/bin/docker"
printf '#!/bin/sh\nexec python3 "$@"\n' >"$out/bin/python"
printf '#!/bin/sh\ncase "$1" in 60|35|30|15|8) exec /usr/bin/sleep 1 ;; *) exec /usr/bin/sleep "$1" ;; esac\n' >"$out/bin/sleep"
chmod +x "$out"/bin/*

echo "== k6"
d run --rm --network "$NET" -v "$(host "$out/w/tests/measure/ops"):/m:ro" -v "$(host "$out"):/o" -w /m python:3.12.16-slim-bookworm \
  python prep.py http://nginx:8080 /o/t.json --files 3 --links 1 || fail=1
key="$(python -c 'import json,sys; print(json.load(open(sys.argv[1]))["key"])' "$(host "$out/t.json")" | tr -d '\r')"
mkdir "$out/k6"; chmod 777 "$out/k6" 2>/dev/null
d run --rm --network "$NET" --memory 400m -e KEY="$key" -e BASE=http://nginx:8080 -e STEPS=5,10 -e STEP_SECONDS=8 -e K6_CSV_TIME_FORMAT=unix_milli \
  -v "$(host "$here/ops/list.js"):/list.js:ro" -v "$(host "$out/k6"):/out" "$K6" run --quiet --out csv=/out/raw.csv.gz /list.js >"$out/k6.log" 2>&1
eq "k6 exit" "$?" 0
gzip -dc "$out/k6/raw.csv.gz" | awk -F, '$1=="http_req_duration"{n++} END{print n}' | { read -r n; [ "$n" -gt 480 ] && echo "ok: k6 requests $n" || { echo "FAIL: k6 requests $n"; fail=1; }; }

d run -d --name payuse-measure-pc --network "$NET" -e MEASURE_TEST=/hook.sh -e PYTHONDONTWRITEBYTECODE=1 \
  -v "$(host "$out/w"):/w" -v "$(host "$out/bin"):/stub:ro" -v "$(host "$out/hook.sh"):/hook.sh:ro" -v "$(host "$out/k6"):/fake:ro" -w /w payuse-template-test sleep 3600 >/dev/null
d run -d --name payuse-measure-prom --network container:payuse-measure-pc prom/prometheus:v3.16.0 >/dev/null # 빈 지표. 질의 문법만 본다
pc() { d exec payuse-measure-pc bash -c "export PATH=/stub:\$PATH; $*"; }
pc 'cp /stub/* /usr/local/bin/; mkdir -p /home/ubuntu/payuse-measure /etc/payuse /var/lib/docker/volumes/payuse-data_volume/_data; echo NODE=web-1 >/etc/payuse/node.env; echo web >/etc/payuse/role; cd /w && git init -q && git config user.email t@example.invalid && git config user.name t && git add tests && git commit -qm t' >/dev/null
pcrun() { # 이름, 입력, 명령
  printf "$2" | d exec -i payuse-measure-pc bash -c "cd /w && $3" >"$out/$1.log" 2>&1
  local rc=$?
  eq "$1 exit" "$rc" 0
  [ "$rc" = 0 ] || tail -15 "$out/$1.log"
}
echo "== t1"; pcrun t1 'YES\n' "sed -i 's/ip -4 -o addr show | grep -c .192.168.10.10.. || true/echo 1/' tests/measure/t1.sh; RUNS=1 STEPS=5,10 STEP_SECONDS=8 bash tests/measure/t1.sh"
echo "== t2"; pcrun t2 'YES\n' "sed -i 's/SIZE=10000000/SIZE=500000/' tests/measure/t2.sh; TOTAL=12 USERS=3 bash tests/measure/t2.sh"
size() { dc exec -T v1 du -s /data | cut -f1 | tr -d '
'; }
a="$(size)"
dc exec -T -e TRASH_DAYS=0 api1 python -m payuse.jobs cleanup
pc 'curl -sf -m 100 "http://m1:9333/vol/vacuum?garbageThreshold=0.0001" >/dev/null' && echo "ok: vacuum request" || { echo "FAIL: vacuum request"; fail=1; }
sleep 20; b="$(size)"
[ "$b" -lt $((a - 4000)) ] && echo "ok: space returned $a -> $b KiB" || { echo "FAIL: space $a -> $b KiB"; fail=1; }
echo "== t3 (load only)"
pcrun t3 '' ". tests/measure/lib.sh; CHECK_LOG=/dev/null; SETTINGS='{\"case\":\"share\",\"cache\":\"on\",\"round\":1,\"size\":500000,\"total\":20,\"concurrency\":3,\"note\":\"t\"}'; begin T3 t; prep --files 1 --large 500000 --links 1; echo 'python3 load.py http://nginx:8080 target.json out/load.csv --mode share --total 20 --concurrency 3' | rrun t3; rwait t3 60; fetch load.csv; finish; purge"
echo "== t6"; pcrun t6start '' "mkdir -p ~/.payuse; SECONDS_TOTAL=20 bash tests/measure/t6.sh start"
sleep 25; pcrun t6collect '' "bash tests/measure/t6.sh collect"
echo "== t4 (no VM is stopped, so no outage)"; pcrun t4 'YES




' "bash tests/measure/t4.sh data-2"
eq "t4 marks" "$(pc 'cut -d, -f1 /w/evidence/T4/*/marks.csv | tr "
" " "')" "stop_pressed stopped_seen start_pressed running_seen recovered "
echo "== t7"; pcrun t7 '' "sed -i 's/echo \"python3 count_bytes/echo \"SETTLE=8 python3 count_bytes/' tests/measure/t7.sh; bash tests/measure/t7.sh"
echo "== report"; pcrun report '' "python3 tests/measure/report.py && python3 tests/measure/mask_check.py"
grep -A16 '^## T4' "$out/w/docs/measurements.md" | cut -c1-120
grep -vE '^$' "$out/w/docs/measurements.md" | grep -E '^\|' | cut -c1-200 | head -40

echo "== T5 SQL: drop and restore share_links"
pq() { dc exec -T pg1 psql -U postgres -d payuse -Atq -v ON_ERROR_STOP=1 "$@" | tr -d '
'; }
before="$(pq -c "select count(*) from share_links")"
dc exec -T pg1 pg_dump -U postgres -d payuse -t share_links >"$out/links.sql"
D="$(printf 'select clock_timestamp(); drop table share_links;
' | pq | head -n1)"
[ -n "$D" ] && echo "ok: damage time" || { echo "FAIL: damage time"; fail=1; }
pq --single-transaction <"$out/links.sql" >/dev/null || fail=1
eq "rows restored" "$(pq -c "select count(*) from share_links")" "$before"
eq "grants and owner" "$(pq -c "select has_table_privilege('payuse_app','share_links','SELECT,INSERT,UPDATE,DELETE'), has_table_privilege('payuse_app','share_links','TRUNCATE'), tableowner from pg_tables where tablename='share_links'")" "t|f|payuse_owner"
eq "constraints" "$(pq -c "select count(*) from pg_constraint where conrelid='share_links'::regclass and contype in ('f','p','u','c')")" 5
yes "link works after restore" d run --rm --network "$NET" -v "$(host "$here/ops"):/m:ro" -w /m python:3.12.16-slim-bookworm python prep.py http://nginx:8080 /tmp/t.json --files 1 --links 1
W="$(pq -c "select min(created_at) from share_links where created_at > '$D'")"
L="$(pq -c "select max(created_at) from share_links where created_at < '$D'")"
pq -c "select json_build_object('rpo_seconds', round(extract(epoch from timestamptz '$D' - timestamptz '$L')::numeric, 3), 'rto_seconds', round(extract(epoch from timestamptz '$W' - timestamptz '$D')::numeric, 3))" | grep -q rto_seconds && echo "ok: result json" || { echo "FAIL: result json"; fail=1; }

echo "== cache switch"
CACHE_OFF=1 dc up -d --no-deps --force-recreate --wait nginx >/dev/null 2>&1
cache() { d run --rm --network "$NET" -v "$(host "$here/ops"):/m:ro" -v "$(host "$out"):/o" -w /m python:3.12.16-slim-bookworm sh -c \
  'python prep.py http://nginx:8080 /tmp/t.json --files 1 --large 100000 --links 1 >/dev/null && python load.py http://nginx:8080 /tmp/t.json /tmp/l.csv --mode share --total 4 --concurrency 1 >/dev/null && cut -d, -f8 /tmp/l.csv | tail -n +2 | tr "\n" " "' | tr -d '\r'; }
eq "cache off" "$(cache)" "BYPASS BYPASS BYPASS BYPASS "
CACHE_OFF=0 dc up -d --no-deps --force-recreate --wait nginx >/dev/null 2>&1
eq "cache on" "$(cache)" "MISS HIT HIT HIT "

yes "no metrics failure" pc 'test -z "$(ls /w/evidence/*/*/metrics-failed.txt 2>/dev/null)"'
yes "billing matches" pc "python3 -c 'import json,glob; x=json.load(open(glob.glob(\"/w/evidence/T7/*/result.json\")[0])); assert x[\"complete\"][\"error_percent\"] == 0, x'"
pc 'cat /w/evidence/T7/*/result.json; cat /w/evidence/T2/*/load.csv | head -3; cat /w/evidence/T6/*/meta.json | head -20'

[ "$fail" = 0 ] && echo "MEASURE TOOLS PASSED" || echo "MEASURE TOOLS FAILED"
exit "$fail"
