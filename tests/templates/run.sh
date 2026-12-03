#!/usr/bin/env bash
# 템플릿 전체 시험. Docker가 필요하다. Git Bash: bash tests/templates/run.sh
# 컨테이너 2개로 VIP 전환까지 시험하지만 CloudStack 라우터와 포트포워딩은 시험하지 못한다.
set -euo pipefail
export MSYS_NO_PATHCONV=1
here="$(cd "$(dirname "$0")" && pwd)"
host() { if command -v cygpath >/dev/null; then cygpath -m "$1"; else echo "$1"; fi; }
out="$(mktemp -d)"
img=payuse-template-test
net=payuse-template-test
cleanup() { docker rm -f payuse-t-web-1 payuse-t-web-2 payuse-t-client >/dev/null 2>&1 || true; docker network rm "$net" >/dev/null 2>&1 || true; rm -rf "$out"; }
trap cleanup EXIT

# 배포할 파일로 시험용 저장소를 만든다. 커밋하지 않은 변경도 들어간다.
mkdir -p "$out/work"
cp -r "$here/../../deploy" "$here/../../app" "$here/../../config" "$out/work/"
g() { git -C "$(host "$out/work")" -c user.name=test -c user.email=test@example.invalid -c core.autocrlf=false "$@"; }
sed -i 's/attempt 420 pull/attempt 5 pull/' "$out/work/deploy/setup.sh" # 멈춤 시험을 짧게
g init -q -b main && g add -A && g commit -q -m test && g tag v0.0.1
git clone -q --bare "$(host "$out/work")" "$(host "$out/src.git")"

echo "== render"
python "$(host "$here")/render.py" "$(host "$out")"
docker build -q -t "$img" "$(host "$here")" >/dev/null
vol=(-v "$(host "$out"):/rendered:ro" -v "$(host "$here"):/tests:ro" -v "$(host "$out/src.git"):/src.git:ro" -e GIT_CONFIG_COUNT=1 -e GIT_CONFIG_KEY_0=safe.directory -e "GIT_CONFIG_VALUE_0=*" --cap-add NET_ADMIN --cap-add NET_RAW)

echo "== node checks"
for n in web-1 web-2 data-1 data-2 data-3 ops; do
  docker run --rm --network none "${vol[@]}" "$img" bash /tests/check_node.sh "$n"
done

echo "== setup.sh end to end"
for n in web-1 data-1 ops; do
  docker run --rm "${vol[@]}" "$img" bash /tests/check_setup.sh "$n"
done

echo "== VIP failover (docker network)"
docker network create --subnet 192.168.10.0/24 --gateway 192.168.10.1 "$net" >/dev/null
for i in 1 2; do
  docker run -d --name "payuse-t-web-$i" --hostname "web-$i" --network "$net" --ip "192.168.10.1$i" "${vol[@]}" "$img" bash /tests/web_up.sh "web-$i" >/dev/null
done
docker run -d --name payuse-t-client --network "$net" --ip 192.168.10.31 "$img" sleep infinity >/dev/null
get() { docker exec payuse-t-client curl -sk --max-time 1 https://192.168.10.10/lb-healthz 2>/dev/null || echo down; }
expect() { # 기대 노드, 최대 초, 설명
  for s in $(seq 1 "$2"); do r="$(get)"; if [ "$r" = "node=$1" ]; then echo "ok: $3 -> $1 (${s}s)"; return; fi; sleep 1; done
  echo "FAIL: $3, last=$r"; docker logs --tail 30 payuse-t-web-1; docker logs --tail 30 payuse-t-web-2; exit 1
}
holders() { for i in 1 2; do docker exec "payuse-t-web-$i" ip -4 addr show 2>/dev/null | grep -c '192.168.10.10/' || true; done | paste -sd' '; }
expect web-1 30 "start"
sleep 5
[ "$(holders)" = "1 0" ] || { echo "FAIL: VIP holders $(holders)"; exit 1; }
echo "ok: only web-1 holds VIP"
docker exec payuse-t-web-1 pkill haproxy
expect web-2 20 "web-1 HAProxy stopped"
[ "$(holders)" = "0 1" ] || { echo "FAIL: VIP holders $(holders)"; exit 1; }
docker exec payuse-t-web-1 haproxy -D -f /etc/haproxy/haproxy.cfg
expect web-1 30 "web-1 HAProxy restored"
docker kill payuse-t-web-1 >/dev/null
expect web-2 20 "web-1 killed"
echo "== unlisted source and port"
docker rm -f payuse-t-client >/dev/null
docker run --rm --network "$net" --ip 192.168.10.99 "$img" bash -c '! curl -sk --max-time 3 -o /dev/null https://192.168.10.12/lb-healthz && echo "ok: 443 blocked for unlisted source"'
docker run --rm --network "$net" --ip 192.168.10.31 "$img" bash -c '! nc -z -w 3 192.168.10.12 80 && echo "ok: port 80 blocked for ops"'

echo "== improvement settings (meter_to_ops, s4_hardening)"
TF_VAR_meter_to_ops=true TF_VAR_s4_hardening=true python "$(host "$here")/render.py" "$(host "$out/h")" | tail -n 1
volh=(-v "$(host "$out/h"):/rendered:ro" -v "$(host "$here"):/tests:ro" --cap-add NET_ADMIN --cap-add NET_RAW)
for n in web-1 data-1 ops; do
  docker run --rm --network none "${volh[@]}" "$img" bash /tests/check_node.sh "$n"
done
# web-1의 나가는 허용 목록: ops의 master 포트는 열리고, 목록 밖인 4444는 막혀야 한다(S4).
docker rm -f payuse-t-web-1 payuse-t-web-2 >/dev/null 2>&1 || true
docker run -d --name payuse-t-client --network "$net" --ip 192.168.10.31 "$img" bash -c 'nc -lk 9333 & nc -lk 4444 & wait' >/dev/null
docker run --rm --network "$net" --ip 192.168.10.11 "${volh[@]}" "$img" bash -c '
  python3 /tests/extract.py /rendered/web-1.yaml >/dev/null && /opt/payuse/firewall.sh >/dev/null
  timeout 3 bash -c "</dev/tcp/192.168.10.31/9333" && echo "ok: listed port 9333 to ops open"
  if timeout 3 bash -c "</dev/tcp/192.168.10.31/4444" 2>/dev/null; then echo "FAIL: 4444 reachable in deny mode"; exit 1; fi
  echo "ok: unlisted port 4444 to ops blocked"' || exit 1
docker rm -f payuse-t-client >/dev/null
echo "ALL TEMPLATE TESTS PASSED"
