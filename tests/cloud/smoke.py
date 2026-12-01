"""실제 주소에 업로드, 다운로드, 링크 폐기를 시험한다. 표준 라이브러리만 쓴다.

사용법:
  python tests/cloud/smoke.py 주소              전체 시험
  python tests/cloud/smoke.py 주소 put 파일     파일과 링크를 만들고 확인 정보를 저장
  python tests/cloud/smoke.py 주소 get 파일     저장한 정보로 다시 내려받아 비교 (장애 시험용)
  python tests/cloud/smoke.py 주소 write        새 업로드 1회만 시도하고 상태 코드를 출력
  python tests/cloud/smoke.py 주소 big 개수     100 MB 파일을 동시에 업로드

무작위 시험 계정(example.invalid)을 만든다. 주소와 토큰은 출력하지 않는다.
저장 파일에는 링크 토큰이 있으므로 저장소 밖에 둔다.
"""
import collections
import concurrent.futures
import hashlib
import http.client
import json
import secrets
import ssl
import sys
import time

HOST = sys.argv[1]
MODE = sys.argv[2] if len(sys.argv) > 2 else "all"
CTX = ssl.create_default_context()
CTX.check_hostname = False
CTX.verify_mode = ssl.CERT_NONE  # 자체 서명 인증서
results = []


def call(method, path, body=None, token=None, headers=None, timeout=60):
    h = dict(headers or {})
    if token:
        h["Authorization"] = f"Bearer {token}"
    if isinstance(body, dict):
        body = json.dumps(body).encode()
        h["Content-Type"] = "application/json"
    conn = http.client.HTTPSConnection(HOST, 443, timeout=timeout, context=CTX)
    try:
        conn.request(method, path, body, h)
        r = conn.getresponse()
        return r.status, r.read(), r.headers
    finally:
        conn.close()


def api(*a, **kw):
    s, b, _ = call(*a, **kw)
    return s, (json.loads(b) if b else {})


def check(name, ok, detail=""):
    results.append(ok)
    print(("ok   " if ok else "FAIL ") + name, detail if not ok else "")


def team():
    email, pw = f"smoke-{secrets.token_hex(8)}@example.invalid", secrets.token_hex(16)
    s, _ = api("POST", "/api/auth/register", {"email": email, "password": pw})
    assert s == 201, f"register {s}"
    s, b = api("POST", "/api/auth/login", {"email": email, "password": pw})
    assert s == 200, f"login {s}"
    s, b = api("POST", "/api/teams", {"name": "smoke"}, b["token"])
    assert s == 201, f"team {s}"
    return b["token"]


def upload(token, data, name="smoke.bin"):
    return api("POST", f"/api/files?name={name}", data, token)


def link(token, file_id, **kw):
    s, b = api("POST", f"/api/files/{file_id}/links", kw, token)
    assert s == 201, f"link {s}"
    return b


def share(path):
    return call("GET", path)


def full():
    a, b = team(), team()
    data = secrets.token_bytes(1_000_000)
    s, f = upload(a, data)
    check("upload 1 MB", s == 201, s)
    check("stored checksum", f.get("sha256") == hashlib.sha256(data).hexdigest())
    s, got, _ = call("GET", f"/api/files/{f['id']}/content", token=a)
    check("download by owner", s == 200 and got == data, s)
    s, _, _ = call("GET", f"/api/files/{f['id']}/content", token=b)
    check("other team gets 404", s == 404, s)
    s, _, _ = call("GET", f"/api/files/{f['id']}/content")
    check("no token gets 401", s == 401, s)

    ln = link(a, f["id"])
    seen = []
    for _ in range(8):  # web 두 대에 캐시가 따로 있다
        s, got, h = share(ln["path"])
        seen.append(h.get("X-Cache-Status"))
        check("shared download", s == 200 and got == data, s)
    check("cache MISS then HIT", seen[0] == "MISS" and "HIT" in seen, seen)
    s, _, _ = call("DELETE", f"/api/links/{ln['id']}", token=a)
    check("revoke link", s == 204, s)
    codes = [share(ln["path"])[0] for _ in range(8)]
    check("revoked link denied even when cached", codes == [410] * 8, codes)

    ln = link(a, f["id"], max_downloads=1)
    codes = [share(ln["path"])[0] for _ in range(3)]
    check("one-time link", codes == [200, 410, 410], codes)
    s, _, _ = share("/s/" + secrets.token_urlsafe(32))
    check("unknown link gets 404", s == 404, s)
    for path in ("/internal/share-check", f"/internal/blob/{f['id']}"):
        s, _, _ = call("GET", path, headers={"X-Internal-Key": "x"})
        check("internal path hidden", s == 404, s)
    s, b2 = api("GET", "/api/usage", token=a)
    check("usage shows stored bytes", s == 200 and b2["storage_bytes"] == len(data), b2)


def put(path):
    token = team()
    data = secrets.token_bytes(3_000_000)
    s, f = upload(token, data)
    assert s == 201, f"upload {s}"
    info = {"path": link(token, f["id"])["path"], "sha256": hashlib.sha256(data).hexdigest()}
    with open(path, "w", encoding="utf-8") as fh:
        json.dump(info, fh)
    print("ok   saved")


def get(path):
    info = json.load(open(path, encoding="utf-8"))
    codes, bad = [], 0
    for _ in range(6):
        s, got, _ = share(info["path"])
        codes.append(s)
        bad += s == 200 and hashlib.sha256(got).hexdigest() != info["sha256"]
    check("saved file readable", codes == [200] * 6 and not bad, codes)


def write():
    try:
        token = team()
        print("write", upload(token, secrets.token_bytes(100_000))[0])
    except AssertionError as e:
        print("write", e)


def big(n):
    token = team()
    data = secrets.token_bytes(100_000_000)

    def one(i):
        try:
            return call("POST", f"/api/files?name=big{i}.bin", data, token, timeout=180)[0]
        except OSError:  # 다 보내기 전에 서버가 거절하면 응답을 읽지 못하고 끊긴 것으로 보일 수 있다
            return "cut"

    t0 = time.monotonic()
    with concurrent.futures.ThreadPoolExecutor(n) as ex:
        codes = list(ex.map(one, range(n)))
    print("codes", dict(collections.Counter(map(str, codes))), f"seconds={time.monotonic() - t0:.1f}")
    check("big uploads accepted or refused cleanly", set(codes) <= {201, 503, "cut"} and 201 in codes, codes)


if MODE == "all":
    full()
elif MODE == "big":
    big(int(sys.argv[3]))
elif MODE == "put":
    put(sys.argv[3])
elif MODE == "get":
    get(sys.argv[3])
else:
    write()
if results:
    print(f"passed={sum(results)} failed={len(results) - sum(results)}")
sys.exit(0 if all(results) else 1)
