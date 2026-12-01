"""통과·위반 예제를 만든다. 값은 모두 시험용이다. 실행: python policy/examples/make.py"""
import copy
import json
import pathlib

here = pathlib.Path(__file__).parent


def vm(name):
    return {"address": f'module.compute.cloudstack_instance.node["{name}"]', "mode": "managed", "type": "cloudstack_instance",
            "change": {"actions": ["create"], "after": {"name": name, "service_offering": "id-small", "tags": {"project": "payuse-cloud", "role": "ops"}}}}


def fw(cidr):
    return {"address": "module.access.cloudstack_firewall.ingress", "mode": "managed", "type": "cloudstack_firewall",
            "change": {"actions": ["create"], "after": {"rule": [{"cidr_list": cidr, "ports": ["443", "2201"], "protocol": "tcp"}]}}}


offering = lambda n, i: {"mode": "data", "type": "cloudstack_service_offering", "values": {"name": n, "id": i}}
base = {"prior_state": {"values": {"root_module": {"resources": [offering("Small", "id-small"), offering("Medium", "id-medium"), offering("Large", "id-large")]}}},
        "resource_changes": [vm("ops"), fw(["10.0.0.10/32"])]}


def variant(fn):
    d = copy.deepcopy(base)
    fn(d["resource_changes"])
    return d


def deleted(r):
    r.append({**fw(["0.0.0.0/0"]), "change": {"actions": ["delete"], "after": None}})


cases = {
    "pass": base,
    "pass_delete_only": variant(deleted),
    "fail_P1_open_source": variant(lambda r: r[1]["change"]["after"]["rule"][0].update(cidr_list=["0.0.0.0/0"])),
    "fail_P1_ipv6_open": variant(lambda r: r[1]["change"]["after"]["rule"][0].update(cidr_list=["::/0"])),
    "fail_P1_empty_source": variant(lambda r: r[1]["change"]["after"]["rule"][0].update(cidr_list=[])),
    "fail_P1_unknown_source": variant(lambda r: r[1]["change"]["after"]["rule"][0].pop("cidr_list")),
    "fail_P2_large": variant(lambda r: r[0]["change"]["after"].update(service_offering="id-large")),
    "fail_P2_unknown": variant(lambda r: r[0]["change"]["after"].pop("service_offering")),
    "fail_P3_no_role": variant(lambda r: r[0]["change"]["after"].update(tags={"project": "payuse-cloud"})),
    "fail_P3_empty_tag": variant(lambda r: r[0]["change"]["after"].update(tags={"project": "payuse-cloud", "role": ""})),
    "fail_P3_null_tags": variant(lambda r: r[0]["change"]["after"].update(tags=None)),
}
for name, d in cases.items():
    (here / f"{name}.json").write_text(json.dumps(d, indent=1) + "\n", encoding="utf-8", newline="\n")
