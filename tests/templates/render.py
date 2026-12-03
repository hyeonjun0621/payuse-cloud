"""시험용 값으로 user_data를 만들고 크기와 내용을 검사한다.

사용법: python tests/templates/render.py 출력폴더
terraform console만 쓰며 plan/apply와 자격증명이 필요 없다.
"""
import base64
import os
import hashlib
import json
import pathlib
import re
import subprocess
import sys

HERE = pathlib.Path(__file__).resolve().parent
LIMIT = 32768  # provider 0.5.0과 CloudStack 4.19 기본값 (base64 기준)


def main():
    out = pathlib.Path(sys.argv[1])
    out.mkdir(parents=True, exist_ok=True)
    render = str(HERE / "render")
    subprocess.run(["terraform", f"-chdir={render}", "init", "-input=false", "-backend=false"], check=True, capture_output=True)
    res = subprocess.run(["terraform", f"-chdir={render}", "console"], capture_output=True, text=True, encoding="utf-8",
                         input="nonsensitive(base64encode(jsonencode(module.bootstrap.user_data)))\n")
    if res.returncode:
        sys.exit(res.stderr)
    data = json.loads(base64.b64decode(json.loads(res.stdout.strip().splitlines()[-1])))
    assert set(data) == {"web-1", "web-2", "data-1", "data-2", "data-3", "ops"}, sorted(data)
    for name, body in sorted(data.items()):
        size = len(base64.b64encode(body.encode()))
        assert body.startswith("#cloud-config\n"), name
        assert size < LIMIT, f"{name}: {size}"
        assert "\r" not in body, name
        (out / f"{name}.yaml").write_text(body, encoding="utf-8", newline="\n")
        print(f"{name}: {size} bytes")
    decoded = {n: "".join(base64.b64decode(c).decode() for c in re.findall(r'"?content"?: "([A-Za-z0-9+/=]+)"', b)) for n, b in data.items()}
    def secret(kind, base="TEST-db-not-real"):
        return hashlib.sha256(f"{base}:{kind}".encode()).hexdigest()

    # 값이 필요한 VM에만 있어야 하고, 계산의 원래 값은 어디에도 없어야 한다.
    web, db = {"web-1", "web-2"}, {"data-1", "data-2"}
    relay = os.environ.get("TF_VAR_meter_to_ops") == "true"
    hard = os.environ.get("TF_VAR_s4_hardening") == "true"
    where = {"TESTonly": web, secret("owner"): {"data-1"}, secret("app"): web | {"data-1"} | ({"ops"} if relay else set()), secret("repl"): db | {"ops"}, secret("monitor"): {"data-1", "ops"},
             secret("jwt", "TEST-jwt-not-real"): web, secret("internal", "TEST-jwt-not-real"): web,
             "TEST-db-not-real": set(), "TEST-jwt-not-real": set()}
    for value, expected in where.items():
        assert {n for n in data if value in decoded[n]} == expected, expected
    assert 'PG_ROLE="primary"' in decoded["data-1"] and 'PG_ROLE="standby"' in decoded["data-2"]
    assert 'COMPOSE_PROFILES="node"' in decoded["data-3"] and "PG_ROLE" not in decoded["data-3"]
    assert 'COMPOSE_PROFILES="db,migrate,node"' in decoded["data-1"]
    assert all("\r" not in d for d in decoded.values()), "CRLF in embedded file"
    # 개선 단계 설정 (S1 meter_to_ops, S4 s4_hardening)
    profiles = re.search(r'COMPOSE_PROFILES="([^"]*)"', decoded["ops"]).group(1)
    assert ("relay" in profiles.split(",")) == relay, profiles
    assert all(("syslog:server=192.168.10.31:5140" in decoded[n]) == relay for n in web)
    assert ("5140/udp 192.168.10.11" in decoded["ops"]) == relay
    assert all(("mode deny" if hard else "mode log") in decoded[n] for n in data)
    assert all(('LINK_DEFAULT_DAYS="7"' in decoded[n]) == hard for n in web)
    assert "LINK_DEFAULT_DAYS" not in decoded["data-1"] + decoded["ops"]
    print("render checks passed")


main()
