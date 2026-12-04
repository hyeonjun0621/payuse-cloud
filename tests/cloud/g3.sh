#!/usr/bin/env bash
# G3: 삭제 → 다시 만들기 → 확인. 사용자가 값을 넣은 Git Bash에서 실행한다: bash tests/cloud/g3.sh
# 삭제 전에 한 번 직접 확인하고, 기대값과 다르면 그 자리에서 멈춘다. 서버를 고치지 않는다.
set -euo pipefail
cd "$(dirname "$0")/../.."
out="evidence/G3/$(date +%Y%m%d-%H%M%S)"
tf() { terraform -chdir=terraform "$@"; }
stop() { echo "STOP: $*"; exit 1; }
trap 'rm -f terraform/tfplan' EXIT

for v in api_key secret_key db_password jwt_secret vrrp_auth_pass ssh_public_key name_prefix repo_url repo_ref; do
  n="TF_VAR_$v"
  [ -n "${!n:-}" ] || stop "$n is empty"
done
[ "${TF_VAR_enable_anti_affinity:-}" = false ] || stop "TF_VAR_enable_anti_affinity must be false"
[ "${#TF_VAR_db_password}" = 64 ] && [ "${#TF_VAR_jwt_secret}" = 64 ] && [ "${#TF_VAR_vrrp_auth_pass}" = 8 ] || stop "secret length"
git ls-remote --exit-code --tags "$TF_VAR_repo_url" "refs/tags/$TF_VAR_repo_ref" >/dev/null || stop "tag $TF_VAR_repo_ref not found"
[ "$(git ls-remote "$TF_VAR_repo_url" "refs/tags/$TF_VAR_repo_ref" | cut -f1)" = "$(git rev-parse HEAD)" ] || stop "tag $TF_VAR_repo_ref is not the current commit"
[ -z "$(git status --porcelain -uno)" ] || stop "uncommitted changes"
ssh-add -l >/dev/null 2>&1 || stop "ssh key is not loaded (ssh-agent, ssh-add)"
mkdir -p "$out"

echo "== destroy plan"
tf init -input=false >/dev/null
tf plan -destroy -input=false -out tfplan >/dev/null
tf show -no-color tfplan | grep -E '^  # |^Plan:' | tee "$out/destroy-plan.txt"
bad="$(grep '^  # ' "$out/destroy-plan.txt" | grep -vE '# module\.(access|compute|network)\..* will be destroyed$' || true)"
[ -z "$bad" ] || stop "unexpected change"
# VM이 아닌 자원 6개 + VM. S1 개선(data_count=3)이면 VM이 6대다
old_vms="$(grep -c 'cloudstack_instance.node' "$out/destroy-plan.txt" || true)"
new_vms=$((3 + ${TF_VAR_data_count:-2}))
grep -q "^Plan: 0 to add, 0 to change, $((6 + old_vms)) to destroy" "$out/destroy-plan.txt" || stop "expected $((6 + old_vms)) to destroy"
echo "위 $((6 + old_vms))개(VM ${old_vms}대, 디스크, 시험 데이터)를 완전히 삭제합니다. 되돌릴 수 없습니다. 다시 만들 VM: ${new_vms}대"
read -rp "계속하려면 DELETE 를 입력: " a
[ "$a" = DELETE ] || stop "cancelled"
apply() { # 이름
  local s e
  s="$(date +%s)"
  tf apply -input=false -no-color tfplan >"$out/$1.log" 2>&1 || { grep -A6 Error "$out/$1.log" | sed -E 's/([0-9]+\.){3}[0-9]+/x.x.x.x/g; s/"accountName":"[^"]*"/"accountName":"***"/g'; stop "$1 failed"; }
  e="$(date +%s)"
  { date -d "@$s" '+%F %T'; grep 'Apply complete' "$out/$1.log"; echo "seconds=$((e - s))"; } | tee "$out/$1.txt"
  rm -f "$out/$1.log" terraform/tfplan
}
apply destroy
[ -z "$(tf state list | grep -v '^data\.' || true)" ] || stop "state is not empty"

echo "== apply"
tf plan -input=false -out tfplan >/dev/null
tf show -json tfplan | EXPECT_VMS=$new_vms python tests/g1/plan_check.py | tee "$out/plan-check.txt"
grep -q "^actions: {'create': $((6 + new_vms))}" "$out/plan-check.txt" && tail -n1 "$out/plan-check.txt" | tr -d '\r' | grep -qx OK || stop "plan check"
begin="$(date +%s)"
apply apply
rm -f ~/.ssh/payuse_known_hosts

echo "== health (설치가 끝날 때까지 30초마다 표시)"
sleep 60
bash tests/cloud/health.sh | tee "$out/health.txt" || stop "health"
echo "install_seconds=$(($(date +%s) - begin))" | tee "$out/time.txt"
. tests/cloud/env.sh
python tests/cloud/smoke.py "$PUB" | tee "$out/smoke.txt" || stop "smoke"
echo "total_seconds=$(($(date +%s) - begin))" | tee -a "$out/time.txt"
sleep 60
bash tests/cloud/health.sh | tee "$out/health-with-files.txt" || stop "health with files"
for n in $(terraform -chdir=terraform output -json private_ips | python -c 'import json,sys; print(" ".join(sorted(json.load(sys.stdin))))'); do
  vm "$n" 'echo "$(hostname) boot=$(uptime -s) ready=$(cat /var/lib/payuse/ready) retries=$(sudo grep -cE "^(pull|build|up) retry" /var/log/payuse-setup.log)"' </dev/null
done | tee "$out/install.txt"
echo "G3 OK: $out"
