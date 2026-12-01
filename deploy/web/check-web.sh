#!/usr/bin/env bash
# 이 서버의 HAProxy가 응답하는지 본다. 실패하면 keepalived가 VIP를 내려놓는다.
exec curl -skf -o /dev/null --max-time 1 https://127.0.0.1/lb-healthz
