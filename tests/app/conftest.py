import concurrent.futures
import hashlib
import json
import os
import pathlib
import secrets
import time

import httpx
import psycopg
import pytest

BASE = os.environ["BASE"]
STATE = pathlib.Path("/state")


class Api:
    def __init__(self, token=None, key=None):
        h = {}
        if token:
            h["Authorization"] = f"Bearer {token}"
        if key:
            h["X-API-Key"] = key
        self.c = httpx.Client(base_url=BASE, headers=h, timeout=60)

    def __getattr__(self, name):
        return getattr(self.c, name)

    def up(self, data, name="a.bin", **params):
        return self.c.post("/api/files", params={"name": name, **params}, content=data)

    def link(self, file_id, **body):
        r = self.c.post(f"/api/files/{file_id}/links", json=body)
        assert r.status_code == 201, r.text
        remember(r.json()["path"].removeprefix("/s/"))
        return r.json()


def remember(token):
    with open(STATE / "tokens.txt", "a") as f:
        f.write(token + "\n")


def sha(b):
    return hashlib.sha256(b).hexdigest()


def new_user():
    email, pw = f"t{secrets.token_hex(6)}@test.invalid", secrets.token_hex(12)
    r = Api().post("/api/auth/register", json={"email": email, "password": pw})
    assert r.status_code == 201, r.text
    r = Api().post("/api/auth/login", json={"email": email, "password": pw})
    assert r.status_code == 200, r.text
    return email, pw, r.json()["token"]


class Team:
    def __init__(self, storage=None, download=None):
        self.email, self.pw, tok = new_user()
        r = Api(tok).post("/api/teams", json={"name": "team"})
        assert r.status_code == 201, r.text
        self.id, self.token = r.json()["id"], r.json()["token"]
        self.api = Api(self.token)
        if storage is not None or download is not None:
            r = self.api.patch(f"/api/teams/{self.id}/limits", json={"storage_limit": storage, "download_limit": download})
            assert r.status_code == 200, r.text

    def file(self, size=2000, name="a.bin"):
        data = secrets.token_bytes(size)
        r = self.api.up(data, name)
        assert r.status_code == 201, r.text
        return r.json()["id"], data


def public(path, **kw):
    return httpx.get(BASE + path, timeout=60, **kw)


def parallel(fn, n):
    with concurrent.futures.ThreadPoolExecutor(n) as ex:
        return [f.result() for f in [ex.submit(fn) for _ in range(n)]]


def sql(q, *a, dsn="SUPER_DSN"):
    with psycopg.connect(os.environ[dsn], autocommit=True) as c:
        cur = c.execute(q, a)
        return cur.fetchall() if cur.description else None


def timed(fn):
    t = time.perf_counter()
    r = fn()
    return r, time.perf_counter() - t


def record(key, value):
    """측정·관찰한 값을 남긴다."""
    p = STATE / "observed.json"
    d = json.loads(p.read_text()) if p.exists() else {}
    d[key] = value
    p.write_text(json.dumps(d, indent=1, ensure_ascii=False))
    print("OBSERVED", key, value)


def save(name, d):
    (STATE / f"{name}.json").write_text(json.dumps(d))


def load(name):
    return json.loads((STATE / f"{name}.json").read_text())


@pytest.fixture
def team():
    return Team()
