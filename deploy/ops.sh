#!/usr/bin/env bash
# ops: Prometheus 설정 만들기(render)와 매일 03:00(Asia/Seoul) basebackup 타이머(timer). 다시 실행해도 안전하다.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
etc="${PAYUSE_ETC:-/etc/payuse}"

if [ "$1" = render ]; then
  . "$etc/node.env"
  set -- $DATA_IPS
  sed -e "s/@VIP@/$VIP/g" -e "s/@WEB_1_IP@/$WEB_1_IP/g" -e "s/@WEB_2_IP@/$WEB_2_IP/g" -e "s/@DATA_1_IP@/$1/g" -e "s/@DATA_2_IP@/$2/g" -e "s/@OPS_IP@/$OPS_IP/g" \
    "$here/monitor/prometheus.yml.template" >"$etc/prometheus.yml"
  chmod 0644 "$etc/prometheus.yml"
  exit 0
fi

cat >/etc/systemd/system/payuse-base.service <<'UNIT'
[Unit]
Description=PayUse base backup
After=docker.service
Requires=docker.service

[Service]
Type=oneshot
ExecStart=/usr/bin/bash /opt/payuse/src/deploy/dc.sh run --rm -T base
UNIT
cat >/etc/systemd/system/payuse-base.timer <<'UNIT'
[Unit]
Description=PayUse base backup daily

[Timer]
OnCalendar=*-*-* 03:00:00 Asia/Seoul
Persistent=true

[Install]
WantedBy=timers.target
UNIT
if [ -d /run/systemd/system ]; then
  systemctl daemon-reload
  systemctl enable --now payuse-base.timer
fi
