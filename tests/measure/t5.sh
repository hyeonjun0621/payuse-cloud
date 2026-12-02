#!/usr/bin/env bash
# T5: 공유 링크 표를 지운 뒤 시점 복구로 되살린다. 사용자가 실행: bash tests/measure/t5.sh
# 1) 운영 DB를 건드리지 않고 복구용 인스턴스에서 먼저 확인 2) 훼손 3) 복구 4) 운영에 되살림
# RPO = 훼손 시각 - 마지막으로 복구된 쓰기, RTO = 훼손 시각부터 서비스 쓰기 성공까지 (설계서 10장). 모두 DB 시계로 잰다.
. "$(dirname "$0")/lib.sh"
pit() { o "sudo docker exec -u postgres payuse-pitr psql -d payuse -Atqc \"$1\""; }
trap 'o "touch $R/out/stop; sudo docker rm -fv payuse-pitr >/dev/null 2>&1" || true' EXIT
restore_to() { # 시각: 복구용 인스턴스를 그 시각까지 되돌린다
  local i
  o "sudo docker rm -fv payuse-pitr >/dev/null 2>&1 || true"
  o "cd /opt/payuse/src/deploy && sudo BASE='$B' TARGET='$1' bash dc.sh run -d --name payuse-pitr pitr >/dev/null 2>&1"
  for i in $(seq 1 180); do
    [ "$(pit "select pg_get_wal_replay_pause_state()" 2>/dev/null || true)" = paused ] && return 0
    sleep 1
  done
  o "sudo docker logs --tail 20 payuse-pitr" >"$RUN/pitr-failed.log" 2>&1 || true
  return 1
}

precheck 1000000
P="$(primary)"
SETTINGS="{\"case\":\"pitr\",\"damage\":\"drop table share_links\",\"write\":\"link create 1/s\",\"primary\":\"$P\"}"
begin T5 pitr
prep --files 5 --links 2
# 1초마다 서비스 쓰기(공유 링크 만들기)와 공유 다운로드를 이어 간다.
echo "python3 probe.py $BASE target.json out/probe.csv --cycle 'link share list' --rps 3 --seconds 3000 --stop-file out/stop" | rrun t5
mark base_start
v ops 'sudo bash /opt/payuse/src/deploy/dc.sh run --rm -T base' | tail -n 1 | tee "$RUN/base.txt"
B="$(o 'sudo docker exec payuse-ops-wal-1 sh -c "ls /backup/base | tail -n1"')"
[ -n "$B" ] || stop "no base backup"
mark base_done
sleep 30

say "1) 연습: 운영을 건드리지 않고 복구용 인스턴스에서 확인"
T0="$(pgq "$P" "select clock_timestamp()")"
sleep 10
mark rehearsal_start
restore_to "$T0" || stop "rehearsal failed (운영 DB는 그대로)"
mark rehearsal_paused
prod="$(pgq "$P" "select count(*) from share_links where created_at <= '$T0'")"
got="$(pit "select count(*) from share_links")"
echo "rehearsal target=$T0 production_rows=$prod recovered_rows=$got" | tee "$RUN/rehearsal.txt"
[ $((prod - got)) -ge 0 ] && [ $((prod - got)) -le 1 ] || stop "rehearsal rows differ (운영 DB는 그대로)"
o "sudo docker rm -fv payuse-pitr >/dev/null"

confirm "2) 운영 DB의 share_links 표를 지웁니다. 그동안 공유 링크가 오류가 되고, 이어서 복구합니다. 시험 데이터만 있을 때 실행하세요." DAMAGE
sleep 5
D="$(pgq "$P" "select clock_timestamp(); drop table share_links;" | head -n1)"
mark damaged
echo "damage=$D" | tee "$RUN/damage.txt"
[ -n "$D" ] || stop "damage time unknown. 전달하세요"

say "3) 훼손 직전으로 복구"
restore_to "$D" || stop "recovery failed. $RUN/pitr-failed.log 를 전달하세요(표가 아직 없음)"
mark recovered_instance
rows="$(pit "select count(*), max(created_at) from share_links")"
echo "recovered_rows_and_last=$rows" | tee -a "$RUN/damage.txt"

say "4) 운영에 되살림"
o 'sudo docker exec -u postgres payuse-pitr pg_dump -d payuse -t share_links' | vm "$P" 'sudo docker exec -i -u postgres payuse-data-pg-1 psql -d payuse -q -v ON_ERROR_STOP=1 --single-transaction' >"$RUN/restore.log" 2>&1 || stop "restore failed. $RUN/restore.log 를 전달하세요"
mark restored
W=""
for i in $(seq 1 120); do
  W="$(pgq "$P" "select min(created_at) from share_links where created_at > '$D'")"
  [ -n "$W" ] && break
  sleep 1
done
[ -n "$W" ] || stop "service write did not recover. 전달하세요"
mark write_ok
L="${rows#*|}"
pgq "$P" "select json_build_object('damage', timestamptz '$D', 'last_recovered_write', timestamptz '$L', 'first_write_after', timestamptz '$W', 'rpo_seconds', round(extract(epoch from timestamptz '$D' - timestamptz '$L')::numeric, 3), 'rto_seconds', round(extract(epoch from timestamptz '$W' - timestamptz '$D')::numeric, 3), 'recovered_rows', ${rows%%|*})" | tee "$RUN/result.json"
pgq "$P" "select 'grants', has_table_privilege('payuse_app','share_links','SELECT,INSERT,UPDATE,DELETE'), tableowner from pg_tables where tablename='share_links'" | tee "$RUN/grants.txt"
sleep 30
o "touch $R/out/stop"
rwait t5 120 || true
fetch probe.csv
python tests/cloud/smoke.py "$PUB" | tee "$RUN/smoke.txt" || say "smoke failed. 전달하세요"
finish
purge
echo "T5 DONE: $RUN"
