"""계량 빠짐 확인 (S1). 부하 도구가 받은 공유 다운로드 바이트와 서비스가 계량한 이번 달 다운로드 바이트를 비교한다.

사용법: python3 meter_check.py 주소 target.json probe.csv [더 볼 probe.csv ...]
- 시험 팀은 prep.py가 새로 만든 팀이라, 이 팀의 다운로드는 모두 부하 도구가 보낸 것이다.
- 응답 200으로 받은 바이트를 센다(도중에 끊긴 응답도 nginx가 보낸 만큼 과금하므로 함께 센다).
- 결과는 JSON 한 줄. missing_bytes가 양수면 계량에서 빠진 것이다.
"""
import csv
import json
import os
import sys

from common import api, load

base, target, *probes = sys.argv[1:]
t = load(target)
sent, ok_count = 0, 0
for path in probes:
    with open(path, encoding="utf-8") as fh:
        for r in csv.DictReader(fh):
            if r["kind"] == "share" and r["status"] == "200":
                sent += int(r["bytes"])
                ok_count += r["ok"] == "1"
# /api/usage는 로그인 사용자만 된다(API 키는 403). prep.py가 만든 토큰은 1시간 유효
if os.environ.get("METERED"):  # 토큰이 만료돼 API로 못 볼 때 DB에서 같은 계산식(quota.DOWNLOAD)으로 구한 값 (ai-log 55)
    metered = int(os.environ["METERED"])
else:
    metered = api(base, "GET", "/api/usage", None, {"Authorization": f"Bearer {t['token']}"})["download_bytes_month"]
size = t["links"][0]["size"] if t.get("links") else 0
print(json.dumps({"probe_share_bytes": sent, "probe_share_ok": ok_count, "metered_bytes": metered,
                  "missing_bytes": sent - metered, "missing_requests": round((sent - metered) / size, 1) if size else None}))
