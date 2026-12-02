#!/usr/bin/env bash
# T2: 10 MB 업로드, 동시 20명, 총 200회(논리 2 GB). 끝나면 완전 삭제하고 저장소 공간 회수를 확인한다.
# 사용자가 실행: bash tests/measure/t2.sh. 휴지통 전체를 비우므로 시험 데이터만 있을 때 실행한다.
. "$(dirname "$0")/lib.sh"
NOTE="${NOTE:-baseline}" TOTAL="${TOTAL:-200}" USERS="${USERS:-20}" SIZE=10000000
precheck $((TOTAL * SIZE))
confirm "2 GB를 올렸다가 완전히 지웁니다. 휴지통의 다른 시험 파일도 함께 지워지고 되돌릴 수 없습니다." YES
SETTINGS="{\"case\":\"upload\",\"size\":$SIZE,\"total\":$TOTAL,\"concurrency\":$USERS,\"note\":\"$NOTE\"}"
begin T2 "$NOTE"
prep --files 1 --links 0
storage_point before
echo "python3 load.py $BASE target.json out/load.csv --mode upload --size $SIZE --total $TOTAL --concurrency $USERS" | rrun t2
rc=0
rwait t2 1800 || rc=1
fetch load.csv
storage_point uploaded
purge
sleep 30
storage_point purged
# 한 번에 다 줄지 않으면 다시 요청한다.
vacuum
sleep 30
storage_point vacuumed
finish
[ "$rc" = 0 ] && echo "T2 OK: $RUN" || echo "T2 STOPPED BY LIMIT: $RUN"
