#!/usr/bin/env bash
# 배포 파일 통합 시험. Git Bash: bash tests/deploy/run.sh
# VM마다 같은 IP를 가진 컨테이너를 두고, 실제 deploy/compose.*.yml을 그 네트워크에서 실행한다.
# KEEP=1이면 끝난 뒤 남긴다. RELAY=1이면 S1 개선(meter_to_ops)을 켜고 ops 중계까지 시험한다. CloudStack, systemd, VIP는 시험하지 않는다 (tests/templates, G2-G3 절차서).
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/../.." && pwd)"
host() { if command -v cygpath >/dev/null; then cygpath -m "$1"; else echo "$1"; fi; }
out="$(mktemp -d)"
net=payuse-deploy
nodes="data-1 data-2 ops web-1 web-2"
declare -A IP=([data-1]=21 [data-2]=22 [ops]=31 [web-1]=11 [web-2]=12)
fail=0
d() { MSYS_NO_PATHCONV=1 docker "$@"; }
dc() { local n="$1"; shift; PAYUSE_ETC="$(host "$out/etc/$n")" PAYUSE_NET="container:payuse-d-$n" bash "$root/deploy/dc.sh" -p "pd-$n" "$@"; }
pg() { local n="$1"; shift; d exec -u postgres "pd-$n-pg-1" psql -d payuse -Atqc "$*"; }
ok() { echo "ok: $*"; }
bad() { echo "FAIL: $*"; fail=1; }
try() { # 초, 설명, 명령
  local s="$1" m="$2" i; shift 2
  for i in $(seq 1 "$s"); do if "$@" >/dev/null 2>&1; then ok "$m (${i}s)"; return 0; fi; sleep 1; done
  bad "$m"; return 1
}
eq() { [ "$2" = "$3" ] && ok "$1 = $2" || bad "$1: got '$2' want '$3'"; }
cleanup() {
  [ "${KEEP:-0}" = 1 ] && { echo "kept, state in $out"; return; }
  for n in $nodes; do dc "$n" --profile "*" down -v --remove-orphans >/dev/null 2>&1; docker rm -f "payuse-d-ha-$n" >/dev/null 2>&1; done
  for n in $nodes; do docker rm -f "payuse-d-$n" >/dev/null 2>&1; done
  docker network rm "$net" >/dev/null 2>&1; docker volume rm payuse-d-state >/dev/null 2>&1
  rm -rf "$out"
}
trap cleanup EXIT
smoke() { d run --rm --network "$net" -v "$(host "$root/tests/cloud"):/t:ro" -v payuse-d-state:/state python:3.12.16-slim-bookworm python /t/smoke.py "${SMOKE_IP:-192.168.10.11}" "$@"; }

docker version >/dev/null 2>&1 || { echo "Docker is not answering"; trap - EXIT; exit 1; }
echo "== prepare"
[ "${RELAY:-0}" = 1 ] && export TF_VAR_meter_to_ops=true
python "$(host "$root/tests/templates/render.py")" "$(host "$out/ud")" >/dev/null || exit 1
python "$(host "$here/prepare.py")" "$(host "$out/ud")" "$(host "$out/etc")" || exit 1
# 시험하는 PC의 루트를 마운트하지 않도록 node exporter만 끈다.
sed -i 's/,node"/"/; s/COMPOSE_PROFILES="node"/COMPOSE_PROFILES=""/' "$out"/etc/*/node.env
[ "${RELAY:-0}" = 1 ] && sed -i 's/METER_RELAY="0"/METER_RELAY="1"/' "$out"/etc/*/node.env # render가 이미 1로 만든다(확인용)
PAYUSE_ETC="$out/etc/ops" bash "$root/deploy/ops.sh" render || exit 1
docker build -q -t payuse-template-test "$(host "$root/tests/templates")" >/dev/null || exit 1
docker network create --subnet 192.168.10.0/24 --gateway 192.168.10.1 "$net" >/dev/null || exit 1
for n in $nodes; do
  d run -d --name "payuse-d-$n" --hostname "$n" --network "$net" --ip "192.168.10.${IP[$n]}" --entrypoint sleep nginx:1.30.8 infinity >/dev/null || exit 1
