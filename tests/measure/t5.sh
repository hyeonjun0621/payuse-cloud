#!/usr/bin/env bash
# T5: 공유 링크 표를 지운 뒤 시점 복구로 되살린다. 사용자가 실행: bash tests/measure/t5.sh
# 1) 운영 DB를 건드리지 않고 복구용 인스턴스에서 먼저 확인 2) 훼손 3) 복구 4) 운영에 되살림
# RPO = 훼손 시각 - 마지막으로 복구된 쓰기, RTO = 훼손 시각부터 서비스 쓰기 성공까지 (설계서 10장). 모두 DB 시계로 잰다.
. "$(dirname "$0")/lib.sh"
# 원격 명령이 응답 없이 걸려도 끝없이 기다리지 않도록 시간 제한을 둔다(클라우드 T5 1차에서 멈춤).
pit() { o "sudo timeout 60 docker exec -u postgres payuse-pitr psql -d payuse -Atqc \"$1\""; }
trap 'o "touch $R/out/stop; sudo docker rm -fv payuse-pitr >/dev/null 2>&1" || true' EXIT
# 목표 시각보다 먼저 시작한 base 백업 중 가장 늦은 것. 매일 03:00 백업이 훼손 뒤에 생기면 그것을 고르면 안 된다(클라우드 T5에서 확인).
base_before() { # 시각
  local t
  t="$(date -u -d "$1" +%Y%m%dT%H%M%SZ)" || return 1
  o 'sudo docker exec payuse-ops-wal-1 sh -c "ls /backup/base"' | tr -d '' | awk -v t="$t" '$0 < t' | tail -n1
}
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
# 훼손 시각에서 멈추면 DROP의 커밋 직전이라, 다시 실행된 DROP의 배타 잠금이 남아 표를 읽을 수 없다(클라우드 T5에서 확인).
# 네트워크 없는 복구용 인스턴스만 승격해 커밋되지 않은 DROP을 되돌리고 잠금을 푼다. 운영 DB와는 무관하다.
open_pit() {
  local i
  pit "select pg_wal_replay_resume()" >/dev/null || return 1
  for i in $(seq 1 60); do
    [ "$(pit "select pg_is_in_recovery()" 2>/dev/null || true)" = f ] && return 0
    sleep 1
  done
  o "sudo docker logs --tail 20 payuse-pitr" >"$RUN/pitr-failed.log" 2>&1 || true
  return 1
}

# 훼손 뒤 멈췄을 때 표를 되살리고 정리만 한다(측정값은 남기지 않음): REPAIR=evidence/T5/…-pitr bash tests/measure/t5.sh
# 복구용 인스턴스는 멈출 때 지워지므로 base 백업과 WAL로 다시 만든다. RPO·RTO는 깨끗한 새 실행으로 잰다.
if [ -n "${REPAIR:-}" ]; then
  RUN="$REPAIR"
  D="$(sed -n 's/^damage=//p' "$RUN/damage.txt" 2>/dev/null | head -n1)"
  [ -n "$D" ] || stop "no damage time in $RUN/damage.txt"
  P="$(primary)" || stop "no primary"
  o "touch $R/out/stop" || true
  if [ "$(pgq "$P" "select to_regclass('public.share_links') is null")" = t ]; then
    B="$(base_before "${REPAIR_TARGET:-$D}")"
    [ -n "$B" ] || stop "no base backup before the target"
    echo "repair_base=$B" | tee -a "$RUN/repair.txt"
    # REPAIR_TARGET: 훼손 전의 다른 시각. 그 시각에는 DROP이 아직 없어 승격하지 않고 멈춘 상태로 읽는다.
    if [ -n "${REPAIR_TARGET:-}" ]; then
      say "훼손 전 시각($REPAIR_TARGET)으로 복구용 인스턴스를 만듭니다(훼손 시각 $D)"
      echo "repair_target=$REPAIR_TARGET" | tee -a "$RUN/repair.txt"
      restore_to "$REPAIR_TARGET" || stop "recovery failed. $RUN/pitr-failed.log 를 전달하세요(표가 아직 없음)"
    else
      say "훼손 직전($D)으로 복구용 인스턴스를 다시 만듭니다"
      restore_to "$D" || stop "recovery failed. $RUN/pitr-failed.log 를 전달하세요(표가 아직 없음)"
      open_pit || stop "recovery instance did not open. $RUN/pitr-failed.log 를 전달하세요(표가 아직 없음)"
    fi
    rows="$(pit "select count(*), max(created_at) from share_links")" || stop "cannot read recovered table"
    echo "repair_recovered_rows_and_last=$rows" | tee -a "$RUN/repair.txt"
    o 'sudo timeout 300 docker exec -u postgres payuse-pitr pg_dump -d payuse -t share_links' | vm "$P" 'sudo timeout 300 docker exec -i -u postgres payuse-data-pg-1 psql -d payuse -q -v ON_ERROR_STOP=1 --single-transaction' >"$RUN/repair-restore.log" 2>&1 || stop "restore failed. $RUN/repair-restore.log 를 전달하세요"
  else
    say "share_links 표가 이미 있습니다. 되살리기는 건너뜁니다"
  fi
  pgq "$P" "select 'rows', count(*) from share_links" | tee -a "$RUN/repair.txt"
  pgq "$P" "select 'grants', has_table_privilege('payuse_app','share_links','SELECT,INSERT,UPDATE,DELETE'), tableowner from pg_tables where tablename='share_links'" | tee -a "$RUN/repair.txt"
  python tests/cloud/smoke.py "$PUB" | tee "$RUN/repair-smoke.txt" || stop "smoke failed. 전달하세요"
  purge
  mv "$RUN" "$RUN-stopped"
  echo "T5 REPAIRED: $RUN-stopped (측정값 아님). 이제 bash tests/measure/t5.sh 로 처음부터 다시 잽니다"
  exit 0
fi

precheck 1000000
P="$(primary)"
[ "$(pgq "$P" "select to_regclass('public.share_links') is not null")" = t ] || stop "share_links 표가 없습니다. 먼저 REPAIR=<멈춘 T5 폴더> bash tests/measure/t5.sh 로 되살리세요"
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
open_pit || stop "recovery instance did not open. $RUN/pitr-failed.log 를 전달하세요(표가 아직 없음)"
mark recovered_instance
rows="$(pit "select count(*), max(created_at) from share_links")" || stop "cannot read recovered table. 전달하세요(표가 아직 없음)"
echo "recovered_rows_and_last=$rows" | tee -a "$RUN/damage.txt"

say "4) 운영에 되살림"
o 'sudo timeout 300 docker exec -u postgres payuse-pitr pg_dump -d payuse -t share_links' | vm "$P" 'sudo timeout 300 docker exec -i -u postgres payuse-data-pg-1 psql -d payuse -q -v ON_ERROR_STOP=1 --single-transaction' >"$RUN/restore.log" 2>&1 || stop "restore failed. $RUN/restore.log 를 전달하세요"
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
