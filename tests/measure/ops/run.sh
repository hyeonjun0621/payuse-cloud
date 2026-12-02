#!/usr/bin/env bash
# lib.sh의 rrun이 systemd 작업으로 부른다. 이름.sh를 실행하고 기록과 종료 코드를 남긴다.
bash "$1.sh" >"$1.log" 2>&1
echo $? >"$1.rc"
