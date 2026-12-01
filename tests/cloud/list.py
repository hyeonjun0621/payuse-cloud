"""목록 API를 2분 동안 0.5초마다 불러 대시보드의 지연 패널에 값이 나오게 한다. 성능 측정이 아니다.

사용법: python tests/cloud/list.py 주소. 주소와 토큰은 출력하지 않는다.
"""
import collections
import pathlib
import sys
import time

src = (pathlib.Path(__file__).with_name("smoke.py")).read_text(encoding="utf-8").split('\nif MODE == "all":')[0]
exec(compile(src, "smoke", "exec"))

token = team()
codes = collections.Counter()
end = time.monotonic() + 120
while time.monotonic() < end:
    codes[call("GET", "/api/files", token=token)[0]] += 1
    time.sleep(0.5)
print("codes", dict(codes))
sys.exit(0 if set(codes) == {200} else 1)
