"""evidence/T1~T8의 원본에서 docs/measurements.md를 만든다. 사용법: python tests/measure/report.py

숫자를 손으로 고치지 않는다. 각 표에 원본 폴더를 연결한다. 백분위수는 최근접 순위(nearest-rank)로 계산한다.
"""
import collections
import csv
import gzip
import json
import math
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
STREAK = 25  # 연속 성공으로 보는 횟수 (0.2초 간격이면 5초)


def percentile(values, q):
    """최근접 순위. 값이 없으면 None"""
    v = sorted(values)
    return v[max(0, math.ceil(q / 100 * len(v)) - 1)] if v else None


def outages(rows, streak=STREAK):
    """[(보낸 시각 ms, 성공)]에서 중단 구간 목록. 첫 실패부터, 연속 성공 streak번이 시작된 요청까지.

    돌려주는 값: (첫 실패, 복구 시각 또는 None, 그 사이 실패 수)
    """
    rows, found, i = sorted(rows), [], 0
    while i < len(rows):
        if rows[i][1]:
            i += 1
            continue
        start, fails, run, end = rows[i][0], 0, 0, None
        while i < len(rows):
            if rows[i][1]:
                run += 1
                if run == 1:
                    end = rows[i][0]
                if run == streak:
                    break
            else:
                fails, run, end = fails + 1, 0, None
            i += 1
        found.append((start, end if run == streak else None, fails))
        i += 1
    return found


def open_text(path):
    return gzip.open(path, "rt", encoding="utf-8", newline="") if path.suffix == ".gz" else open(path, encoding="utf-8", newline="")


def rows_of(path):
    with open_text(path) as f:
        yield from csv.DictReader(f)


def runs(t):
    for d in sorted((ROOT / "evidence" / t).glob("*/meta.json")):
        yield d.parent, json.loads(d.read_text(encoding="utf-8"))


def link(d):
    p = d.relative_to(ROOT).as_posix()
    return f"[{d.name}](../{p})"


def num(v, places=1):
    return "-" if v is None else f"{v:,.{places}f}"


def table(head, body):
    return ["| " + " | ".join(head) + " |", "|" + "---|" * len(head)] + ["| " + " | ".join(str(c) for c in r) + " |" for r in body] + [""]


def metrics(d):
    p = d / "metrics.json.gz"
    return json.loads(gzip.decompress(p.read_bytes()))["data"] if p.exists() else {}


def node_values(m, name, t0=None, t1=None):
    out = {}
    for s in m.get(name, []):
        v = [float(x) for t, x in s["values"] if (t0 is None or t0 <= t <= t1) and x != "NaN"]
        if v:
            out[s["labels"].get("node", "")] = v
    return out


def peak(m, name, node, t0=None, t1=None):
    v = node_values(m, name, t0, t1).get(node)
    return None if not v else max(v)


def pct(v):
    return "-" if v is None else f"{v * 100:.0f}%"


def containers(d):
    """앞뒤 기록의 차이로 구한 컨테이너·서비스별 평균 CPU(코어 수). 다시 시작한 것은 뺀다."""
    got = {}
    for which in ("before", "after"):
        p = d / f"facts-{which}.txt"
        node, t = None, {}
        for line in p.read_text(encoding="utf-8").splitlines() if p.exists() else []:
            m = re.match(r"== (\S+) pc_before", line)
            if m:
                node = m[1]
            elif line.startswith("epoch "):
                t[node] = float(line.split()[1])
            elif line.startswith(("container ", "service ")):
                w = line.split()
                if w[-1].isdigit():
                    started = w[w.index("started") + 1] if "started" in w else ""
                    got.setdefault((node, w[1], started), {})[which] = (t[node], int(w[-1]))
    out = []
    for (node, name, _), x in got.items():
        if len(x) == 2:
            dt = x["after"][0] - x["before"][0]
            out.append(((x["after"][1] - x["before"][1]) / 1e6 / dt, node, name))
    return sorted(out, reverse=True)


