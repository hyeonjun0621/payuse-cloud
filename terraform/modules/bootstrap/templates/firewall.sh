#!/usr/bin/env bash
# ufw를 /etc/payuse/firewall.rules로 다시 설정한다. 여러 번 실행해도 결과가 같다.
set -euo pipefail

rules=/etc/payuse/firewall.rules
before=/etc/ufw/before.rules

# 첫 규칙이 SSH가 아니면 잠길 수 있으므로 아무것도 바꾸지 않고 멈춘다.
if [ "$(head -n1 "$rules" | cut -d' ' -f1)" != "22" ]; then
  echo "firewall.rules must start with an SSH rule" >&2
  exit 1
fi

ufw --force reset >/dev/null
ufw default deny incoming >/dev/null
ufw default allow outgoing >/dev/null

while read -r port from; do
  [ -n "$port" ] || continue
  ufw allow proto tcp from "$from" to any port "$port" >/dev/null
done <"$rules"

# VRRP(프로토콜 112)는 상대 web에서 온 멀티캐스트만 받는다.
if [ -f /etc/payuse/vrrp_peer ]; then
  peer="$(cat /etc/payuse/vrrp_peer)"
  rule="-A ufw-before-input -p 112 -s $peer -d 224.0.0.18 -j ACCEPT"
  if ! grep -qF -- "$rule" "$before"; then
    # 마지막 COMMIT 앞에 넣는다.
    awk -v rule="$rule" '{ lines[NR] = $0; if ($0 == "COMMIT") last = NR }
      END { for (i = 1; i <= NR; i++) { if (i == last) print rule; print lines[i] } }' \
      "$before" >"$before.payuse"
    cat "$before.payuse" >"$before"
    rm -f "$before.payuse"
  fi
fi

ufw logging low >/dev/null
ufw --force enable >/dev/null
ufw status verbose
