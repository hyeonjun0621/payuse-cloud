"""S4 기록 폴더에서 scenarios/S4/timeline.md를 만든다. 사용법: python scenarios/S4/make_timeline.py

숫자를 손으로 고치지 않는다. 시각은 marks.csv(ops 시계, leak/marks.csv는 PC 시계)에서,
알림 첫 기록은 logs.txt의 Prometheus ALERTS 줄에서, 응답 수는 abuse.csv와 logs.txt에서 가져온다.
"""
import collections
import csv
import datetime
import json
import pathlib
import re

ROOT = pathlib.Path(__file__).resolve().parents[2]
EV = ROOT / "evidence" / "S4"
KST = datetime.timezone(datetime.timedelta(hours=9))
RUNS = {  # 이름: 폴더
    "개선 전": "20261205-011520-before",
    "개선 후": "20261205-040716-after",
    "개선 후 출발지 차단 재확인": "20261205-043628-after-source",
}
NOTES = {
    "20261205-011520-before": "출발지 차단이 막히지 않은 것은 시험 스크립트의 규칙이 ufw에 들어가지 않았기 때문이다"
    "(이미 있는 'ops → any 443 허용'과 조건이 같아 `Skipping inserting existing rule`, ai-log 57). 서비스의 결함이 아니다.",
    "20261205-040716-after": "같은 날 02:00에 시작한 첫 개선 후 실행(evidence/S4/20261205-020052-after)은 캡처 단계에서 약 2시간 멈춰 "
    "시험 계정 토큰(1시간)이 만료돼 중단하고 처음부터 다시 실행했다(ai-log 58). 출발지 차단은 개선 전과 같은 이유로 막히지 않았고, "
    "규칙을 고쳐 아래 재확인 실행으로 따로 확인했다. 429는 팀 다운로드 상한(1 GB) 초과 응답이다(app/payuse/files.py, shares.py).",
}
LABEL = {
    "key_commit": "더미 키를 별도 저장소에 커밋 (사고 시작)", "key_detected": "gitleaks 발견", "key_revoked": "키 폐기",
    "key_blocked": "폐기한 키로 요청 → 401", "team_limit_set": "시험 팀 다운로드 상한 1 GB (대응 절차)",
    "abuse_start": "공유 링크 대량 다운로드 시작 (사고 시작)", "link_detected": "LinkAbuse firing 확인 (스크립트)",
    "link_not_detected": "LinkAbuse 10분 동안 firing 없음", "link_revoked": "링크 폐기", "link_blocked": "폐기한 링크 → 410",
    "source_blocked": "출발지 차단 규칙 추가", "source_block_verified": "ops에서 443 연결 실패 확인", "source_unblocked": "출발지 차단 규칙 제거",
    "service_reachable_again": "ops에서 VIP 다시 연결됨", "abuse_stop": "대량 다운로드 도구 종료",
    "probe_4444": "web-1 → ops:4444 연결 시도 1회 (사고 시작)", "probe_4444_alerted": "120초 뒤 ufw 알림 firing 확인",
    "probe_4444_not_alerted": "120초 뒤 ufw 알림 없음",
}


def t(ms):
    return datetime.datetime.fromtimestamp(ms / 1000, KST).strftime("%H:%M:%S")


def read_marks(path, src):
    if not path.exists():
        return []
    return [(int(v), k, src) for k, v in (line.strip().split(",") for line in open(path, encoding="utf-8") if line.strip())]


