"""장애 순간을 포함해 제한 없는 공유 링크를 0.2초 간격으로 요청한다. 인자: 이름 초"""
import concurrent.futures
import json
import sys
import time

import httpx

from conftest import BASE, load, record

name, seconds = sys.argv[1], float(sys.argv[2])
url = BASE + load("primary")["link"]
rows = []


def one():
    t = time.time()
    try:
        s = httpx.get(url, timeout=20).status_code
    except httpx.HTTPError as e:
        s = type(e).__name__
    rows.append((t, s, time.time() - t))


start = time.perf_counter()
n = int(seconds / 0.2)
with concurrent.futures.ThreadPoolExecutor(100) as ex:
    for i in range(n):
        time.sleep(max(0, start + i * 0.2 - time.perf_counter()))
        ex.submit(one)
rows.sort()
bad = [r for r in rows if r[1] != 200]
slow = [r for r in rows if r[2] > 1]
record(f"watch_{name}", {
    "requests": len(rows), "not_200": len(bad), "statuses": sorted({str(r[1]) for r in bad}), "slower_than_1s": len(slow),
    "max_seconds": round(max(r[2] for r in rows), 2), "failed_span_seconds": round(bad[-1][0] - bad[0][0], 1) if bad else 0,
})
# S1 목표: 다운로드 중단 10초 이하. 성공했더라도 10초 넘게 걸린 요청은 중단으로 본다.
sys.exit(1 if (bad and bad[-1][0] - bad[0][0] > 10) or max(r[2] for r in rows) > 10 else 0)
