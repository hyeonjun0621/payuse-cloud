#!/usr/bin/env bash
# T6: 5 RPS로 24시간. 사용자가 실행: bash tests/measure/t6.sh start | status | collect
# ops에서 돌므로 PC와 VPN을 꺼도 된다. 24시간 동안 배포, 다른 시험, VM 정지를 하지 않는다.
# 25번에 1번은 1 KB 업로드, 나머지는 목록과 공유 다운로드다. 링크 10개를 돌아가며 쓴다.
. "$(dirname "$0")/lib.sh"
SECONDS_TOTAL="${SECONDS_TOTAL:-86400}"
W="$R/t6"
CYCLE="list share list share list share list share list share list share list share list share list share list share list share list share upload"
STATE="${STATE:-$HOME/.payuse/t6-run}"
case "${1:-}" in
  start)
    precheck 50000000
    SETTINGS="{\"case\":\"slo\",\"rps\":5,\"seconds\":$SECONDS_TOTAL,\"cycle\":\"$CYCLE\",\"timeout_seconds\":5}"
    begin T6 slo
    prep --files 50 --links 10
    o "rm -rf $W; mkdir -m 700 $W; mv $R/target.json $W/; cp $R/*.py $W/"
    echo "cd $W && python3 probe.py $BASE target.json probe.csv --cycle '$CYCLE' --rps 5 --seconds $SECONDS_TOTAL" | rrun t6
    sleep 20
    o "tail -n 3 $W/probe.csv"
    printf 'RUN=%q\nSTART=%q\nSETTINGS=%q\n' "$RUN" "$START" "$SETTINGS" >"$STATE"
    cp "$RUN/facts-before.txt" "$STATE.facts"
    echo "T6 STARTED: $RUN. 약 $((SECONDS_TOTAL / 3600))시간 뒤 bash tests/measure/t6.sh collect"
    ;;
  status)
    o "systemctl is-active payuse-t6 || true; awk -F, 'NR>1{n++; f+=1-\$4} END{print \"requests=\" n \" failed=\" f}' $W/probe.csv; df -h --output=pcent / | tail -n1"
    ;;
  collect)
    . "$STATE"
    rc="$(o "cat $R/t6.rc 2>/dev/null || echo running")" || stop "cannot reach ops (VPN, ssh-agent)"
    [ "$rc" != running ] || stop "still running (bash tests/measure/t6.sh status)"
    mkdir -p "$RUN"
    o "gzip -nc $W/probe.csv" >"$RUN/probe.csv.gz"
    o "cat $R/t6.log" >"$RUN/t6.log"
    cp -n "$STATE.facts" "$RUN/facts-before.txt"
    push
    finish
    o "mv $W/target.json $R/target.json"
    purge
    echo "T6 DONE: $RUN"
    ;;
  *) stop "usage: t6.sh start|status|collect" ;;
esac
