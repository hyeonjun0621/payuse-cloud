#!/usr/bin/env bash
# G4: 청구, 대시보드, 알림, 정책을 차례로 확인한다. 사용자가 값을 넣은 Git Bash에서 실행한다: bash tests/cloud/g4.sh
# data-2의 volume 컨테이너를 몇 분 멈춘다. 중간에 끊겨도 끝날 때 다시 켠다. plan만 만들고 적용하지 않는다.
set -euo pipefail
cd "$(dirname "$0")/../.."
out="evidence/G4/$(date +%Y%m%d-%H%M%S)"
plan="$HOME/.payuse/plan.json"
tunnel=""
stopped=0
stop() { echo "STOP: $*"; exit 1; }
. tests/cloud/env.sh
start_volume() { vm data-2 'sudo docker start payuse-data-volume-1' </dev/null; }
cleanup() {
  rm -f "$plan" terraform/tfplan
  if [ "$stopped" = 1 ]; then start_volume || echo "volume을 다시 켜지 못했습니다. 이 줄을 전달하세요."; fi
  if [ -n "$tunnel" ]; then kill "$tunnel" 2>/dev/null || true; fi
}
trap cleanup EXIT
prom() { vm ops "curl -sf http://127.0.0.1:9090/api/v1/$1" </dev/null; }
state() { # VolumeServers 알림의 상태. 없으면 none, 값을 못 받으면 error
  prom alerts 2>/dev/null | python -c '
import json, sys
try:
    a = [x["state"] for x in json.load(sys.stdin)["data"]["alerts"] if x["labels"]["alertname"] == "VolumeServers"]
    print("firing" if "firing" in a else a[0] if a else "none")
except Exception:
    print("error")' | tr -d '\r' || echo error
}

for v in api_key secret_key db_password jwt_secret vrrp_auth_pass ssh_public_key name_prefix repo_url repo_ref; do
  n="TF_VAR_$v"
  [ -n "${!n:-}" ] || stop "$n is empty"
done
[ "${TF_VAR_enable_anti_affinity:-}" = false ] || stop "TF_VAR_enable_anti_affinity must be false"
[ -n "$PUB" ] || stop "no public ip"
docker info >/dev/null 2>&1 || stop "docker is not running"
ssh-add -l >/dev/null 2>&1 || stop "ssh key is not loaded (ssh-agent, ssh-add)"
mkdir -p "$out"

echo "== 1. billing"
python tests/cloud/billing.py "$PUB" | tee "$out/billing.txt" || stop "billing"

echo "== 2. targets and alerts"
prom targets | python -c '
import json, sys
t = json.load(sys.stdin)["data"]["activeTargets"]
for x in sorted(t, key=lambda x: (x["labels"]["job"], x["labels"].get("node", ""))):
    print(x["health"], x["labels"]["job"], x["labels"].get("node", ""))
up = sum(x["health"] == "up" for x in t)
print(f"up={up} total={len(t)}")
sys.exit(0 if t and up == len(t) else 1)' | tee "$out/targets.txt" || stop "targets"
prom rules | python -c '
import json, sys
r = [x for g in json.load(sys.stdin)["data"]["groups"] for x in g["rules"] if x["type"] == "alerting"]
for x in r:
    print(x["name"], x["state"])
print(f"alerts={len(r)}")
sys.exit(0 if len(r) == 12 and all(x["state"] == "inactive" for x in r) else 1)' | tee "$out/rules.txt" || stop "alert rules"

ssh "${SSHO[@]}" -o ExitOnForwardFailure=yes -p 2201 -N -L 127.0.0.1:3000:127.0.0.1:3000 -L 127.0.0.1:9090:127.0.0.1:9090 "ubuntu@$PUB" </dev/null &
tunnel=$!
sleep 4
kill -0 "$tunnel" 2>/dev/null || stop "tunnel (다른 프로그램이 3000이나 9090을 쓰는지 확인)"
echo "브라우저에서 캡처하세요: http://localhost:3000 (대시보드), http://localhost:9090/targets, http://localhost:9090/alerts"
read -rp "캡처가 끝나면 Enter: " _

echo "== 3. alert"
read -rp "data-2의 volume을 몇 분 멈춥니다(새 업로드 503, 끝나면 다시 켬). 계속하려면 YES 를 입력: " a
[ "$a" = YES ] || stop "cancelled"
t0="$(date +%s)"
stopped=1
vm data-2 'sudo docker stop payuse-data-volume-1' </dev/null >/dev/null
echo "$(date +%T) volume stopped" | tee "$out/alert.txt"
s=""
for _ in $(seq 1 24); do
  s="$(state)"
  echo "$(date +%T) $s" | tee -a "$out/alert.txt"
  [ "$s" = firing ] && break
  sleep 10
done
[ "$s" = firing ] || stop "alert did not fire"
echo "detect_seconds=$(($(date +%s) - t0)) (정지 명령 시작부터, 확인 간격 10초)" | tee -a "$out/alert.txt"
echo "http://localhost:3000 에서 '울리는 알림'을 캡처하세요."
read -rp "캡처가 끝나면 Enter: " _
t1="$(date +%s)"
start_volume >/dev/null
stopped=0
echo "$(date +%T) volume started" | tee -a "$out/alert.txt"
for _ in $(seq 1 24); do
  s="$(state)"
  echo "$(date +%T) $s" | tee -a "$out/alert.txt"
  [ "$s" = none ] && break
  sleep 10
done
[ "$s" = none ] || stop "alert did not clear"
echo "clear_seconds=$(($(date +%s) - t1))" | tee -a "$out/alert.txt"
python tests/cloud/smoke.py "$PUB" write | tr -d '\r' | tee "$out/write.txt"
grep -q '201' "$out/write.txt" || stop "write after recovery"
kill "$tunnel" 2>/dev/null || true
tunnel=""

echo "== 4. policy with the real plan"
terraform -chdir=terraform init -input=false >/dev/null
terraform -chdir=terraform plan -input=false -out tfplan >/dev/null
terraform -chdir=terraform show -json tfplan >"$plan"
MSYS_NO_PATHCONV=1 docker run --rm --network none -v "$(cygpath -m "$PWD")/policy:/p:ro" -v "$(cygpath -m "$plan"):/plan.json:ro" \
  openpolicyagent/conftest:v0.71.1 test --no-color --policy /p/plan.rego /plan.json 2>&1 | tee "$out/policy-real-plan.txt" || stop "policy"
terraform -chdir=terraform show -no-color tfplan | grep -E '^Plan:|^No changes' | tee -a "$out/policy-real-plan.txt" || stop "plan summary"
rm -f "$plan" terraform/tfplan
grep -q ' 0 failures' "$out/policy-real-plan.txt" || stop "policy result"
echo "G4 OK: $out"
