#!/usr/bin/env bash
# VM을 정지하지 않는 시험을 차례로 실행한다: T8 → T7 → T1 → T1 PC 비교 → T2 → T3. 하나라도 멈추면 거기서 끝난다.
# 사용자가 실행: bash tests/measure/all_load.sh [시작할 시험]   예: bash tests/measure/all_load.sh t2
set -euo pipefail
cd "$(dirname "$0")/../.."
from="${1:-t8}"
echo "web-2 컨테이너와 web 두 대의 nginx를 잠시 멈추거나 다시 만들고, 2 GB를 올렸다가 완전히 지웁니다."
echo "휴지통의 시험 파일도 완전히 지워지고 되돌릴 수 없습니다. 시험 데이터만 있을 때 실행하세요."
# ASSUME_YES=1은 사용자가 위 내용을 알고 명령에 직접 붙일 때만 쓴다(배포와 이어서 실행).
a=YES
[ "${ASSUME_YES:-0}" = 1 ] || read -rp "계속하려면 YES 를 입력: " a
[ "$a" = YES ] || { echo "STOP: cancelled"; exit 1; }
export ASSUME_YES=1
on=0
for t in t8 t7 t1 t1-pc t2 t3; do
  [ "$t" = "$from" ] && on=1
  [ "$on" = 1 ] || continue
  echo "######## $t $(date '+%F %T')"
  case "$t" in
    t1-pc) bash tests/measure/t1.sh pc ;;
    *) bash "tests/measure/$t.sh" ;;
  esac || { echo "STOP: $t. 고치거나 다시 실행하지 말고 앞의 20줄을 전달하세요."; exit 1; }
done
[ "$on" = 1 ] || { echo "STOP: unknown test $from"; exit 1; }
python tests/measure/report.py
python tests/measure/mask_check.py
echo "ALL LOAD TESTS DONE"
