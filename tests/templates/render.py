"""시험용 값으로 user_data를 만들고 크기와 내용을 검사한다.

사용법: python tests/templates/render.py 출력폴더
terraform console만 쓰며 plan/apply와 자격증명이 필요 없다.
"""
import base64
import json
import pathlib
import re
import subprocess
import sys

HERE = pathlib.Path(__file__).resolve().parent
LIMIT = 32768  # CloudStack 기본 user_data 한도로 알려진 값. 실제 한도는 G1에서 확인한다.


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
    assert "priority 110" in decoded["web-1"] and "state MASTER" in decoded["web-1"]
    assert "priority 100" in decoded["web-2"] and "state BACKUP" in decoded["web-2"]
    assert all("TESTonly" not in decoded[n] for n in ("data-1", "data-2", "data-3", "ops")), "VRRP secret outside web"
    assert all("\r" not in d for d in decoded.values()), "CRLF in embedded file"
    print("render checks passed")


main()
