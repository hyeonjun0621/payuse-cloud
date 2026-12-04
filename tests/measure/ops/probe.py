"""정해진 간격으로 요청을 보내 시각과 결과를 CSV로 남긴다 (T4, T5, T6, PC 비교).

사용법: python3 probe.py 주소 target.json|- out.csv --cycle "ready list share link" --rps 20 --seconds 600
- 앞선 요청이 늦어도 간격이 밀리지 않게 따로 보내고, 매번 새로 접속한다.
- sent_ms는 보낸 시각(UTC, 1970년부터 밀리초). status 0은 응답 없음(시간 초과, 연결 실패).
- --stop-file 파일이 생기면 끝낸다. 디스크가 --max-disk %를 넘으면 중단한다(종료 코드 3).
"""
import argparse
import concurrent.futures
import os
import pathlib
import shutil
import signal
import sys
import threading
import time

from common import call, load

p = argparse.ArgumentParser()
p.add_argument("base")
p.add_argument("target")
p.add_argument("out")
p.add_argument("--cycle", required=True)
p.add_argument("--rps", type=float, required=True)
p.add_argument("--seconds", type=float, required=True)
p.add_argument("--timeout", type=float, default=5)
p.add_argument("--stop-file", default="")
p.add_argument("--max-disk", type=float, default=85)
a = p.parse_args()
t = load(a.target) if a.target != "-" else {}
cycle = a.cycle.split()
key = {"X-Api-Key": t.get("key", "")}
auth = {"Authorization": f"Bearer {t.get('token', '')}"}
body = os.urandom(1000)
stop = threading.Event()
for s in (signal.SIGTERM, signal.SIGINT):
    signal.signal(s, lambda *_: stop.set())
lock, counts = threading.Lock(), {"total": 0, "fail": 0}
# 작업이 다시 시작돼도(예: 자동 업데이트의 서비스 재시작) 앞 기록을 덮어쓰지 않는다 (ai-log 53)
if os.path.exists(a.out) and os.path.getsize(a.out) > 0:
    kept = f"{a.out}.restart-{int(time.time())}"
    os.rename(a.out, kept)
    print(f"WARN: {a.out} existed, kept as {kept}", flush=True)
fh = open(a.out, "w", encoding="utf-8", newline="\n")
fh.write("seq,sent_ms,kind,ok,status,bytes,ms,error\n")


def request(kind, seq):
    """(방법, 경로, 본문, 헤더, 성공 상태, 기대하는 본문 크기)"""
    if kind == "ready":
        return "GET", "/readyz", None, {}, 200, None
    if kind == "list":
        return "GET", "/api/files", None, key, 200, None
    if kind == "share":
        x = t["links"][seq // len(cycle) % len(t["links"])]
        return "GET", x["path"], None, {}, 200, x["size"]
    if kind == "link":
        return "POST", f"/api/files/{t['files'][0]['id']}/links", {}, auth, 201, None
    if kind == "upload":
        return "POST", f"/api/files?name=u{seq}.bin&folder={t['folder']}", body, key, 201, None
    raise ValueError(kind)


for k in cycle:
    request(k, 0)  # 잘못된 이름이면 시작하지 않는다


def one(seq, kind):
    sent, t0 = time.time(), time.perf_counter()
    status, n, ok, err = 0, 0, 0, ""
    try:
        method, path, data, headers, want, size = request(kind, seq)
        status, got, _, _ = call(a.base, method, path, data, headers, a.timeout)
        n = len(got)
        ok = int(status == want and (size is None or n == size))
        if status == want and not ok:
            err = "short"
    except Exception as e:  # 모든 실패를 실패로 기록한다
        err = type(e).__name__
    ms = (time.perf_counter() - t0) * 1000
    if ok and ms > a.timeout * 1000:  # 소켓 제한 시간은 읽을 때마다 다시 재므로 전체 시간도 본다
        ok, err = 0, "slow"
    with lock:
        fh.write(f"{seq},{sent * 1000:.0f},{kind},{ok},{status},{n},{ms:.1f},{err}\n")
        counts["total"] += 1
        counts["fail"] += 1 - ok


begin, seq, code, checked, flushed = time.monotonic(), 0, 0, 0.0, 0.0
with concurrent.futures.ThreadPoolExecutor(max_workers=int(max(20, a.rps * (a.timeout + 2) * 1.5))) as ex:
    while not stop.is_set():
        due = begin + seq / a.rps
        now = time.monotonic()
        if due - begin >= a.seconds:
            break
        if now < due:
            stop.wait(due - now)
            continue
        ex.submit(one, seq, cycle[seq % len(cycle)])
        seq += 1
        if now - flushed > 1:
            flushed = now
            with lock:
                fh.flush()
            if a.stop_file and pathlib.Path(a.stop_file).exists():
                break
        if now - checked > 30:
            checked = now
            d = shutil.disk_usage(os.path.dirname(os.path.abspath(a.out)))
            if d.used / d.total * 100 > a.max_disk:
                print("ABORT: disk", flush=True)
                code = 3
                break
fh.close()
print(f"total={counts['total']} fail={counts['fail']} scheduled={seq}")
sys.exit(code)
