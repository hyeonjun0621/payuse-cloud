"""S4 모의 사고 도구 (ops에서 실행, 내 서비스 VIP만 대상). 파이썬 표준 라이브러리만 쓴다.

사용법: python3 s4.py 주소 target.json 명령 [인자]
  key-new 키파일          시험 팀 API 키를 새로 만들어 키파일(0600)에 쓴다. 키 ID만 출력한다
  key-check 키파일        그 키로 목록 요청. 상태 코드 출력 (폐기 뒤 401이어야 함)
  key-revoke 키ID         키 폐기
  link-new 링크파일       첫 파일에 만료·횟수 지정 없이 링크를 만든다. id, expires_at만 출력(토큰은 파일에만)
  link-check 링크파일     링크로 한 번 요청. 상태 코드 출력 (폐기 뒤 410이어야 함)
  link-revoke 링크파일    링크 폐기
  limit 바이트            시험 팀 다운로드 상한 설정 (S4 개선의 팀 상한)
  usage                   사용량과 이번 달 청구 (JSON)
  abuse 링크파일 out.csv --rps 4 --max-req 300 --max-bytes 3000000000 --seconds 600 --stop-file 파일
                          같은 링크를 정해진 속도로 계속 받는다. 상한 중 먼저 닿는 것에서 멈춘다
"""
import argparse
import base64
import concurrent.futures
import json
import os
import sys
import threading
import time

from common import api, call, load, save_private

base, target, cmd, *rest = sys.argv[1:]
t = load(target)
auth = {"Authorization": f"Bearer {t['token']}"}


def team_id():
    payload = t["token"].split(".")[1]
    return json.loads(base64.urlsafe_b64decode(payload + "=" * (-len(payload) % 4)))["team"]


if cmd == "key-new":
    k = api(base, "POST", "/api/keys", None, auth)
    save_private(rest[0], {"id": k["id"], "key": k["key"]})
    with open(rest[0] + ".txt", "w", encoding="utf-8") as fh:  # leak_test.sh가 읽는 값 한 줄
        fh.write(k["key"])
    os.chmod(rest[0] + ".txt", 0o600)
    print(json.dumps({"key_id": k["id"]}))
elif cmd == "key-check":
    s = call(base, "GET", "/api/files", None, {"X-Api-Key": load(rest[0])["key"]})[0]
    print(json.dumps({"status": s}))
elif cmd == "key-revoke":
    s = call(base, "DELETE", f"/api/keys/{rest[0]}", None, auth)[0]
    print(json.dumps({"status": s}))
elif cmd == "link-new":
    x = api(base, "POST", f"/api/files/{t['files'][0]['id']}/links", {}, auth)
    save_private(rest[0], {"id": x["id"], "path": x["path"], "size": t["files"][0]["size"]})
    print(json.dumps({"link_id": x["id"], "expires_at": x["expires_at"], "max_downloads": x["max_downloads"]}))
elif cmd == "link-check":
    s = call(base, "GET", load(rest[0])["path"], None, {}, 30)[0]
    print(json.dumps({"status": s}))
elif cmd == "link-revoke":
    s = call(base, "DELETE", f"/api/links/{load(rest[0])['id']}", None, auth)[0]
    print(json.dumps({"status": s}))
elif cmd == "limit":
    print(json.dumps(api(base, "PATCH", f"/api/teams/{team_id()}/limits", {"download_limit": int(rest[0])}, auth)))
elif cmd == "usage":
    u = api(base, "GET", "/api/usage", None, auth)
    b = api(base, "GET", "/api/bill", None, auth)
    print(json.dumps({"usage": u, "bill": b}, default=str))
elif cmd == "abuse":
    p = argparse.ArgumentParser()
    p.add_argument("link")
    p.add_argument("out")
    p.add_argument("--rps", type=float, default=4)
    p.add_argument("--max-req", type=int, default=300)
    p.add_argument("--max-bytes", type=int, default=3_000_000_000)
    p.add_argument("--seconds", type=float, default=600)
    p.add_argument("--stop-file", default="")
    a = p.parse_args(rest)
    link = load(a.link)
    lock, got = threading.Lock(), {"bytes": 0, "n": 0}
    fh = open(a.out, "w", encoding="utf-8", newline="\n")
    fh.write("seq,sent_ms,status,bytes,ms\n")

    def one(seq):
        sent, t0 = time.time(), time.perf_counter()
        try:
            s, body, _, _ = call(base, "GET", link["path"], None, {}, 30)
            n = len(body)
        except Exception:
            s, n = 0, 0
        with lock:
            got["bytes"] += n
            fh.write(f"{seq},{sent * 1000:.0f},{s},{n},{(time.perf_counter() - t0) * 1000:.1f}\n")
            fh.flush()

    began, why = time.monotonic(), "seconds"
    with concurrent.futures.ThreadPoolExecutor(8) as ex:
        for seq in range(a.max_req):
            if a.stop_file and os.path.exists(a.stop_file):
                why = "stop-file"
                break
            with lock:
                if got["bytes"] >= a.max_bytes:
                    why = "max-bytes"
                    break
            if time.monotonic() - began >= a.seconds:
                break
            ex.submit(one, seq)
            time.sleep(max(0.0, began + (seq + 1) / a.rps - time.monotonic()))
        else:
            why = "max-req"
    fh.close()
    print(json.dumps({"stopped_by": why, "bytes": got["bytes"], "seconds": round(time.monotonic() - began, 1)}))
else:
    raise SystemExit(f"unknown command {cmd}")
