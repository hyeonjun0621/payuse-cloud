#!/usr/bin/env bash
# 패키지 설치. 아웃바운드 규칙이 VM보다 늦게 적용될 수 있어 최대 약 10분 동안 다시 시도한다.
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
for attempt in $(seq 1 30); do
  if apt-get -o DPkg::Lock::Timeout=60 update -q && apt-get -o DPkg::Lock::Timeout=60 install -y -q "$@"; then
    exit 0
  fi
  echo "package install retry $attempt"
  sleep 20
done
echo "package install failed"
exit 1
