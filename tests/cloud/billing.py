"""실제로 내려받은 양이 청구 API에 나오는지 확인한다. 사용법: python tests/cloud/billing.py 주소

무작위 시험 계정을 만든다. 주소와 토큰은 출력하지 않는다. 수집이 1분마다이므로 최대 3분 기다린다.
"""
import json
import secrets
import sys
import time

# smoke.py는 인자에 따라 바로 실행되므로, 함수만 쓰기 위해 앞부분을 불러온다.
import pathlib

src = (pathlib.Path(__file__).with_name("smoke.py")).read_text(encoding="utf-8").split('\nif MODE == "all":')[0]
exec(compile(src, "smoke", "exec"))

SIZE, TIMES = 10_000_000, 5
token = team()
data = secrets.token_bytes(SIZE)
s, f = upload(token, data)
assert s == 201, s
path = link(token, f["id"])["path"]
for _ in range(TIMES):
    s, got, _ = share(path)
    assert s == 200 and got == data, s
want = f"{SIZE * TIMES / 10**9:.6f}"
t0 = time.monotonic()
while True:
    s, b = api("GET", "/api/bill", token=token)
    if s == 200 and b["download_gb"] == want or time.monotonic() - t0 > 180:
        break
    time.sleep(5)
print(json.dumps(b, indent=1))
print(f"waited={time.monotonic() - t0:.0f}s expected download_gb={want}")
ok = s == 200 and b["download_gb"] == want and b["rates_are_examples"] is True
print("OK" if ok else "MISMATCH")
sys.exit(0 if ok else 1)
