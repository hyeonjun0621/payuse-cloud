"""동시 사용자 수를 고정한 부하 (T2 업로드, T3 공유 다운로드).

사용법: python3 load.py 주소 target.json out.csv --mode upload|share --total 200 --concurrency 20 [--size 10000000]
최근 40건 가운데 절반 넘게 실패하면 중단한다(종료 코드 3). 사용자마다 연결을 유지한다.
"""
import argparse
import collections
import os
import sys
import threading
import time

from common import connect, load

p = argparse.ArgumentParser()
p.add_argument("base")
p.add_argument("target")
p.add_argument("out")
p.add_argument("--mode", choices=["upload", "share"], required=True)
p.add_argument("--total", type=int, required=True)
p.add_argument("--concurrency", type=int, required=True)
p.add_argument("--size", type=int, default=10_000_000)
p.add_argument("--timeout", type=float, default=60)
a = p.parse_args()
t = load(a.target)
data = os.urandom(a.size) if a.mode == "upload" else b""
lock, state, recent = threading.Lock(), {"next": 0, "abort": False, "fail": 0}, collections.deque(maxlen=40)
fh = open(a.out, "w", encoding="utf-8", newline="\n")
fh.write("seq,sent_ms,ok,status,bytes,first_ms,ms,cache,error\n")


def worker():
    conn = None
    while True:
        with lock:
            seq = state["next"]
            if seq >= a.total or state["abort"]:
                break
            state["next"] += 1
        status, n, ok, err, cache, first = 0, 0, 0, "", "", 0.0
        sent, t0 = time.time(), time.perf_counter()
        try:
            conn = conn or connect(a.base, a.timeout)
            if a.mode == "upload":
                conn.request("POST", f"/api/files?name=t2-{seq}.bin&folder={t['folder']}", data, {"X-Api-Key": t["key"]})
            else:
                conn.request("GET", t["links"][0]["path"])
            r = conn.getresponse()
            first = (time.perf_counter() - t0) * 1000
            status, cache = r.status, r.headers.get("X-Cache-Status", "")
            while chunk := r.read(262144):
                n += len(chunk)
            ok = int(status == 201) if a.mode == "upload" else int(status == 200 and n == t["links"][0]["size"])
            if a.mode == "upload":
                n = a.size if ok else 0
        except Exception as e:
            err = type(e).__name__
        if not ok and conn:
            conn.close()
            conn = None
        ms = (time.perf_counter() - t0) * 1000
        with lock:
            fh.write(f"{seq},{sent * 1000:.0f},{ok},{status},{n},{first:.1f},{ms:.1f},{cache},{err}\n")
            fh.flush()
            state["fail"] += 1 - ok
            recent.append(ok)
            if len(recent) == 40 and sum(recent) < 20:
                state["abort"] = True
    if conn:
        conn.close()


ts = [threading.Thread(target=worker) for _ in range(a.concurrency)]
for x in ts:
    x.start()
for x in ts:
    x.join()
fh.close()
print(f"done={state['next']} fail={state['fail']} aborted={state['abort']}")
sys.exit(3 if state["abort"] else 0)
