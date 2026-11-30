"""probe.py의 CSV에서 중단 구간을 계산한다.

사용법: python tests/g1/analyze.py 입력.csv [--stable 5]
중단 시간 = 첫 실패 요청을 보낸 시각부터, 그 뒤 연속 5번 성공 중 첫 응답을 받은 시각까지.
보낸 시각으로 끝을 잡으면, 끊긴 동안 보내져 늦게 성공한 요청 때문에 중단 시간이 짧게 나온다.
"""
import argparse
import csv
import datetime


def main():
    p = argparse.ArgumentParser()
    p.add_argument("csv")
    p.add_argument("--stable", type=int, default=5)
    a = p.parse_args()
    rows = sorted(csv.DictReader(open(a.csv, encoding="utf-8")), key=lambda r: int(r["seq"]))
    t = [datetime.datetime.fromisoformat(r["sent_at"]) for r in rows]
    done = [s + datetime.timedelta(milliseconds=float(r["ms"])) for s, r in zip(t, rows)]
    ok = [r["ok"] == "1" for r in rows]
    print(f"requests={len(rows)} failed={ok.count(False)}")
    if not rows:
        return
    gaps = [(b - c).total_seconds() for c, b in zip(t, t[1:])]
    if gaps:
        print(f"interval avg={sum(gaps)/len(gaps):.3f}s max={max(gaps):.3f}s")
    i, n = 0, 0
    while i < len(rows):
        if ok[i]:
            i += 1
            continue
        j = i
        while j < len(rows) and not (len(rows) - j >= a.stable and all(ok[j:j + a.stable])):
            j += 1
        n += 1
        fails = ok[i:j].count(False)
        before = next((r["node"] for r in reversed(rows[:i]) if r["node"]), "-")
        if j < len(rows):
            print(f"outage {n}: start={t[i].isoformat(timespec='milliseconds')} end={done[j].isoformat(timespec='milliseconds')} "
                  f"duration={(done[j]-t[i]).total_seconds():.3f}s failed={fails} {before} -> {rows[j]['node']}")
        else:
            print(f"outage {n}: start={t[i].isoformat(timespec='milliseconds')} NOT RECOVERED failed={fails} before={before}")
        i = j
    prev = None
    for r in rows:
        if r["node"] and r["node"] != prev:
            print(f"served by {r['node']} from {r['sent_at']}")
            prev = r["node"]


main()
