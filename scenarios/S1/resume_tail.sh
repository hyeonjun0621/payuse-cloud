#!/usr/bin/env bash
# s1.sh가 계량 확인(meter_check)에서 멈췄을 때 남은 마무리만 한다 (ai-log 54, 55). 사용자가 실행:
#   RUN=evidence/S1/<폴더> START=<begin 시각 epoch> PHASE=before|after [CASE=web2] [FROM_DB=1] bash scenarios/S1/resume_tail.sh
# FROM_DB=1: 시험 계정 토큰(1시간)이 만료됐을 때 계량값을 Primary DB에서 /api/usage와 같은 계산식으로 구한다(읽기만 함).
: "${RUN:?}" "${START:?}" "${PHASE:?}"
R_RUN="$RUN" R_START="$START" R_PHASE="$PHASE"
. "$(dirname "$0")/../../tests/measure/lib.sh" # RUN, START를 비우므로 뒤에서 되돌린다
RUN="$R_RUN" START="$R_START" PHASE="$R_PHASE"
CYCLE="ready list share link upload"
if [ "${CASE:-}" = web2 ]; then
  SETTINGS="{\"scenario\":\"S1\",\"phase\":\"$PHASE\",\"case\":\"web-2 replace\",\"rps\":5,\"cycle\":\"$CYCLE\",\"nodes\":\"$NODES\",\"resumed\":\"meter_check\"}"
else
  SETTINGS="{\"scenario\":\"S1\",\"phase\":\"$PHASE\",\"rps\":5,\"cycle\":\"$CYCLE\",\"timeout_seconds\":5,\"stop\":\"console force stop\",\"primary_before\":\"data-1\",\"nodes\":\"$NODES\",\"resumed\":\"meter_check\"}"
fi
push
env=""
if [ "${FROM_DB:-}" = 1 ]; then
  fid="$(o "python3 -c 'import json; print(json.load(open(\"$R/target.json\"))[\"files\"][0][\"id\"])'")"
  [[ "$fid" =~ ^[0-9a-f-]+$ ]] || stop "bad file id"
  p="$(primary)"
  metered="$(pgq "$p" "WITH t AS (SELECT team_id FROM files WHERE id = '$fid'), m AS (SELECT date_trunc('month', now() AT TIME ZONE 'Asia/Seoul') AT TIME ZONE 'Asia/Seoul' AS s)
SELECT (SELECT coalesce(sum(u.bytes), 0) FROM usage_download u, t, m WHERE u.team_id = t.team_id AND u.at >= m.s)
     + (SELECT coalesce(sum(r.bytes), 0) FROM download_reservations r, t, m WHERE r.team_id = t.team_id AND r.created_at >= m.s
          AND NOT EXISTS (SELECT 1 FROM usage_download u WHERE u.request_id = r.request_id));" </dev/null | tr -d '\r')"
  [[ "$metered" =~ ^[0-9]+$ ]] || stop "bad metered value"
  echo "metered from DB ($p): $metered" | tee "$RUN/meter-from-db.txt"
  env="METERED=$metered "
fi
o "cd $R && ${env}python3 meter_check.py $BASE target.json out/probe.csv" | tee "$RUN/meter.txt"
mark meter_checked
o "curl -sf -m 10 http://$MASTER/dir/status" >"$RUN/dir-status.txt" || true
finish
s="$(date -u -d "@$((START - 60))" +%Y-%m-%dT%H:%M:%SZ)" e="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
bash scenarios/S1/collect_logs.sh "$RUN" "$s" "$e" || say "log collection failed"
purge
bash tests/cloud/health.sh | tee "$RUN/health.txt" || say "health failed. 전달하세요"
echo "S1 RESUME DONE: $RUN"