def section(name, folder):
    d = EV / folder
    meta = json.loads((d / "meta.json").read_text(encoding="utf-8"))
    ver = next(iter(meta["nodes"].values()))["version"].split()[0]
    clock = max(n.get("clock_error_ms", 0) for n in meta["nodes"].values())
    marks = read_marks(d / "leak" / "marks.csv", "leak/marks.csv")
    seen = {k for _, k, _ in marks}
    marks += [m for m in read_marks(d / "marks.csv", "marks.csv") if m[1] not in seen]
    logs = (d / "logs.txt").read_text(encoding="utf-8") if (d / "logs.txt").exists() else ""
    day = datetime.datetime.fromtimestamp(meta["start_epoch"], datetime.timezone.utc).date()
    for m in re.finditer(r"^(\w+) \S* ?first (\d\d):(\d\d):(\d\d)Z", logs, re.M):
        at = datetime.datetime(day.year, day.month, day.day, int(m[2]), int(m[3]), int(m[4]), tzinfo=datetime.timezone.utc)
        marks.append((int(at.timestamp() * 1000), f"alert:{m[1]}", "logs.txt (Prometheus ALERTS)"))
    marks.sort()
    out = [f"## {name}", "", f"태그 {ver}, 기록 [evidence/S4/{folder}](../../evidence/S4/{folder}). 서버 시계와 PC의 차이 최대 {clock} ms.", "",
           "| 시각 (KST) | 일 | 출처 |", "|---|---|---|"]
    for ms, k, src in marks:
        label = f"Prometheus {k[6:]} 첫 기록 (1분 단위)" if k.startswith("alert:") else LABEL.get(k, k)
        out.append(f"| {t(ms)} | {label} | {src} `{k}` |")
    m = dict((k, ms) for ms, k, _ in marks)
    facts = []
    if "key_commit" in m and "key_detected" in m:
        facts.append(f"키: 커밋 → 발견 {(m['key_detected'] - m['key_commit']) / 1000:.1f}초, 발견 → 401 확인 {(m['key_blocked'] - m['key_detected']) / 1000:.1f}초 (leak 시각은 PC 시계)")
    if (d / "abuse.csv").exists():
        rows = list(csv.DictReader(open(d / "abuse.csv", encoding="utf-8")))
        t0 = int(rows[0]["sent_ms"])
        ok = [int(r["sent_ms"]) for r in rows if r["status"] == "200"]
        cnt = collections.Counter(r["status"] for r in rows)
        sent = sum(int(r["bytes"]) for r in rows if r["status"] == "200")
        first_bad = next((int(r["sent_ms"]) for r in rows if r["status"] != "200"), None)
        facts.append("대량 다운로드: 요청 " + ", ".join(f"{s} {n}회" for s, n in sorted(cnt.items())) + f", 받은 바이트 {sent:,}"
                     + f", 마지막 200은 첫 요청 {(ok[-1] - t0) / 1000:.1f}초 뒤" + (f", 첫 거절은 {(first_bad - t0) / 1000:.1f}초 뒤" if first_bad else "") + " (abuse.csv)")
        if "link_detected" in m:
            facts.append(f"링크: 시작 → LinkAbuse 확인 {(m['link_detected'] - m['abuse_start']) / 1000:.0f}초, 시작 → 410 {(m['link_blocked'] - m['abuse_start']) / 1000:.0f}초")
    for line in logs.splitlines():
        if line.startswith("{") and "}" in line:
            prev = logs.splitlines()[logs.splitlines().index(line) - 1]
            facts.append(f"{prev.strip('= ').strip()}: {line}")
    ufw = collections.Counter(re.findall(r"^\S+ (\S+?)-pu01 kernel: \[UFW (\w+)\] IN=(\S*) OUT=(\S*)", logs, re.M))
    for (node, act, i, o), n in sorted(ufw.items()):
        facts.append(f"ufw {node}: {'나가는' if o else '들어오는'} 연결 {act} {n}줄 (logs.txt, 4444 SYN 재전송 포함)")
    if (d / "probe-4444.txt").exists():
        facts.append(f"4444 시도 결과: `{(d / 'probe-4444.txt').read_text(encoding='utf-8').strip()}` (124는 3초 제한에 걸림)")
    if (d / "link.json").exists():
        facts.append(f"만든 링크의 만료: {json.loads((d / 'link.json').read_text(encoding='utf-8'))['expires_at'] or '없음'} (link.json, UTC)")
    if (d / "usage.json").exists():
        u = json.loads((d / "usage.json").read_text(encoding="utf-8"))
        facts.append(f"계량·청구: 이번 달 다운로드 {u['usage']['download_bytes_month']:,}바이트, 팀 상한 {u['usage']['download_limit']}, "
                     f"청구 {u['bill']['total']} (예시 단가) (usage.json)")
    if (d / "source-block.txt").exists():
        sb = (d / "source-block.txt").read_text(encoding="utf-8")
        ins = re.findall(r"^(web-\d) insert to (\S+): (.+)$", sb, re.M)
        cur = re.findall(r"^(192\.168\.10\.\d+) (\d{3}) .*?exit=(\d+)", sb, re.M)
        facts.append("출발지 차단 규칙: " + ("; ".join(f"{w} → {dst} {r}" for w, dst, r in ins) if ins else "넣은 결과 기록 없음")
                     + ". ops에서 연결: " + ", ".join(f"{h} {c} (exit {e})" for h, c, e in cur) + " (source-block.txt)")
    out += [""] + [f"- {f}" for f in facts]
    if folder in NOTES:
        out += ["", "참고: " + NOTES[folder]]
    return out + [""]


def main():
    out = ["# S4 타임라인", "", "`python scenarios/S4/make_timeline.py`가 evidence/S4의 원본에서 만든다. **손으로 고치지 않는다.**",
           "Prometheus 알림 첫 기록은 1분 간격 기록이라 실제 firing보다 최대 1분 늦을 수 있다. 캡처는 각 폴더의 png로 본다.", ""]
    for name, folder in RUNS.items():
        out += section(name, folder)
    text = "\n".join(out).rstrip() + "\n"
    (ROOT / "scenarios" / "S4" / "timeline.md").write_text(text, encoding="utf-8", newline="\n")
    print(f"scenarios/S4/timeline.md {len(text)} chars")


if __name__ == "__main__":
    main()
