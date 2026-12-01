#!/usr/bin/env bash
# 커밋 대상 파일만 복사해 시크릿을 검사한다 (tfstate 등 무시되는 파일은 읽지 않는다). Git Bash: bash tests/secret-scan.sh
set -euo pipefail
export MSYS_NO_PATHCONV=1
cd "$(dirname "$0")/.."
host() { if command -v cygpath >/dev/null; then cygpath -m "$1"; else echo "$1"; fi; }
t="$(mktemp -d)"
trap 'rm -rf "$t"' EXIT
git ls-files -z -co --exclude-standard | while IFS= read -r -d '' f; do
  [ -f "$f" ] || continue
  mkdir -p "$t/$(dirname "$f")"
  cp "$f" "$t/$f"
done
img=zricethezav/gitleaks:v8.30.1
echo "== files"; docker run --rm --network none -m 400m -v "$(host "$t"):/path:ro" "$img" dir /path --redact --no-banner
echo "== history"; docker run --rm --network none -m 400m -v "$(host "$PWD"):/path:ro" -e GIT_CONFIG_COUNT=1 -e GIT_CONFIG_KEY_0=safe.directory -e GIT_CONFIG_VALUE_0=/path "$img" git /path --log-opts=--all --redact --no-banner
