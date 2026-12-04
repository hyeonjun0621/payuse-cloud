"""S1 기록 폴더 4개에서 scenarios/S1/timeline.md를 만든다. 사용법: python scenarios/S1/make_timeline.py

숫자를 손으로 고치지 않는다. 시각은 marks.csv(ops 시계)와 probe.csv(보낸 시각)에서, 중단 구간은
tests/measure/report.py의 outages(연속 성공 25번이 시작된 요청까지)로 계산한다.
"""
import collections
import csv
import datetime
import json
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tests" / "measure"))
import report  # noqa: E402

KST = datetime.timezone(datetime.timedelta(hours=9))
RUNS = {  # 이름: (폴더, 종류)
    "개선 전 본 실행": ("20261204-204909-before", "run"),
    "개선 후 본 실행": ("20261204-232455-after", "run"),
    "개선 전 web-2 재생성": ("20261204-221424-before-web2", "web2"),
    "개선 후 web-2 재생성": ("20261204-234959-after-web2", "web2"),
}
NOTES = {  # 표 아래에 붙이는 설명. 측정값이 아니라 실행 중 생긴 일이다
    "20261204-204909-before": "계량 확인 도구가 /api/usage를 API 키로 불러 403으로 멈춤. 고친 뒤 resume_tail.sh로 마무리(ai-log 54).",
    "20261204-234959-after-web2": "web-2 정지 뒤 다시 만들기까지 47분이 걸려 시험 계정 토큰(1시간)이 만료되고 계량 확인이 401로 멈춤. "
    "Primary DB에서 /api/usage와 같은 계산식으로 계량값을 읽어 비교(meter-from-db.txt, ai-log 55). 부하 도구는 50분 상한으로 00:41에 끝남.",
}
LABEL = {
    "load_start": "부하 시작 (5 RPS)", "stop_pressed": "web-1, data-1 강제 정지 (사용자)", "stopped_seen": "콘솔에서 Stopped 확인 (사용자)",
    "read_checked": "읽기(share, list) 정상 확인", "promote_start": "data-2 승격 시작 (사용자 확인)", "promoted": "승격 완료",
    "db_write_ok": "링크 만들기(DB 쓰기) 연속 성공", "upload_ok": "업로드 연속 성공", "upload_timeout": "업로드 15분 안에 회복 안 됨",
    "web1_start": "web-1 Start (사용자)", "web1_running": "web-1 Running (사용자)", "data1_start": "data-1 Start (사용자)",
    "data1_running": "data-1 Running (사용자)", "rejoined": "data-1 새 Standby로 재합류", "recovered": "모든 요청 종류 연속 성공",
    "load_stop": "부하 정지", "meter_checked": "계량 비교", "web2_stop": "web-2 강제 정지 (사용자)",
    "web2_replaced": "terraform으로 web-2 재생성 끝 (사용자 Enter)", "web2_ready": "새 web-2 준비",
}


def t(ms):
    return datetime.datetime.fromtimestamp(ms / 1000, KST).strftime("%H:%M:%S")


def section(name, folder, kind):
    d = ROOT / "evidence" / "S1" / folder
    marks = [(k, int(v)) for k, v in (line.strip().split(",") for line in open(d / "marks.csv", encoding="utf-8") if line.strip())]
    m = dict(marks)
    zero = m.get("stop_pressed") or m.get("web2_stop")
    meta = json.loads((d / "meta.json").read_text(encoding="utf-8"))
    ver = next(iter(meta["nodes"].values()))["version"].split()[0]
    clock = max(n.get("clock_error_ms", 0) for n in meta["nodes"].values())
    rows = list(csv.DictReader(open(d / "probe.csv", encoding="utf-8")))
    by = collections.defaultdict(list)
    for r in rows:
        by[r["kind"]].append((int(r["sent_ms"]), r["ok"] == "1"))
    meter = json.loads((d / "meter.txt").read_text(encoding="utf-8").strip().splitlines()[-1])
    out = [f"## {name}", "", f"태그 {ver}, 기록 [evidence/S1/{folder}](../../evidence/S1/{folder}), 노드 {meta['settings'].get('nodes', '')}. "
           f"서버 시계와 PC의 차이 최대 {clock} ms. 경과는 정지 순간(00:00) 기준.", "",
           "| 시각 (KST) | 경과 | 일 | 출처 |", "|---|---|---|---|"]
    for k, v in marks:
        el = (v - zero) / 1000
        sign = "-" if el < 0 else ""
        out.append(f"| {t(v)} | {sign}{int(abs(el)) // 60:02d}:{int(abs(el)) % 60:02d} | {LABEL.get(k, k)} | marks.csv `{k}` |")
    out += ["", f"요청 {len(rows)}회, 실패 {sum(r['ok'] != '1' for r in rows)}회.", "",
            "| 요청 종류 | 요청 | 실패 | 중단 구간 (첫 실패 → 연속 성공 시작, 길이) |", "|---|---|---|---|"]
    for k in sorted(by):
        v = by[k]
        spans = [f"{t(a)} → {t(b) if b else '회복 안 됨'}, {((b or v[-1][0]) - a) / 1000:.0f}초" for a, b, _ in report.outages(v)]
        out.append(f"| {k} | {len(v)} | {sum(not ok for _, ok in v)} | {'; '.join(spans) or '없음'} |")
    errs = collections.Counter((r["kind"], r["status"], r["error"] or "-") for r in rows if r["ok"] != "1")
    out += ["", "실패 내용: " + (", ".join(f"{k} {s} {e} {n}회" for (k, s, e), n in errs.most_common()) or "없음"), "",
            f"계량: 부하 도구가 받은 공유 다운로드 {meter['probe_share_bytes']:,}바이트, 서비스 계량 {meter['metered_bytes']:,}바이트, "
            f"빠짐 **{meter['missing_bytes']:,}바이트({meter['missing_requests']}건)** (meter.txt)."]
    if folder in NOTES:
        out += ["", "참고: " + NOTES[folder]]
    return out + [""]


def main():
    out = ["# S1 타임라인", "", "`python scenarios/S1/make_timeline.py`가 evidence/S1의 원본에서 만든다. **손으로 고치지 않는다.**",
           "알림이 울린 시각은 Prometheus 기록에 남기지 않아 표에 없다. 캡처(2-alerts-firing.png)로 본다.", ""]
    for name, (folder, kind) in RUNS.items():
        out += section(name, folder, kind)
    text = "\n".join(out).rstrip() + "\n"
    (ROOT / "scenarios" / "S1" / "timeline.md").write_text(text, encoding="utf-8", newline="\n")
    print(f"scenarios/S1/timeline.md {len(text)} chars")


if __name__ == "__main__":
    main()
