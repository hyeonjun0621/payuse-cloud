#!/usr/bin/env bash
# T7: 클라이언트 수신 바이트와 청구 바이트 비교. 사용자가 실행: bash tests/measure/t7.sh
. "$(dirname "$0")/lib.sh"
precheck 30000000
SETTINGS='{"case":"billing","sizes":[1000,100000,1000000,10000000],"aborted":"10 x 1 MB of 10 MB"}'
begin T7 bytes
echo "python3 count_bytes.py $BASE out/downloads.csv out/result.json" | rrun t7
rwait t7 1500 || stop "T7 failed. $RUN/t7.log 를 전달하세요"
fetch downloads.csv
fetch result.json
finish
v web-1 'sudo docker exec -e TRASH_DAYS=0 payuse-web-api-1 python -m payuse.jobs cleanup'
cat "$RUN/result.json"
echo
echo "T7 DONE: $RUN"
