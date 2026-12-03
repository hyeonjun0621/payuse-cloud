#!/usr/bin/env bash
# ufw를 /etc/payuse/firewall.rules(들어오는 쪽)와 firewall.out(나가는 쪽)으로 다시 설정한다. 여러 번 실행해도 결과가 같다.
set -euo pipefail

rules=/etc/payuse/firewall.rules
out=/etc/payuse/firewall.out
before=/etc/ufw/before.rules

# 첫 규칙이 SSH가 아니면 잠길 수 있으므로 아무것도 바꾸지 않고 멈춘다.
if [ "$(head -n1 "$rules" | cut -d' ' -f1)" != "22" ]; then
  echo "firewall.rules must start with an SSH rule" >&2
  exit 1
fi
# 나가는 쪽 첫 줄은 모드다. log: 목록 밖도 허용하고 기록만, deny: 목록 밖을 막고 기록 (S4 개선).
mode=allow
if [ -f "$out" ]; then
  case "$(head -n1 "$out")" in
    "mode log") mode=log ;;
    "mode deny") mode=deny ;;
    *) echo "firewall.out must start with 'mode log' or 'mode deny'" >&2; exit 1 ;;
  esac
fi

ufw --force reset >/dev/null
ufw default deny incoming >/dev/null
if [ "$mode" = deny ]; then ufw default deny outgoing >/dev/null; else ufw default allow outgoing >/dev/null; fi

# 들어오는 쪽: "포트 출발지" 또는 "포트/udp 출발지". 기본은 TCP.
while read -r port from; do
  [ -n "$port" ] || continue
  proto=tcp
  case "$port" in */udp) proto=udp; port="${port%/udp}" ;; esac
  ufw allow proto "$proto" from "$from" to any port "$port" >/dev/null
done <"$rules"

# 나가는 쪽: "프로토콜 포트 목적지". 마지막에 목록 밖을 기록하는 규칙을 둔다(새 연결만 기록, ufw가 횟수를 제한).
if [ "$mode" != allow ]; then
  tail -n +2 "$out" | while read -r proto port to; do
    [ -n "$proto" ] || continue
    ufw allow out proto "$proto" to "$to" port "$port" >/dev/null
  done
  if [ "$mode" = deny ]; then ufw deny out log to any >/dev/null; else ufw allow out log to any >/dev/null; fi
fi

# 마지막 COMMIT 앞에 규칙을 한 번만 넣는다.
add_before() {
  local rule="$1"
  grep -qF -- "$rule" "$before" && return 0
  awk -v rule="$rule" '{ lines[NR] = $0; if ($0 == "COMMIT") last = NR }
    END { for (i = 1; i <= NR; i++) { if (i == last) print rule; print lines[i] } }' \
    "$before" >"$before.payuse"
  cat "$before.payuse" >"$before"
  rm -f "$before.payuse"
}
# VRRP(프로토콜 112)는 상대 web에서 온 멀티캐스트만 받고, 내 광고는 내보낸다.
if [ -f /etc/payuse/vrrp_peer ]; then
  peer="$(cat /etc/payuse/vrrp_peer)"
  add_before "-A ufw-before-input -p 112 -s $peer -d 224.0.0.18 -j ACCEPT"
  add_before "-A ufw-before-output -p 112 -d 224.0.0.18 -j ACCEPT"
fi

ufw logging low >/dev/null
ufw --force enable >/dev/null
ufw status verbose
