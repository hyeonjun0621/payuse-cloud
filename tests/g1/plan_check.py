"""plan JSON에서 G1 조건을 확인한다. 값은 출력하지 않고 개수만 보여 준다.

사용법: terraform show -json tfplan | python ../tests/g1/plan_check.py
"""
import collections
import json
import os
import sys

sys.stdout.reconfigure(encoding="utf-8")
plan = json.load(sys.stdin)
ch = [c for c in plan.get("resource_changes", []) if c.get("mode") == "managed"]
acts = collections.Counter("/".join(c["change"]["actions"]) for c in ch)
print("actions:", dict(acts))
for t, n in sorted(collections.Counter(c["type"] for c in ch if c["change"]["actions"] == ["create"]).items()):
    print(f"  create {t}: {n}")
vms = [c["change"]["after"] for c in ch if c["type"] == "cloudstack_instance"]
disk = sum(v["root_disk_size"] for v in vms)
bad = []
if set(acts) - {"create", "no-op"}:
    bad.append("교체·삭제·변경이 있음")
want = int(os.environ.get("EXPECT_VMS", "5"))  # S1 개선 후 data-3까지 6대
if len(vms) != want:
    bad.append(f"VM {len(vms)}대 (기대 {want})")
if disk != 20 * want:
    bad.append(f"디스크 {disk} GB (기대 {20 * want})")
if not all(v["expunge"] and {"project", "role"} <= set(v["tags"] or {}) for v in vms):
    bad.append("expunge 또는 태그 누락")
for c in ch:
    if c["type"] == "cloudstack_firewall":
        for r in c["change"]["after"]["rule"]:
            if any(x.endswith("/0") for x in r["cidr_list"]):
                bad.append("방화벽 출발지에 /0")
            if sorted(r["ports"]) != ["2201", "443"]:
                bad.append("예상하지 않은 공용 포트")
print(f"VM={len(vms)} disk={disk}GB")
print("OK" if not bad else "확인 필요: " + "; ".join(bad))
sys.exit(bool(bad))
