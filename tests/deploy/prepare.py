"""render.py가 만든 user_data에서 VM별 role, node.env, secrets.env를 꺼낸다 (시험용 값).

사용법: python prepare.py user_data폴더 출력폴더
"""
import base64
import pathlib
import re
import sys

src, out = map(pathlib.Path, sys.argv[1:])
for f in src.glob("*.yaml"):
    files = re.findall(r'"content": "([A-Za-z0-9+/=]*)".*?"path": "([^"]+)"', f.read_text(encoding="utf-8"), re.S)
    d = out / f.stem
    d.mkdir(parents=True, exist_ok=True)
    got = {p: base64.b64decode(c) for c, p in files}
    for name in ("role", "node.env", "secrets.env"):
        (d / name).write_bytes(got[f"/etc/payuse/{name}"])
