#!/usr/bin/env bash
# S4 키 유출 탐지 시험 (로컬). 제출 저장소 밖의 임시 저장소를 만들어 더미 키를 커밋하고 gitleaks로 이력을 검사한다.
# Git Bash: bash scenarios/S4/leak_test.sh [키파일]
#   키파일을 주지 않으면 무작위 더미 값을 만든다(어디에도 등록되지 않은 값).
#   S4 실행 때는 서비스에서 만든 시험 팀 키를 파일로 넘긴다. 키 값은 화면과 기록에 남기지 않는다.
# 결과: evidence/S4/leak-test-local/ (값은 --redact로 가림). 임시 저장소는 끝나면 지운다.
set -euo pipefail
export MSYS_NO_PATHCONV=1
cd "$(dirname "$0")/../.."
host() { if command -v cygpath >/dev/null; then cygpath -m "$1"; else echo "$1"; fi; }
out="${OUT:-evidence/S4/leak-test-local}"
mkdir -p "$out"
img=zricethezav/gitleaks:v8.30.1 # tests/secret-scan.sh와 같은 버전
t="$(mktemp -d)"
tw="$(host "$t")" # Windows git은 /tmp 경로를 모른다
trap 'rm -rf "$t"' EXIT
case "$t" in "$PWD"/*) echo "STOP: temp repo must be outside the project"; exit 1 ;; esac

if [ -n "${1:-}" ]; then key="$(tr -d '\r\n' <"$1")"; else key="$(python -c 'import secrets; print(secrets.token_urlsafe(32))')"; fi
git -C "$tw" init -q
git -C "$tw" config user.name "s4-test"
git -C "$tw" config user.email "s4-test@example.invalid"
printf '# club upload script settings\nPAYUSE_URL=https://192.168.10.10\n' >"$t/.env.example"
git -C "$tw" add . && git -C "$tw" commit -qm "add example settings"
printf 'PAYUSE_URL=https://192.168.10.10\nPAYUSE_API_KEY=%s\n' "$key" >"$t/.env"
git -C "$tw" add -f .env
c="$(date +%s%3N)"
git -C "$tw" commit -qm "add settings"
echo "key_commit,$c" | tee "$out/marks.csv"
set +e
docker run --rm --network none -m 400m -v "$(host "$t"):/repo:ro" -v "$(host "$PWD/$out"):/out" \
  -e GIT_CONFIG_COUNT=1 -e GIT_CONFIG_KEY_0=safe.directory -e GIT_CONFIG_VALUE_0=/repo \
  "$img" git /repo --redact --no-banner --no-color --report-format json --report-path /out/gitleaks.json >"$out/gitleaks.log" 2>&1
rc=$?
set -e
d="$(date +%s%3N)"
echo "key_detected,$d" | tee -a "$out/marks.csv"
n="$(python -c 'import json,sys; print(len(json.load(open(sys.argv[1]))))' "$out/gitleaks.json" 2>/dev/null || echo 0)"
python - "$out/gitleaks.json" <<'EOF' | tee "$out/summary.txt"
import json, sys
for f in json.load(open(sys.argv[1])):
    print(f"rule={f['RuleID']} file={f['File']} line={f['StartLine']} commit={f['Commit'][:8]} secret={f['Secret']}")
EOF
# 값이 기록에 남지 않았는지 확인한다.
if grep -rqF -- "$key" "$out"; then echo "STOP: key value found in $out"; rm -rf "$out"; exit 1; fi
echo "gitleaks exit=$rc findings=$n detect_ms=$((d - c))" | tee -a "$out/summary.txt"
[ "$n" -ge 1 ] && echo "LEAK DETECTED" || { echo "NOT DETECTED"; exit 1; }