def conditions(items):
    body = []
    for d, m in items:
        ver = sorted({n.get("version", "응답 없음") for n in m["nodes"].values()})
        vip = [k for k, n in m["nodes"].items() if n.get("vip")]
        pri = [k for k, n in m["nodes"].items() if n.get("pg") == "primary"]
        clock = max((abs(n.get("clock_minus_pc_ms", 0)) for n in m["nodes"].values()), default=0)
        body.append([link(d), m["start"], m["end"], m["tool_commit"][:7], "<br>".join(ver), ",".join(vip), ",".join(pri), clock])
    return table(["원본", "시작", "끝", "도구 커밋", "배포 버전", "VIP", "Primary", "시계 차이 최대(ms, PC 기준)"], body)


def t1(items):
    body, pc, cpu = [], [], []
    for d, m in items:
        s = m["settings"]
        if s["case"] == "pc-compare":
            for who in ("ops", "pc"):
                r = list(rows_of(d / f"probe-{who}.csv"))
                ms = [float(x["ms"]) for x in r if x["ok"] == "1"]
                pc.append([who, len(r), len(r) - len(ms), num(percentile(ms, 50)), num(percentile(ms, 95)), link(d)])
            continue
        step, drop = collections.defaultdict(list), collections.Counter()
        for x in rows_of(d / "k6.csv.gz"):
            if x["metric_name"] == "http_req_duration":
                step[x["scenario"]].append((int(x["timestamp"]), float(x["metric_value"]), x["status"]))
            elif x["metric_name"] == "dropped_iterations":
                drop[x["scenario"]] += int(float(x["metric_value"]))
        mt = metrics(d)
        for name in sorted((k for k in step if k.startswith("rps_")), key=lambda k: int(k[4:])):
            v = step[name]
            ok = [x[1] for x in v if x[2] == "200"]
            a, b = min(x[0] for x in v) / 1000, max(x[0] for x in v) / 1000
            p95 = percentile([x[1] for x in v], 95)
            target = int(name[4:])
            judge = "-" if target != 150 else ("달성" if p95 <= 300 and len(ok) == len(v) and not drop[name] else "미달")
            body.append([s["note"], s["web"], s["run"], target, len(v), num(len(v) / max(b - a, 1)), len(v) - len(ok), drop[name],
                         num(percentile([x[1] for x in v], 50)), num(p95), num(percentile([x[1] for x in v], 99)), judge,
                         *(pct(peak(mt, "cpu", n, a + 20, b + 15)) for n in ("web-1", "web-2", "data-1", "data-2", "ops")), link(d)])
        for used, node, name in containers(d)[:6]:
            cpu.append([s["note"], s["web"], s["run"], node, name, num(used, 2), link(d)])
    if not body and not pc:
        return []
    out = ["목표: 150 RPS에서 p95 300 ms 이하. p95는 실패한 요청의 시간도 포함한다. CPU는 그 단계의 최대(1분 평균).", ""]
    if body:
        out += table(["조건", "web", "회차", "목표 RPS", "요청", "실제 RPS", "실패", "못 보냄", "p50 ms", "p95 ms", "p99 ms", "150 RPS 판정", "web-1", "web-2", "data-1", "data-2", "ops", "원본"], body)
        out += ["컨테이너별 평균 CPU(코어 수, 시험 전체 평균, 위 6개):", ""]
        out += table(["조건", "web", "회차", "VM", "프로세스", "코어", "원본"], cpu)
    if pc:
        out += ["PC(VPN) 비교 (초당 5회, 새 연결, 한 번만 측정):", ""]
        out += table(["위치", "요청", "실패", "p50 ms", "p95 ms", "원본"], pc)
    return out


