#!/usr/bin/env bash
# 5대의 설치, 컨테이너, DB 복제, 파일 2중 저장을 확인한다. 공용 IP와 시크릿은 출력하지 않는다.
# Git Bash: bash tests/cloud/health.sh
cd "$(dirname "$0")/../.." || exit 1
. tests/cloud/env.sh
fail=0
ok() { echo "ok   $*"; }
bad() { echo "FAIL $*"; fail=1; }
declare -A WANT=([web-1]=4 [web-2]=4 [data-1]=4 [data-2]=4 [data-3]=2 [ops]=7)
nodes="ops data-1 data-2 web-1 web-2"
# S1 개선 뒤: data-3(volume, node exporter), ops 계량 중계(relay와 수집기 2개)
if terraform -chdir=terraform output -json private_ips 2>/dev/null | grep -q '"data-3"'; then nodes="$nodes data-3"; fi
if [ "$(ops 'grep -c relay /etc/payuse/node.env' </dev/null 2>/dev/null | tr -d '\r')" = 1 ]; then WANT[ops]=10; fi
for n in $nodes; do
  # 설치가 끝날 때까지 30초마다 짧게 확인한다. 오래 조용히 기다리는 연결을 만들지 않는다.
  st=""
  for i in $(seq 1 "${WAIT_TRIES:-60}"); do
    st="$(vm "$n" 'ls /var/lib/payuse | tr "\n" " "; cut -c1-20 /var/lib/payuse/version 2>/dev/null' 2>/dev/null </dev/null | tr '\n' ' ')"
    case "$st" in *failed* | *ready*) break ;; esac
    echo "     $(date +%T) $n: ${st:-no answer yet}" >&2
    sleep 30
  done
  case "$st" in *failed* | "") bad "$n setup: ${st:-no answer}" ;; *ready*) ok "$n setup: $st" ;; *) bad "$n setup not finished: $st" ;; esac
  run="$(vm "$n" 'sudo docker ps --format "{{.Names}} {{.Status}}"' 2>/dev/null)"
  cnt="$(echo "$run" | grep -c ' Up ')"
  # 다시 시작되는 컨테이너는 Up으로 보이지 않는다.
  [ "$cnt" -ge "${WANT[$n]}" ] && ok "$n containers: $cnt" || bad "$n containers: $cnt/${WANT[$n]}: $(echo "$run" | tr '\n' ';')"
done
for n in web-1 web-2; do
  a="$(vm "$n" 'systemctl is-active haproxy keepalived | tr "\n" " "; ip -4 addr show | grep -c "192.168.10.10/"')"
  echo "     $n haproxy keepalived vip: $(echo "$a" | tr '\n' ' ')"
done
p=""
for n in data-1 data-2; do
  r="$(pgq "$n" 'select pg_is_in_recovery()' 2>/dev/null)"
  echo "     $n in_recovery=$r"
  [ "$r" = f ] && p="$p $n"
done
[ "$(echo "$p" | wc -w)" = 1 ] && ok "one primary:$p" || bad "primaries:$p"
p="$(echo "$p" | awk '{print $1}')"
rep="$(pgq "$p" "select application_name || ' ' || state || ' lag_bytes=' || pg_wal_lsn_diff(pg_current_wal_lsn(), flush_lsn) || ' lag=' || coalesce(flush_lag::text,'0') from pg_stat_replication order by 1")"
echo "$rep" | sed 's/^/     /'
[ "$(echo "$rep" | grep -c streaming)" = 2 ] && ok "standby and WAL receiver streaming" || bad "replication"
[ "$(pgq "$p" "select count(*) from pg_replication_slots where wal_status in ('lost','unreserved')")" = 0 ] && ok "slots healthy" || bad "slots"
[ "$(pgq "$p" 'select version_num from alembic_version')" = 0002 ] && ok "schema 0002" || bad "schema"
vols="$(pgq "$p" "select distinct split_part(fid,',',1) from files where state='ready'")"
one=0
for v in $vols; do
  c="$(vm ops "curl -s 'http://192.168.10.31:9333/dir/lookup?volumeId=$v'" | grep -o '"publicUrl"' | wc -l)"
  echo "     volume $v copies=$c"
  [ "$c" -ge 2 ] || one=1
done
if [ -z "$vols" ]; then echo "     no files yet (run smoke.py first)"; elif [ "$one" = 0 ]; then ok "every volume has 2 copies"; else bad "volume with 1 copy"; fi
curl -skf --max-time 5 -o /dev/null "https://$PUB/readyz" && ok "readyz from outside" || bad "readyz from outside"
[ "$fail" = 0 ] && echo "HEALTH OK" || echo "HEALTH FAILED"
exit "$fail"
