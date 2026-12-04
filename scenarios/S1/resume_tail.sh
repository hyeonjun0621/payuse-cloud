#!/usr/bin/env bash
# s1.sh가 계량 확인(meter_check)에서 멈췄을 때 남은 마무리만 한다 (ai-log 54). 사용자가 실행:
#   RUN=evidence/S1/<폴더> START=<begin 시각 epoch> PHASE=before bash scenarios/S1/resume_tail.sh
: "${RUN:?}" "${START:?}" "${PHASE:?}"
R_RUN="$RUN" R_START="$START" R_PHASE="$PHASE"
. "$(dirname "$0")/../../tests/measure/lib.sh" # RUN, START를 비우므로 뒤에서 되돌린다
RUN="$R_RUN" START="$R_START" PHASE="$R_PHASE"
CYCLE="ready list share link upload"
SETTINGS="{\"scenario\":\"S1\",\"phase\":\"$PHASE\",\"rps\":5,\"cycle\":\"$CYCLE\",\"timeout_seconds\":5,\"stop\":\"console force stop\",\"primary_before\":\"data-1\",\"nodes\":\"$NODES\",\"resumed\":\"meter_check\"}"
push
o "cd $R && python3 meter_check.py $BASE target.json out/probe.csv" | tee "$RUN/meter.txt"
mark meter_checked
o "curl -sf -m 10 http://$MASTER/dir/status" >"$RUN/dir-status.txt" || true
finish
s="$(date -u -d "@$((START - 60))" +%Y-%m-%dT%H:%M:%SZ)" e="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
bash scenarios/S1/collect_logs.sh "$RUN" "$s" "$e" || say "log collection failed"
purge
bash tests/cloud/health.sh | tee "$RUN/health.txt" || say "health failed. 전달하세요"
echo "S1 RESUME DONE: $RUN"
