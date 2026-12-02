#!/usr/bin/env bash
# W6 전체 시험. Git Bash: bash tests/local/run.sh
# KEEP=1이면 끝난 뒤 컨테이너를 남긴다.
set -uo pipefail
export MSYS_NO_PATHCONV=1
cd "$(dirname "$0")"
host() { if command -v cygpath >/dev/null; then cygpath -m "$1"; else echo "$1"; fi; }
rnd() { python -c 'import secrets; print(secrets.token_hex(24))'; }
for v in PG_SUPER_PASSWORD PG_OWNER_PASSWORD PG_APP_PASSWORD PG_REPL_PASSWORD PG_MONITOR_PASSWORD JWT_SECRET INTERNAL_KEY; do
  export "$v=$(rnd)"
done
state="$(mktemp -d)"
chmod 777 "$state"
export STATE_DIR="$(host "$state")"
dc() { docker compose -f compose.yml "$@"; }
cleanup() { docker rm -f payuse-local-watch >/dev/null 2>&1; [ "${KEEP:-0}" = 1 ] || dc --profile tests --profile meter down -v --remove-orphans >/dev/null 2>&1; }
trap cleanup EXIT
fail=0
token_scan() { # 설명
  dc logs --no-color >"$state/all.log" 2>&1
  dc exec -T nginx cat /var/log/payuse/access.log >>"$state/all.log" 2>/dev/null
  if [ -s "$state/tokens.txt" ] && ! grep -qFf "$state/tokens.txt" "$state/all.log" && ! dc exec -T nginx grep -rqaFf - /var/cache/nginx <"$state/tokens.txt"; then
    echo "ok: $1: $(wc -l <"$state/tokens.txt") tokens, 0 found in logs and cache"
  else
    echo "FAIL: $1: token found in logs or cache"; fail=1
  fi
}
watch_start() { # 이름, 초
  dc run -d -T --name payuse-local-watch tests python /tests/watch.py "$1" "$2" >/dev/null 2>&1
  sleep 6
}
watch_end() {
  [ "$(docker wait payuse-local-watch)" = 0 ] || { echo "FAIL: watch"; docker logs payuse-local-watch 2>&1 | tail -5; fail=1; }
  docker logs payuse-local-watch 2>&1 | tail -1
  docker rm payuse-local-watch >/dev/null
}
phase() { # 표식, 설명
  echo "== $2"
  dc run --rm -T tests pytest -p no:cacheprovider -q -m "$1" || fail=1
}
start() { dc up -d --wait --wait-timeout 240 "$@" || { dc ps -a; dc logs --tail 40 migrate api1 pg2 nginx; exit 1; }; }

dc --profile tests --profile meter down -v --remove-orphans >/dev/null 2>&1
dc --profile tests build -q || exit 1
start api1 api2 nginx

echo "== 저장소 준비 대기"
for i in $(seq 1 60); do
  dc exec -T api1 python -c "
import json,urllib.request as u
b=json.load(u.urlopen('http://m1:9333/dir/assign?replication=001',timeout=3))
assert b.get('fid'), b" >/dev/null 2>&1 && break
  [ "$i" = 60 ] && { echo "FAIL: storage not ready"; dc logs --tail 20 m1 v1; exit 1; }
  sleep 2
done

phase base "평상시"
echo "== 체크섬 불일치"
dc run --rm -T --no-deps -v "$(host "$PWD/../app"):/t:ro" -e PYTHONPATH=/srv api1 python /t/inproc_checksum.py || fail=1
echo "== 저장 위치 재시도"
dc run --rm -T --no-deps -v "$(host "$PWD/../app"):/t:ro" -e PYTHONPATH=/srv api1 python /t/inproc_assign.py || fail=1
echo "== web 사이 시계 차이"
dc run --rm -T --no-deps -v "$(host "$PWD/../app"):/t:ro" -e PYTHONPATH=/srv api1 python /t/inproc_clock.py || fail=1
echo "== 정리 작업"
dc run --rm -T --no-deps api1 python -m payuse.jobs cleanup || fail=1
echo "== 프로세스 최대 메모리 VmHWM (MiB)"
for s in api1 api2 v1 v2; do
  echo "$s $(dc exec -T "$s" grep VmHWM /proc/1/status | awk '{print int($2/1024)}')"
done
echo "== 토큰이 로그와 캐시에 남는지"
token_scan "평상시"
grep -q '"uri":"/s/-"' "$state/all.log" && grep -q '"cache":"HIT"' "$state/all.log" || { echo "FAIL: access log format"; fail=1; }

echo "== 계량 수집기 2개"
dc --profile meter up -d meter1 meter2 >/dev/null 2>&1 || fail=1
phase meter "계량 (수집기 2개가 같은 로그를 읽음)"
echo "== 로그 순환, 수집기 강제 종료, 읽은 위치 유실 뒤에도 합계가 같은지"
total() { dc exec -T pg1 psql -U postgres -d payuse -Atqc "select count(*), sum(bytes) from usage_download"; }
sleep 5; a="$(total)"
dc exec -T nginx sh -c 'mv /var/log/payuse/access.log /var/log/payuse/access.log.1'
dc kill -s USR1 nginx >/dev/null 2>&1
dc --profile meter kill meter1 meter2 >/dev/null 2>&1
dc exec -T pg1 psql -U postgres -d payuse -qc "delete from meter_positions"
dc --profile meter up -d meter1 meter2 >/dev/null 2>&1; sleep 10
b="$(total)"
[ "$a" = "$b" ] && echo "ok: totals unchanged $b" || { echo "FAIL: totals $a -> $b"; fail=1; }

echo "== volume 서버 1대 정지"; dc stop -t 2 v2 >/dev/null 2>&1
phase volume_down "volume 1대 정지 상태"
dc start v2 >/dev/null 2>&1
phase volume_up "volume 다시 시작"

echo "== Primary가 멈추고 돌아오는 순간을 포함해 요청 (일시 정지)"
watch_start pause_resume 34
dc pause pg1 >/dev/null 2>&1; sleep 15; dc unpause pg1 >/dev/null 2>&1
watch_end
echo "== Primary 응답 없음 (일시 정지)"; dc pause pg1 >/dev/null 2>&1
phase paused "Primary가 응답하지 않는 상태"
dc unpause pg1 >/dev/null 2>&1
phase resumed "Primary가 다시 응답"
echo "== Primary 강제 종료 순간을 포함해 요청"
watch_start kill 22
dc kill pg1 >/dev/null 2>&1
watch_end
phase primary_down "Primary가 멈춘 상태"
echo "== 승격 순간을 포함해 요청"
watch_start promote 16
dc exec -T pg2 /usr/lib/postgresql/16/bin/pg_ctl promote -D /var/lib/postgresql/data >/dev/null || fail=1
watch_end
phase promoted "Standby 승격 후"

token_scan "장애 시험 후"
echo "== 공유 속도 제한과 기본 만료를 켬"
export SHARE_LIMIT=1 LINK_DEFAULT_DAYS=7
dc up -d --no-deps --force-recreate --wait api1 api2 nginx >/dev/null 2>&1 || fail=1
phase share_limit "S4 개선 설정"

token_scan "S4 개선 설정 후"
echo "== 관찰한 값"; cat "$state/observed.json"
echo
dc logs --no-color api1 api2 2>&1 | grep -E "ERROR|Traceback" | sort | uniq -c | head
[ "$fail" = 0 ] && echo "ALL PHASES PASSED" || echo "SOME PHASES FAILED"
exit "$fail"
