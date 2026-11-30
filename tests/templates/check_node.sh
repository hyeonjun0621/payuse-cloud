#!/usr/bin/env bash
# 컨테이너 안에서 한 VM의 cloud-init 결과를 검사한다. 인자: VM 이름
set -euo pipefail
name="$1"
cloud-init schema -c "/rendered/$name.yaml"
python3 /tests/extract.py "/rendered/$name.yaml"
for f in /opt/payuse/*.sh; do bash -n "$f"; done
mkdir -p /run/sshd && sshd -t
sshd -T | grep -E '^(passwordauthentication|kbdinteractiveauthentication|permitrootlogin) no$' | sort
/opt/payuse/firewall.sh >/tmp/ufw.txt
grep -q 'Status: active' /tmp/ufw.txt
first="$(/usr/sbin/ufw show added | sed -n '2p')"
case "$first" in *"port 22 "*) ;; *) echo "first rule is not SSH: $first"; exit 1 ;; esac
/usr/sbin/ufw show added | tail -n +2 | wc -l
# 두 번 실행해도 규칙 수가 같아야 한다.
a="$(/usr/sbin/ufw show added | sort | md5sum)"; va="$(grep -c 'p 112' /etc/ufw/before.rules || true)"
/opt/payuse/firewall.sh >/dev/null
b="$(/usr/sbin/ufw show added | sort | md5sum)"; vb="$(grep -c 'p 112' /etc/ufw/before.rules || true)"
[ "$a" = "$b" ] && [ "$va" = "$vb" ]
case "$name" in
  web-*) iptables -S ufw-before-input | grep -q -- '-p vrrp\|-p 112'; [ "$vb" = 1 ] ;;
  *) [ "$vb" = 0 ] ;;
esac
# SSH가 첫 규칙이 아니면 바꾸지 않고 멈춰야 한다.
cp /etc/payuse/firewall.rules /tmp/rules.bak
printf '443 10.0.0.0/8\n' >/etc/payuse/firewall.rules
if /opt/payuse/firewall.sh 2>/dev/null; then echo "unsafe rules accepted"; exit 1; fi
/usr/sbin/ufw status | grep -q 'Status: active'
cp /tmp/rules.bak /etc/payuse/firewall.rules
echo "NODE OK $name"