def t2(items):
    body, store, cpu = [], [], []
    for d, m in items:
        s, r = m["settings"], list(rows_of(d / "load.csv"))
        ok = [x for x in r if x["ok"] == "1"]
        ms = [float(x["ms"]) for x in r]
        span = (max(int(x["sent_ms"]) + float(x["ms"]) for x in r) - min(int(x["sent_ms"]) for x in r)) / 1000
        p95 = percentile(ms, 95)
        mt = metrics(d)
        body.append([s["note"], len(r), len(r) - len(ok), num(percentile(ms, 50) / 1000, 2), num(p95 / 1000, 2), num(max(ms) / 1000, 2),
                     num(sum(int(x["bytes"]) for x in ok) / span / 1e6), "달성" if p95 <= 3000 and len(ok) == len(r) == s["total"] else "미달",
                     *(pct(peak(mt, "cpu", n)) for n in ("web-1", "web-2", "data-1", "data-2", "ops")),
                     *(pct(peak(mt, "disk_busy", n)) for n in ("data-1", "data-2")), link(d)])
        pts = {}
        for x in rows_of(d / "storage.csv"):
            pts.setdefault(x["node"], {})[x["point"]] = int(x["volume_bytes"])
        for n, v in sorted(pts.items()):
            grown, last = v["uploaded"] - v["before"], v.get("vacuumed", v.get("purged"))
            back = v["uploaded"] - last
            store.append([s["note"], n, *(num(v[k] / 1e6) if k in v else "-" for k in ("before", "uploaded", "purged", "vacuumed")),
                          f"{back / grown * 100:.1f}%" if grown > 0 else "-", link(d)])
        for used, node, name in containers(d)[:6]:
            cpu.append([s["note"], node, name, num(used, 2), link(d)])
    if not body:
        return []
    out = ["목표: 10 MB, 동시 20명, 200회에서 p95 3초 이하. 실패가 있으면 미달로 적는다.", ""]
    out += table(["조건", "요청", "실패", "p50 s", "p95 s", "최대 s", "성공 처리량 MB/s", "판정", "CPU web-1", "web-2", "data-1", "data-2", "ops", "디스크 사용 시간 data-1", "data-2", "원본"], body)
    out += ["컨테이너별 평균 CPU(코어 수, 준비와 삭제를 포함한 전체 평균, 위 6개):", ""]
    out += table(["조건", "VM", "프로세스", "코어", "원본"], cpu)
    out += ["저장소 공간(volume 폴더, MB)과 회수율((올린 뒤 − 마지막) ÷ 늘어난 양):", ""]
    return out + table(["조건", "VM", "올리기 전", "올린 뒤", "완전 삭제 뒤", "다시 정리 뒤", "회수율", "원본"], store)


def t3(items):
    body = []
    for d, m in items:
        s, r = m["settings"], list(rows_of(d / "load.csv"))
        ok = [x for x in r if x["ok"] == "1"]
        c = collections.Counter(x["cache"] or "없음" for x in r)
        span = (max(int(x["sent_ms"]) + float(x["ms"]) for x in r) - min(int(x["sent_ms"]) for x in r)) / 1000
        mt = metrics(d)
        body.append([s["note"], "켬" if s["cache"] == "on" else "끔", s["round"], len(r), len(r) - len(ok), f"{c['HIT'] / len(r) * 100:.1f}%",
                     " ".join(f"{k} {v}" for k, v in sorted(c.items())),
                     *(num(percentile([float(x[k]) for x in ok], q)) for k in ("first_ms", "ms") for q in (50, 95)),
                     num(sum(int(x["bytes"]) for x in ok) / span / 1e6), *(pct(peak(mt, "cpu", n)) for n in ("web-1", "web-2", "data-1", "data-2", "ops")), link(d)])
    return table(["조건", "캐시", "회차", "요청", "실패", "HIT 비율", "캐시 상태", "첫 바이트 p50 ms", "p95", "전체 p50 ms", "p95", "처리량 MB/s", "CPU web-1", "web-2", "data-1", "data-2", "ops", "원본"], body) if body else []


