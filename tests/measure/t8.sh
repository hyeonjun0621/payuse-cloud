#!/usr/bin/env bash
# T8: 평시 10분의 CPU·메모리·디스크. 피크는 T1·T2 실행 때 저장한 metrics.json.gz를 쓴다. 사용자가 실행: bash tests/measure/t8.sh
. "$(dirname "$0")/lib.sh"
precheck 0
SETTINGS='{"case":"idle","seconds":600}'
begin T8 idle
say "10분 동안 아무 요청도 보내지 않습니다(감시 요청만 있음)"
sleep 600
finish
echo "T8 DONE: $RUN"