done

echo "== standby starts first, primary later"
dc data-2 up -d --build >/dev/null 2>&1 || bad "data-2 up"
sleep 12
d exec pd-data-2-pg-1 cat /var/lib/postgresql/data/status 2>/dev/null | grep -q waiting && ok "standby waits for primary" || bad "standby did not wait"
for n in data-1 ops web-1 web-2; do dc "$n" up -d --build >"$out/up-$n.log" 2>&1 || { bad "$n up"; tail -5 "$out/up-$n.log"; }; done
for n in web-1 web-2; do
  d run -d --name "payuse-d-ha-$n" --network "container:payuse-d-$n" -v "$(host "$root"):/opt/payuse/src:ro" -v "$(host "$out/etc/$n"):/etc/payuse:ro" \
    payuse-template-test bash -c 'bash /opt/payuse/src/deploy/web.sh && exec haproxy -db -f /etc/haproxy/haproxy.cfg' >/dev/null
done
try 120 "primary ready" pg data-1 "select 1"
standby_ready() { [ "$(pg data-1 "select count(*) from pg_stat_replication where state='streaming' and application_name<>'pg_receivewal'")" = 1 ]; }
try 120 "standby streaming" standby_ready
wal_ready() { [ "$(pg data-1 "select count(*) from pg_stat_replication where state='streaming' and application_name='pg_receivewal'")" = 1 ]; }
try 60 "ops receives WAL" wal_ready
migrated() { [ "$(pg data-1 "select version_num from alembic_version")" = 0002 ]; }
try 90 "migration done" migrated
eq "slots" "$(pg data-1 "select string_agg(slot_name,',' order by slot_name) from pg_replication_slots where active")" "ops_wal,standby_data_2"
pg data-1 "create table t_wal (a int); drop table t_wal"; sleep 12
eq "WAL receiver flushes promptly" "$(pg data-1 "select pg_wal_lsn_diff(pg_current_wal_lsn(), flush_lsn) < 8192 from pg_stat_replication where application_name='pg_receivewal'")" t
eq "slot limit" "$(pg data-1 "show max_slot_wal_keep_size")" "1GB"
eq "app has no DDL" "$(pg data-1 "select has_schema_privilege('payuse_app','public','CREATE')")" "f"
eq "app is superuser or replication" "$(pg data-1 "select rolsuper or rolreplication from pg_roles where rolname='payuse_app'")" "f"
d exec pd-web-1-api-1 env | grep -qE 'OWNER|REPL' && bad "web has owner/repl password" || ok "web has no owner/repl password"
api_ready() { d run --rm --network "$net" payuse-template-test curl -skf --max-time 3 https://192.168.10.11/readyz; }
try 120 "HAProxy serves readyz" api_ready
assign() { d run --rm --network "$net" payuse-template-test curl -sf --max-time 3 "http://192.168.10.31:9333/dir/assign?replication=001" | grep -q '"fid"'; }
try 90 "storage ready" assign

echo "== smoke through HAProxy"
smoke || bad "smoke web-1"
SMOKE_IP=192.168.10.12 smoke >"$out/s2.log" || { bad "smoke web-2"; cat "$out/s2.log"; }
smoke put /state/f.json || bad "put"
eq "replicas" "$(pg data-1 "select count(*) from files where state='ready'")" "3"
copies() { d run --rm --network "$net" payuse-template-test curl -s "http://192.168.10.21:9333/dir/lookup?volumeId=$1" | grep -o '"publicUrl"' | wc -l; }
for v in $(pg data-1 "select distinct split_part(fid,',',1) from files where state='ready'"); do eq "volume $v copies" "$(copies "$v")" 2; done
d exec pd-web-1-nginx-1 sh -c 'grep -c "\"uri\":\"/s/-\"" /var/log/payuse/access.log' | grep -qv '^0$' && ok "access log masks tokens" || bad "access log"
d exec pd-web-1-nginx-1 grep -qE '/s/[A-Za-z0-9_-]{20,}' /var/log/payuse/access.log && bad "token in access log" || ok "no token in nginx log"
docker logs payuse-d-ha-web-1 2>&1 | grep -qE '/s/[A-Za-z0-9_-]{20,}' && bad "token in HAProxy output" || ok "no token in HAProxy output"
metered() { [ "$(pg data-1 "select count(*) from usage_download where bytes > 0")" -ge 20 ]; }
try 90 "both collectors metered downloads" metered
if [ "${RELAY:-0}" = 1 ]; then
  nodes_ok() { [ "$(pg data-1 "select string_agg(node, ',' order by node) from meter_positions where log_id='heartbeat'")" = "ops-web-1,ops-web-2,web-1,web-2" ]; }
  try 90 "collector nodes with ops relay" nodes_ok
  echo "== meter relay: web 로그가 사라져도 ops에서 계량 (S1 개선)"
  dc web-1 stop meter >/dev/null 2>&1; dc web-2 stop meter >/dev/null 2>&1
  before="$(pg data-1 "select count(*) from usage_download")"
  smoke get /state/f.json >/dev/null || bad "relay downloads" # 공유 링크 다운로드 6회
  for n in web-1 web-2; do d exec "pd-$n-nginx-1" sh -c ': >/var/log/payuse/access.log'; done # web 재생성으로 로그가 사라진 상황
  relayed() { [ "$(pg data-1 "select count(*) from usage_download")" -ge $((before + 6)) ]; }
  try 150 "downloads metered through ops relay after web logs were lost" relayed || { pg data-1 "select count(*) from usage_download"; docker logs --tail 10 pd-ops-relay-1; }
  eq "no double billing" "$(pg data-1 "select count(*) - count(distinct request_id) from usage_download")" 0
  dc web-1 start meter >/dev/null 2>&1; dc web-2 start meter >/dev/null 2>&1
else
  eq "collector nodes" "$(pg data-1 "select string_agg(node, ',' order by node) from meter_positions where log_id='heartbeat'")" "web-1,web-2"
fi
d run --rm --network container:payuse-d-ops payuse-template-test curl -sf --max-time 3 http://192.168.10.11:9102/metrics | grep -q payuse_meter_last_success && ok "meter metrics from ops" || bad "meter metrics"
echo "== monitoring"
prom() { d exec pd-ops-prometheus-1 wget -qO- "http://127.0.0.1:9090/api/v1/query?query=$1"; }
has() { prom "$1" | grep -q "\"value\":\[[0-9.]*,\"$2\"\]"; }
try 60 "probe through HTTPS path" has 'probe_success' 0 # 시험망에는 VIP가 없어 연결 실패가 0으로 기록돼야 한다
try 60 "db metrics" has payuse_db_primaries 1
try 60 "replica metric" has payuse_db_replicas 1
try 60 "volume server metric" has payuse_volume_servers 2
try 60 "wal receiver metric" has payuse_db_wal_receivers 1
meters=2; [ "${RELAY:-0}" = 1 ] && meters=4 # 중계를 켜면 ops의 수집기 2개가 더 있다
prom 'count(payuse_meter_age_seconds)' | grep -q ",\"$meters\"" && ok "meter age for all $meters collectors" || bad "meter age"
try 90 "app metrics scraped" has 'sum(up{job="app"})' 2
d exec pd-ops-prometheus-1 wget -qO- http://127.0.0.1:9090/api/v1/label/__name__/values | grep -q payuse_list_seconds_bucket && ok "latency histogram" || bad "latency histogram"
d exec pd-ops-prometheus-1 wget -qO- http://127.0.0.1:9090/api/v1/labels | grep -qi '"link' && bad "link label exists" || ok "no link label"
graf() { d exec pd-ops-grafana-1 wget -qO- "http://127.0.0.1:3000$1" 2>/dev/null; }
gdash() { graf /api/dashboards/uid/payuse | grep -q 'PayUse Cloud'; }
try 90 "grafana dashboard provisioned" gdash
graf '/api/datasources/proxy/uid/prometheus/api/v1/query?query=payuse_db_primaries' | grep -q '"1"' && ok "grafana reads prometheus" || bad "grafana datasource"
graf /api/admin/settings | grep -q . && bad "grafana admin open" || ok "grafana admin closed to anonymous"
d run --rm --network "$net" payuse-template-test bash -c 'for p in 3000 9090 9103 9115; do nc -z -w 2 192.168.10.31 $p && echo open $p; done; true' | grep -q open && bad "monitoring port open on network" || ok "monitoring ports are local only"
echo "== log rotation signal"
d exec pd-web-1-nginx-1 sh -c 'mv /var/log/payuse/access.log /var/log/payuse/access.log.1'
dc web-1 kill -s USR1 nginx >/dev/null 2>&1; sleep 1; api_ready >/dev/null; SMOKE_IP=192.168.10.11 smoke get /state/f.json >/dev/null
d exec pd-web-1-nginx-1 sh -c 'test -s /var/log/payuse/access.log' && ok "nginx reopened log" || bad "nginx did not reopen log"

# 많이 겹치면 시험하는 PC의 Docker가 멈춘다(메모리 8 GB에서 실제로 발생). 부하 시험은 클라우드에서 한다.
echo "== ${BIG:-2} parallel 100 MB uploads"
smoke big "${BIG:-2}" || bad "big uploads"
for c in pd-data-1-volume-1 pd-data-2-volume-1 pd-web-1-api-1 pd-web-2-api-1; do
  eq "$c restarts" "$(docker inspect -f '{{.RestartCount}} {{.State.OOMKilled}}' "$c")" "0 false"
  echo "$c VmHWM MiB $(d exec "$c" sh -c 'cat /proc/[0-9]*/status' 2>/dev/null | awk '/VmHWM/{if($2>m)m=$2}END{print int(m/1024)}')"
done

echo "== backends removed and restored"
d stop -t 1 pd-web-2-api-1 >/dev/null; sleep 7
smoke get /state/f.json || bad "web-2 API down"
d start pd-web-2-api-1 >/dev/null
d stop -t 1 pd-web-1-nginx-1 >/dev/null; sleep 7
smoke get /state/f.json || bad "web-1 nginx down (VIP side)"
d start pd-web-1-nginx-1 >/dev/null; sleep 8

echo "== one volume server down"
d stop -t 2 pd-data-2-volume-1 >/dev/null; sleep 12
smoke get /state/f.json || bad "read with one volume"
echo "upload while one volume is down: $(smoke write)"
fire() { prom 'ALERTS%7Balertstate%3D%22firing%22%7D' | grep -q "\"alertname\":\"$1\""; }
try 120 "VolumeServers alert fires" fire VolumeServers
d start pd-data-2-volume-1 >/dev/null
w201() { [ "$(smoke write)" = "write 201" ]; }
try 60 "upload works again" w201

echo "== replica lost, fix.replication"
vol="$(pg data-1 "select split_part(fid,',',1) from files where state='ready' order by seq limit 1")"
shell() { printf '%s\n' "$@" | docker exec -i pd-ops-master-1 weed shell -master=192.168.10.21:9333,192.168.10.22:9333,192.168.10.31:9333 2>&1; }
shell lock "volume.delete -node=192.168.10.22:8080 -volumeId=$vol" unlock >"$out/del.log"; sleep 8
eq "copies after loss" "$(copies "$vol")" 1
shell lock "volume.fix.replication -apply" unlock >"$out/fix.log"
two() { [ "$(copies "$vol")" = 2 ]; }
try 60 "fix.replication restored 2 copies" two || tail -5 "$out/fix.log"

echo "== base backup and restart safety"
dc ops run --rm -T base 2>&1 | grep -E 'base backup|FAILED|error' || true
[ -n "$(d exec pd-ops-wal-1 cat /backup/status/base_ok 2>/dev/null)" ] && ok "base backup stored" || bad "base backup"
before="$(pg data-1 "select system_identifier from pg_control_system()")"
for n in data-1 data-2; do dc "$n" restart pg >/dev/null 2>&1; done
try 60 "both restart" standby_ready
eq "same database after restart" "$(pg data-1 "select system_identifier from pg_control_system()")" "$before"

echo "== point-in-time recovery"
pg data-1 "insert into teams (name) values ('pitr-keep')"
sleep 2; target="$(pg data-1 "select clock_timestamp()")"; sleep 2
pg data-1 "delete from audit_log; update teams set name='damaged'"
pg data-1 "select pg_switch_wal()" >/dev/null; sleep 4
base="$(d exec pd-ops-wal-1 sh -c 'ls /backup/base | tail -n1')"
BASE="$base" TARGET="$target" dc ops run -d --name pd-pitr pitr >/dev/null 2>&1
pitr() { d exec -u postgres pd-pitr psql -d payuse -Atqc "$*"; }
paused() { [ "$(pitr "select pg_get_wal_replay_pause_state()")" = paused ]; }
try 60 "recovery reached target" paused || docker logs --tail 15 pd-pitr
eq "row kept" "$(pitr "select count(*) from teams where name='pitr-keep'")" 1
eq "damage not replayed" "$(pitr "select count(*) from teams where name='damaged'")" 0
eq "audit rows restored" "$([ "$(pitr "select count(*) from audit_log")" -gt 0 ] && echo yes)" yes
# docs/runbooks/pitr.md의 되살리기: 표를 지운 뒤 복구 인스턴스에서 가져온다
pg data-1 "drop table rates"
d exec -u postgres pd-pitr pg_dump -d payuse -t rates | d exec -i -u postgres pd-data-1-pg-1 psql -d payuse -q -v ON_ERROR_STOP=1 --single-transaction >/dev/null || bad "restore table"
eq "table restored with grants" "$(pg data-1 "select count(*), has_table_privilege('payuse_app','rates','SELECT'), has_table_privilege('payuse_app','rates','DELETE') from rates")" "1|t|f"
docker rm -fv pd-pitr >/dev/null
BASE="$base" TARGET="2099-01-01 00:00:00+00" dc ops run --name pd-pitr -T pitr >"$out/pitr2.log" 2>&1
grep -q "before configured recovery target" "$out/pitr2.log" && ok "missing target fails loudly" || { bad "future target"; tail -5 "$out/pitr2.log"; }
docker rm -fv pd-pitr >/dev/null 2>&1

echo "== primary lost, manual promotion"
d kill pd-data-1-pg-1 >/dev/null
sleep 4
smoke get /state/f.json || bad "read without primary"
echo "upload without primary: $(smoke write)"
d exec -u postgres pd-data-2-pg-1 /usr/lib/postgresql/16/bin/pg_ctl promote -D /var/lib/postgresql/data/main >/dev/null || bad "promote"
try 30 "upload after promotion" w201
wal2() { [ "$(pg data-2 "select count(*) from pg_stat_replication where application_name='pg_receivewal' and state='streaming'")" = 1 ]; }
try 60 "WAL receiver follows new primary" wal2 || docker logs --tail 8 pd-ops-wal-1

try 120 "PrimaryCount alert fired during outage or cleared" has payuse_db_primaries 1
echo "== old primary comes back"
d start pd-data-1-pg-1 >/dev/null
fenced() { d exec pd-data-1-pg-1 grep -q fenced /var/lib/postgresql/data/status; }
try 30 "old primary is fenced" fenced
d exec pd-data-1-pg-1 pg_isready -q -h 127.0.0.1 && bad "two primaries" || ok "old primary does not accept connections"
echo "== rejoin as standby (runbook)"
dc data-1 stop pg >/dev/null 2>&1
dc data-1 run --rm -T --no-deps --entrypoint bash pg -c 'mv /var/lib/postgresql/data/main /var/lib/postgresql/data/old-primary' >/dev/null 2>&1 || bad "move old data"
dc data-1 up -d pg >/dev/null 2>&1
rejoined() { [ "$(pg data-2 "select count(*) from pg_stat_replication where state='streaming' and application_name<>'pg_receivewal'")" = 1 ] && [ "$(pg data-1 "select pg_is_in_recovery()")" = t ]; }
try 90 "data-1 rejoined as standby" rejoined
[ "$(pg data-1 "select count(*) from users")" = "$(pg data-2 "select count(*) from users")" ] && ok "data matches" || bad "data differs"
d exec pd-data-1-pg-1 test -d /var/lib/postgresql/data/old-primary && ok "old data kept" || bad "old data lost"
dc ops run --rm -T base 2>&1 | grep -E 'base backup|FAILED|error' || bad "base after promotion"

echo "== data-1 rebuilt from empty disk"
dc data-1 rm -sfv pg migrate >/dev/null 2>&1; docker volume rm pd-data-1_pg >/dev/null || bad "volume rm"
dc data-1 up -d >/dev/null 2>&1
try 90 "empty data-1 clones instead of initializing" rejoined
echo "== data-1 empty while only a standby is reachable"
dc data-2 stop pg >/dev/null 2>&1
d exec -u postgres pd-data-1-pg-1 true
d run --rm -v pd-data-2_pg:/v postgres:16.16-bookworm touch /v/main/standby.signal
dc data-1 rm -sfv pg migrate >/dev/null 2>&1; docker volume rm pd-data-1_pg >/dev/null
dc data-2 up -d pg >/dev/null 2>&1; try 30 "data-2 as standby" pg data-2 "select 1"
dc data-1 up -d pg >/dev/null 2>&1
refused() { d exec pd-data-1-pg-1 grep -q refused-peer-has-data /var/lib/postgresql/data/status; }
try 30 "refuses to initialize when peer has data" refused
d exec pd-data-1-pg-1 test -e /var/lib/postgresql/data/main && bad "initialized anyway" || ok "nothing initialized"

echo "== WAL size limit"
d exec -u postgres pd-ops-wal-1 bash -c 'cd /backup/wal && for i in 1 2 3; do head -c 16777216 /dev/zero >00000001000000000000000$i; done'
WAL_LIMIT_MB=32 dc ops up -d --force-recreate wal >/dev/null 2>&1; sleep 6
[ "$(d exec pd-ops-wal-1 sh -c 'ls /backup/wal | grep -cE "^[0-9A-F]{24}$"')" = 2 ] && ok "pruned under limit" || bad "limit not enforced"
d exec pd-ops-wal-1 test -s /backup/status/wal_pruned && ok "prune marker left" || bad "no prune marker"

echo "== memory (VmHWM MiB)"
for c in pd-data-1-volume-1 pd-data-2-volume-1 pd-data-1-master-1 pd-ops-master-1; do
  echo "$c $(d exec "$c" sh -c 'cat /proc/[0-9]*/status' 2>/dev/null | awk '/VmHWM/{if($2>m)m=$2}END{print int(m/1024)}')"
done
[ "$fail" = 0 ] && echo "ALL DEPLOY TESTS PASSED" || echo "SOME DEPLOY TESTS FAILED"
exit "$fail"
