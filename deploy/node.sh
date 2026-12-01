#!/usr/bin/env bash
# 모든 VM: ufw 차단 건수를 1분마다 지표 파일로 낸다 [A7]. 다시 실행해도 안전하다.
# ufw 로그는 같은 종류를 분당 몇 건으로 줄여 남기므로 실제 차단 수보다 적을 수 있다.
set -euo pipefail
install -d -m 0755 /var/lib/payuse/textfile
cat >/usr/local/bin/payuse-ufw-count <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
n="$(journalctl -k -b --no-pager -q -g 'UFW BLOCK' -o cat | wc -l)"
t=/var/lib/payuse/textfile
printf '# TYPE payuse_ufw_block_total counter\npayuse_ufw_block_total %s\n' "$n" >"$t/.ufw.tmp"
chmod 0644 "$t/.ufw.tmp"
mv "$t/.ufw.tmp" "$t/ufw.prom"
EOF
chmod 0755 /usr/local/bin/payuse-ufw-count
printf '[Unit]\nDescription=PayUse ufw block count\n\n[Service]\nType=oneshot\nExecStart=/usr/local/bin/payuse-ufw-count\n' >/etc/systemd/system/payuse-ufw.service
printf '[Unit]\nDescription=PayUse ufw block count every minute\n\n[Timer]\nOnBootSec=1min\nOnUnitActiveSec=1min\nAccuracySec=5s\n\n[Install]\nWantedBy=timers.target\n' >/etc/systemd/system/payuse-ufw.timer
if [ -d /run/systemd/system ]; then
  systemctl daemon-reload
  systemctl enable --now payuse-ufw.timer
fi