def t4(items):
    body, marks = [], []
    for d, m in items:
        s = m["settings"]
        ev = [(x[0], int(x[1])) for x in csv.reader(open(d / "marks.csv", encoding="utf-8"))]
        base = dict(ev).get("stop_pressed")
        marks.append([s["case"], " → ".join(f"{k} {(t - base) / 1000:+.1f}s" for k, t in ev), link(d)])
        for who, f in (("ops", "probe.csv"), ("PC", "probe-pc.csv")):
            if not (d / f).exists():
                continue
            kinds = collections.defaultdict(list)
            for x in rows_of(d / f):
                kinds[x["kind"]].append((int(x["sent_ms"]), x["ok"] == "1"))
            for k, r in kinds.items():
                o = outages(r)
                if not o:
                    body.append([s["case"], who, k, len(r), 0, "없음", "-", link(d)])
                for i, (a, b, n) in enumerate(o, 1):
                    body.append([s["case"], who, k, len(r), n, f"{i}번째: {(a - base) / 1000:+.1f}s부터", "복구 안 됨" if b is None else f"{(b - a) / 1000:.1f}", link(d)])
    if not body:
        return []
    out = ["중단 시간 = 첫 실패를 보낸 시각부터 연속 성공 25회(5초)가 시작된 요청까지. 시각은 콘솔에서 정지를 누른 때(stop_pressed)를 0으로 한다.",
           "PC와 VM의 시계 차이는 실행 조건 표에 있다. 목표: 로드밸런서·앱(ready, list, share) 10초 이하, DB 쓰기(link) 15분 이하.", ""]
    out += table(["정지한 VM", "측정 위치", "요청 종류", "요청", "실패", "중단", "중단 시간 s", "원본"], body)
    return out + table(["정지한 VM", "진행", "원본"], marks)


def t5(items):
    body = []
    for d, m in items:
        if not (d / "result.json").exists():
            body.append([link(d), "결과 없음", "-", "-", "-"])
            continue
        x = json.loads((d / "result.json").read_text(encoding="utf-8"))
        body.append([link(d), x["damage"], x["recovered_rows"], f"{x['rpo_seconds']} ({'달성' if x['rpo_seconds'] <= 300 else '미달'})", f"{x['rto_seconds']} ({'달성' if x['rto_seconds'] <= 900 else '미달'})"])
    return ["목표: RPO 300초, RTO 900초 이하. 준비된 스크립트로 실행한 값이라 사람이 원인을 찾는 시간은 들어 있지 않다.", ""] + table(["원본", "훼손 시각", "되살린 행", "RPO 초", "RTO 초"], body) if body else []


def t6(items):
    out = []
    for d, m in items:
        f = d / "probe.csv.gz"
        if not f.exists():
            continue
        n, bad, first, last = collections.Counter(), collections.Counter(), None, None
        err, ms = collections.Counter(), collections.defaultdict(list)
        for x in rows_of(f):
            t = int(x["sent_ms"])
            first, last = t if first is None else min(first, t), t if last is None else max(last, t)
            n[x["kind"]] += 1
            ms[x["kind"]].append(float(x["ms"]))
            if x["ok"] != "1":
                bad[x["kind"]] += 1
                err[x["error"] or x["status"]] += 1
        total, failed = sum(n.values()), sum(bad.values())
        want = int(m["settings"]["rps"] * m["settings"]["seconds"])
        missing = want - total
        rate = (total - failed) / want * 100
        out += table(["원본", "예정", "실제", "기록 없음", "실패", "성공률(예정 기준)", "기간", "99.9% 판정"],
                     [[link(d), want, total, missing, failed, f"{rate:.4f}%", f"{(last - first) / 3600000:.2f}시간", "달성" if rate >= 99.9 and (last - first) / 1000 >= m["settings"]["seconds"] - 10 else "미달"]])
        out += table(["종류", "요청", "실패", "p50 ms", "p95 ms"], [[k, n[k], bad[k], num(percentile(ms[k], 50)), num(percentile(ms[k], 95))] for k in sorted(n)])
        out += ["실패 이유: " + (", ".join(f"{k} {v}" for k, v in err.most_common()) or "없음"), ""]
        note = d / "note.txt"  # 실행 중 생긴 일. 사람이 쓴 설명이며 숫자는 위 표가 원본에서 계산한다
        if note.exists():
            out += ["참고: " + " ".join(note.read_text(encoding="utf-8").split()), ""]
    return ["기록이 없는 요청도 실패로 센다. 24시간 결과이며 월 가용성이 아니다.", ""] + out if out else []


