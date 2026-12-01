#!/usr/bin/env bash
# 정책 시험. pass_*는 통과하고 fail_Pn_*은 Pn으로 막혀야 한다. Git Bash: bash policy/run.sh
set -uo pipefail
export MSYS_NO_PATHCONV=1
here="$(cd "$(dirname "$0")" && pwd)"
host() { if command -v cygpath >/dev/null; then cygpath -m "$1"; else echo "$1"; fi; }
img=openpolicyagent/conftest:v0.71.1
fail=0
for f in "$here"/examples/*.json; do
  n="$(basename "$f" .json)"
  out="$(docker run --rm --network none -v "$(host "$here"):/p:ro" "$img" test --no-color --policy /p/plan.rego "/p/examples/$n.json" 2>&1)"
  rc=$?
  case "$n" in
    pass*) [ "$rc" = 0 ] && echo "ok   $n passed" || { echo "FAIL $n"; echo "$out"; fail=1; } ;;
    fail_P*)
      p="$(echo "$n" | cut -d_ -f2)"
      if [ "$rc" = 1 ] && echo "$out" | grep -q "FAIL.* $p "; then echo "ok   $n blocked: $(echo "$out" | grep -m1 "$p " | sed 's/.*main - //')"; else echo "FAIL $n rc=$rc"; echo "$out"; fail=1; fi
      ;;
  esac
done
[ "$fail" = 0 ] && echo "POLICY TESTS PASSED" || echo "POLICY TESTS FAILED"
exit "$fail"
