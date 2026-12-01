import datetime
import os
import statistics
import time
from zoneinfo import ZoneInfo

import httpx
import pytest

from conftest import Api, Team, load, public, record, save, secrets, sha, sql, timed


@pytest.mark.base
def test_prepare_primary():
    t = Team()
    fid, data = t.file(50_000)
    revoked = t.api.link(fid)
    t.api.delete(f"/api/links/{revoked['id']}")
    under, over = Team(download=10_000_000), Team(download=10_000_000)
    uf, ud = under.file(2_000_000)
    of, _ = over.file(1000)
    sql("INSERT INTO usage_download VALUES (%s, %s, NULL, 10000000, now())", secrets.token_hex(16), over.id)
    save("primary", {
        "month": month(),
        "token": t.token, "email": t.email, "pw": t.pw, "file": fid, "sha": sha(data), "link": t.api.link(fid)["path"],
        "limited": t.api.link(fid, max_downloads=5)["path"], "revoked": revoked["path"],
        "under": under.api.link(uf)["path"], "under_sha": sha(ud), "under_token": under.token, "under_file": uf,
        "over": over.api.link(of)["path"], "over_token": over.token, "over_file": of,
    })
    time.sleep(1)  # 비동기 복제가 따라올 시간


def month():
    return datetime.datetime.now(ZoneInfo("Asia/Seoul")).strftime("%Y-%m")


def wait_status(writable, limit=20):
    t0 = time.monotonic()
    while time.monotonic() - t0 < limit:
        try:
            if all(httpx.get(a + "/readyz", timeout=10).json().get("writable") is writable for a in os.environ["APIS"].split(",")):
                return time.monotonic() - t0
        except (httpx.HTTPError, ValueError):
            pass
        time.sleep(0.2)
    pytest.fail(f"apis did not become writable={writable}")


def check_degraded(label):
    d = load("primary")
    # 월이 바뀌면 다운로드 사용량이 0부터 다시 시작하므로 상한 초과 팀을 확인할 수 없다.
    assert d["month"] == month(), "month changed during the run; run again"
    a = Api(d["token"])
    # 직후 요청도 실패로 숨기지 않고 시간을 기록한다.
    first, s = timed(lambda: public(d["link"]))
    record(f"{label}_first_share", {"status": first.status_code, "seconds": round(s, 2)})
    record(f"{label}_detected_seconds", round(wait_status(False), 1))

    r = a.get("/api/files")
    assert r.status_code == 200 and d["file"] in [f["id"] for f in r.json()["files"]]
    assert sha(a.get(f"/api/files/{d['file']}/content").content) == d["sha"]
    times = []
    for _ in range(20):
        r, s = timed(lambda: public(d["link"]))
        assert r.status_code == 200 and sha(r.content) == d["sha"]
        times.append(s)
    record(f"{label}_share_seconds", {"median": round(statistics.median(times), 3), "max": round(max(times), 3)})
    assert max(times) < 1.5, "requests must not wait for the write connection timeout"  # C9

    r, s = timed(lambda: public(d["limited"]))
    assert r.status_code == 503 and r.content == b"" and s < 1.5
    r, s = timed(lambda: a.up(b"x"))
    assert r.status_code == 503 and s < 1.5
    assert public(d["revoked"]).status_code == 410
    assert Api().post("/api/auth/register", json={"email": f"{secrets.token_hex(5)}@test.invalid", "password": "x" * 12}).status_code == 503
    assert a.delete(f"/api/files/{d['file']}").status_code == 503
    assert Api().post("/api/auth/login", json={"email": d["email"], "password": d["pw"]}).status_code == 200
    assert public("/readyz").status_code == 200 and public("/healthz").status_code == 200

    # 상한 팀[A11]
    r, s = timed(lambda: public(d["under"]))
    assert r.status_code == 200 and sha(r.content) == d["under_sha"]
    record(f"{label}_capped_2MB_seconds_at_1MBps", round(s, 2))
    assert s > 1.0, "capped team must be slowed down"
    r, s = timed(lambda: Api(d["under_token"]).get(f"/api/files/{d['under_file']}/content"))
    assert r.status_code == 200 and s > 1.0
    r = public(d["over"])
    assert r.status_code == 429 and r.content == b""
    assert Api(d["over_token"]).get(f"/api/files/{d['over_file']}/content").status_code == 429


@pytest.mark.paused
def test_primary_not_responding():
    check_degraded("paused")


@pytest.mark.resumed
def test_primary_back():
    record("resumed_writable_seconds", round(wait_status(True), 1))
    d = load("primary")
    assert Api(d["token"]).up(b"after resume").status_code == 201
    assert public(d["limited"]).status_code == 200


@pytest.mark.primary_down
def test_primary_stopped():
    check_degraded("stopped")


@pytest.mark.promoted
def test_after_promotion():
    record("promoted_writable_seconds", round(wait_status(True), 1))
    d = load("primary")
    a = Api(d["token"])
    r = a.up(b"after promotion")
    assert r.status_code == 201, r.text
    assert a.get(f"/api/files/{r.json()['id']}/content").content == b"after promotion"
    assert public(d["limited"]).status_code == 200
    assert public(d["revoked"]).status_code == 410
    assert a.delete(f"/api/files/{d['file']}").status_code == 204
    assert public(d["link"]).status_code == 410


@pytest.mark.promoted
def test_bytes_during_outage_are_metered():
    """Primary가 없던 동안 상한 팀이 받은 전송량[A11]. 일시 정지와 중단에서 각각 공유 1회, 다운로드 1회(2 MB)"""
    d = load("primary")
    q = "SELECT coalesce(sum(u.bytes), 0)::bigint, count(*) FROM usage_download u JOIN files f ON f.team_id = u.team_id WHERE f.id = %s"
    end = time.monotonic() + 40
    while time.monotonic() < end and sql(q, d["under_file"])[0] != (8_000_000, 4):
        time.sleep(1)
    assert sql(q, d["under_file"])[0] == (8_000_000, 4)