def t7(items):
    body = []
    for d, m in items:
        x = json.loads((d / "result.json").read_text(encoding="utf-8"))
        for k, name in (("complete", "끝까지 받음"), ("aborted", "중간에 끊음(참고)")):
            v = x[k]
            judge = ("달성" if v["error_percent"] <= 1 else "미달") if k == "complete" else "-"
            body.append([name, f"{v['received_bytes']:,}", f"{v['billed_bytes']:,}", v["bill_download_gb"], f"{v['error_percent']}%", judge, link(d)])
    return ["목표: 오차 1% 이하(끝까지 받은 다운로드). 본문 바이트만 비교한다. 중간에 끊으면 서버가 이미 보낸 양과 받은 양이 다르다.", ""] + table(["경우", "받은 바이트", "청구 바이트", "청구 GB", "오차", "판정", "원본"], body) if body else []


def t8(items):
    body = []
    for label, t in (("평시", "T8"), ("T1", "T1"), ("T2", "T2")):
        for d, m in runs(t):
            mt = metrics(d)
            for node in ("web-1", "web-2", "data-1", "data-2", "ops"):
                row = []
                for name in ("cpu", "cpu_steal", "memory", "disk"):
                    v = node_values(mt, name).get(node, [])
                    row += [f"{sum(v) / len(v) * 100:.0f} / {max(v) * 100:.0f}%" if v else "-"]
                for name in ("net_in_bytes", "net_out_bytes", "disk_write_bytes"):
                    v = node_values(mt, name).get(node, [])
                    row += [f"{max(v) / 1e6:.1f}" if v else "-"]
                if any(x != "-" for x in row):
                    body.append([label, m["settings"].get("note", ""), node, *row, link(d)])
    return table(["구간", "조건", "VM", "CPU 평균/최대", "steal 평균/최대", "메모리 평균/최대", "디스크 평균/최대", "받음 최대 MB/s", "보냄 최대 MB/s", "디스크 쓰기 최대 MB/s", "원본"], body) if body else []


TITLES = {
    "T1": "목록 API 부하", "T2": "10 MB 업로드", "T3": "공유 다운로드 캐시", "T4": "VM 정지와 중단 시간",
    "T5": "시점 복구", "T6": "24시간 SLO", "T7": "청구 정확도", "T8": "자원 사용량",
}


def main():
    out = ["# 측정 결과", "", "`python tests/measure/report.py`가 evidence의 원본에서 만든다. **손으로 고치지 않는다.** 시각은 한국 시간이다.", ""]
    for t, title in TITLES.items():
        items = list(runs(t))
        out += [f"## {t}. {title}", ""]
        body = globals()[t.lower()](items)
        out += body or ["측정하지 않음.", ""]
        if items:
            out += ["실행 조건:", ""] + conditions(items)
    text = "\n".join(out).rstrip() + "\n"
    (ROOT / "docs" / "measurements.md").write_text(text, encoding="utf-8", newline="\n")
    print(f"docs/measurements.md {len(text)} chars")


if __name__ == "__main__":
    main()
    sys.exit(0)
