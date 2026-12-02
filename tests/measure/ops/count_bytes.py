"""T7: 클라이언트가 받은 본문 바이트와 청구 바이트를 비교한다.

사용법: python3 count_bytes.py 주소 out.csv result.json
- complete: 공유 링크와 소유자 다운로드를 끝까지 받는다. 검사 요청(/readyz), 없는 링크, 목록을 섞어 보내 청구에 들어가지 않는지 본다.
- aborted: 다른 팀으로 일부만 받고 끊는다. 서버가 보낸 양과 받은 양이 다를 수 있어 따로 적는다.
받은 바이트는 HTTP 본문만 센다(헤더 제외). 청구 바이트는 /api/usage의 이번 달 값이다(새 팀이라 0에서 시작).
"""
import json
import os
import secrets
import sys
import time

from common import api, call, connect, new_team

BASE, OUT, RESULT = sys.argv[1:4]
SETTLE = float(os.environ.get("SETTLE", 70))  # 수집 주기(60초)보다 길게
fh = open(OUT, "w", encoding="utf-8", newline="\n")
fh.write("case,seq,sent_ms,what,size,status,received\n")


def put(auth, size):
    f = api(BASE, "POST", "/api/files?name=t7.bin", os.urandom(size), auth)["id"]
    return f, api(BASE, "POST", f"/api/files/{f}/links", {}, auth)["path"]


def compare(auth, received):
    """청구 값이 들어오고 두 번 이어서 같을 때까지 기다린 뒤 비교한다(최대 6번)."""
    last = None
    for _ in range(6):
        time.sleep(SETTLE)
        billed = api(BASE, "GET", "/api/usage", None, auth)["download_bytes_month"]
        if billed == last and billed > 0:
            break
        last = billed
    bill = api(BASE, "GET", "/api/bill", None, auth)
    return {"received_bytes": received, "billed_bytes": billed, "bill_download_gb": bill["download_gb"],
            "error_percent": round(abs(billed - received) / received * 100, 6)}


def row(case, seq, what, size, status, n):
    fh.write(f"{case},{seq},{time.time() * 1000:.0f},{what},{size},{status},{n}\n")


result = {}
auth, seq, total, ids = new_team(BASE), 0, 0, []
for size in (1_000, 100_000, 1_000_000, 10_000_000):
    f, path = put(auth, size)
    ids.append((f, auth))
    for i in range(10):
        for what, url, h in (("share", path, {}), ("owner", f"/api/files/{f}/content", auth), ("range", path, {"Range": "bytes=0-99"})):
            if what == "range" and i >= 2:
                continue
            s, b, _, _ = call(BASE, "GET", url, None, h, 60)
            row("complete", seq, what, size, s, len(b))
            total += len(b) if s == 200 else 0
            seq += 1
        # 청구에 들어가면 안 되는 요청
        for what, url, h in (("ready", "/readyz", {}), ("missing", "/s/" + secrets.token_urlsafe(32), {}), ("list", "/api/files", auth)):
            s, b, _, _ = call(BASE, "GET", url, None, h)
            row("complete", seq, what, 0, s, len(b))
            seq += 1
result["complete"] = compare(auth, total)

auth, total = new_team(BASE), 0
f, path = put(auth, 10_000_000)
ids.append((f, auth))
for i in range(10):
    conn = connect(BASE, 30)
    conn.request("GET", path)
    r = conn.getresponse()
    n = 0
    while n < 1_000_000:
        n += len(r.read(65536))
    r.close()
    conn.close()
    row("aborted", i, "share", 10_000_000, r.status, n)
    total += n
result["aborted"] = compare(auth, total)
for f, h in ids:
    api(BASE, "DELETE", f"/api/files/{f}", None, h)
fh.close()
with open(RESULT, "w", encoding="utf-8", newline="\n") as fp:
    json.dump(result, fp, indent=1)
print(json.dumps(result))
