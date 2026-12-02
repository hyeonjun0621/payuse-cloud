"""측정 도구가 함께 쓰는 부분. 파이썬 표준 라이브러리만 쓴다(ops에 설치하지 않는다).

대상 정보(target.json)에는 시험 계정의 토큰이 있으므로 evidence에 복사하지 않는다.
"""
import http.client
import json
import os
import secrets
import ssl
import time
import urllib.parse

CTX = ssl.create_default_context()
CTX.check_hostname = False
CTX.verify_mode = ssl.CERT_NONE  # 자체 서명 인증서


def connect(base, timeout):
    u = urllib.parse.urlsplit(base)
    if u.scheme == "https":
        return http.client.HTTPSConnection(u.hostname, u.port or 443, timeout=timeout, context=CTX)
    return http.client.HTTPConnection(u.hostname, u.port or 80, timeout=timeout)


def call(base, method, path, body=None, headers=None, timeout=30):
    """(상태, 본문, 헤더, 첫 바이트까지 ms)"""
    h = dict(headers or {})
    if isinstance(body, dict):
        body = json.dumps(body).encode()
        h["Content-Type"] = "application/json"
    conn = connect(base, timeout)
    try:
        t0 = time.perf_counter()
        conn.request(method, path, body, h)
        r = conn.getresponse()
        first = (time.perf_counter() - t0) * 1000
        return r.status, r.read(), r.headers, first
    finally:
        conn.close()


def api(base, method, path, body=None, headers=None):
    s, b, _, _ = call(base, method, path, body, headers)
    if s not in (200, 201, 204):
        raise SystemExit(f"{method} {path.split('?')[0]} -> {s}")
    return json.loads(b) if b else {}


def new_team(base):
    """새 시험 팀의 관리자 토큰 헤더"""
    email, pw = f"measure-{secrets.token_hex(8)}@example.invalid", secrets.token_hex(16)
    api(base, "POST", "/api/auth/register", {"email": email, "password": pw})
    t = api(base, "POST", "/api/auth/login", {"email": email, "password": pw})["token"]
    t = api(base, "POST", "/api/teams", {"name": "measure"}, {"Authorization": f"Bearer {t}"})["token"]
    return {"Authorization": f"Bearer {t}"}


def load(path):
    with open(path, encoding="utf-8") as f:
        return json.load(f)


def save_private(path, data):
    fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        json.dump(data, f)
