#!/usr/bin/env bash
# 패키지 설치. 아웃바운드 규칙이 VM보다 늦게 적용될 수 있어 최대 약 10분 동안 다시 시도한다.
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
for attempt in $(seq 1 30); do
  opts=(-o DPkg::Lock::Timeout=60 -o Acquire::http::Timeout=20 -o Acquire::Retries=3)
  # 설치 도중에 끊으면 dpkg가 깨질 수 있으므로, 내려받기까지만 시간을 제한한다.
  if timeout 180 apt-get "${opts[@]}" update -q && timeout 400 apt-get "${opts[@]}" install -y -q --download-only "$@" && apt-get "${opts[@]}" install -y -q "$@"; then
    exit 0
  fi
  echo "package install retry $attempt"
  sleep 20
done
echo "package install failed"
exit 1
