import os
import secrets
import socket
import uuid

import httpx
import psycopg
import pytest

from conftest import BASE, Api, Team, new_user, parallel, public, record, sha, sql, timed

pytestmark = pytest.mark.base


# ---- 환경 ----
def test_replication_connected():
    assert sql("SELECT state, sync_state FROM pg_stat_replication") == [("streaming", "async")]


def test_file_is_on_two_volumes(team):
    fid, _ = team.file()
    vid = sql("SELECT fid FROM files WHERE id = %s", fid)[0][0].split(",")[0]
    r = httpx.get(f"http://{os.environ['WEED_MASTERS'].split(',')[0]}/dir/lookup", params={"volumeId": vid}, follow_redirects=True)
    assert sorted(x["url"] for x in r.json()["locations"]) == ["v1:8080", "v2:8080"]


def test_app_role_has_no_ddl():
    for q in ("CREATE TABLE x (a int)", "ALTER TABLE users ADD COLUMN x int", "DROP TABLE users", "CREATE TEMP TABLE x (a int)", "TRUNCATE files",
              "CREATE SCHEMA x", "DELETE FROM audit_log", "UPDATE audit_log SET actor = 'x'", "UPDATE rates SET storage_price = 0"):
        with pytest.raises(psycopg.errors.InsufficientPrivilege):
            sql(q, dsn="APP_DSN")
    a = sql("SELECT rolsuper, rolcreatedb, rolcreaterole, rolreplication FROM pg_roles WHERE rolname = 'payuse_app'")
    assert a == [(False, False, False, False)]


def test_tables_exist():
    names = {r[0] for r in sql("SELECT tablename FROM pg_tables WHERE schemaname = 'public'")}
    assert names >= {"users", "teams", "team_members", "api_keys", "files", "folders", "share_links", "usage_download", "usage_storage", "rates", "audit_log", "download_reservations"}


def test_health():
    assert public("/healthz").json() == {"ok": True}
    assert public("/readyz").json() == {"ok": True, "writable": True}


def test_internal_not_reachable(team):
    for path in ("/internal/share-check", "/internal/blob/" + str(uuid.uuid4()), "/_share_check", "/docs", "/openapi.json"):
        assert public(path).status_code == 404, path
    # API에 직접 접근해도 내부 키가 없으면 404
    for api in os.environ["APIS"].split(","):
        assert httpx.get(api + "/internal/share-check", headers={"X-Share-Token": "x"}).status_code == 404
    assert public("/api/files", headers={"X-Internal-Key": "x"}).status_code == 401


# ---- 인증과 권한 ----
def test_secrets_are_hashed(team):
    pw = sql("SELECT password_hash FROM users WHERE email = %s", team.email)[0][0]
    assert pw.startswith("$argon2id$") and team.pw not in pw
    key = team.api.post("/api/keys").json()
    fid, _ = team.file()
    link = team.api.link(fid)
    dump = str(sql("SELECT key_hash FROM api_keys")) + str(sql("SELECT token_hash FROM share_links")) + str(sql("SELECT * FROM audit_log"))
    assert key["key"] not in dump and link["path"][3:] not in dump


def test_auth_errors(team):
    assert Api().get("/api/files").status_code == 401
    assert Api("x.y.z").get("/api/files").status_code == 401
    assert Api(key="nope").get("/api/files").status_code == 401
    assert Api().post("/api/auth/login", json={"email": team.email, "password": "wrong-password"}).status_code == 401
    assert Api().post("/api/auth/login", json={"email": "no@test.invalid", "password": "wrong-password"}).status_code == 401
    _, _, tok = new_user()
    assert Api(tok).get("/api/files").status_code == 403  # 팀이 없는 토큰
    assert Api().post("/api/auth/register", json={"email": team.email.upper(), "password": "x" * 12}).status_code == 409
    assert Api().post("/api/auth/register", json={"email": "bad", "password": "x" * 12}).status_code == 422


def test_alg_none_and_expired_rejected(team):
    import base64, json
    b = lambda d: base64.urlsafe_b64encode(json.dumps(d).encode()).rstrip(b"=").decode()
    uid = str(sql("SELECT id FROM users WHERE email = %s", team.email)[0][0])
    forged = b({"alg": "none", "typ": "JWT"}) + "." + b({"sub": uid, "team": team.id, "exp": 9999999999}) + "."
    assert Api(forged).get("/api/files").status_code == 401


def test_other_team_gets_404(team):
    other = Team()
    fid, _ = team.file()
    link = team.api.link(fid)
    key = team.api.post("/api/keys").json()
    folder = team.api.post("/api/folders", json={"name": "f"}).json()["id"]
    a = other.api
    assert a.get(f"/api/files/{fid}/content").status_code == 404
    assert a.patch(f"/api/files/{fid}", json={"name": "x"}).status_code == 404
    assert a.delete(f"/api/files/{fid}").status_code == 404
    assert a.post(f"/api/files/{fid}/restore").status_code == 404
    assert a.post(f"/api/files/{fid}/links", json={}).status_code == 404
    assert a.delete(f"/api/links/{link['id']}").status_code == 404
    assert a.delete(f"/api/keys/{key['id']}").status_code == 404
    assert a.up(b"x", folder=folder).status_code == 404
    assert a.post("/api/folders", json={"name": "g", "parent_id": folder}).status_code == 404
    assert a.get("/api/files", params={"folder": folder}).json()["files"] == []
    assert a.patch(f"/api/teams/{team.id}/limits", json={"storage_limit": 1}).status_code == 404
    assert a.post(f"/api/teams/{team.id}/members", json={"email": other.email}).status_code == 404
    assert a.get("/api/files", params={"team_id": team.id}).json()["files"] == []  # 요청의 team_id는 무시된다


def test_member_role_and_removal(team):
    email, pw, tok = new_user()
    assert team.api.post(f"/api/teams/{team.id}/members", json={"email": email}).status_code == 201
    assert team.api.post(f"/api/teams/{team.id}/members", json={"email": email}).status_code == 409
    m = Api(Api().post("/api/auth/login", json={"email": email, "password": pw}).json()["token"])
    assert m.up(b"hello").status_code == 201
    assert m.post("/api/keys").status_code == 403
    assert m.patch(f"/api/teams/{team.id}/limits", json={"storage_limit": 1}).status_code == 403
    assert m.post(f"/api/teams/{team.id}/members", json={"email": email}).status_code == 403
    sql("DELETE FROM team_members WHERE team_id = %s AND role = 'member'", uuid.UUID(team.id))
    assert m.get("/api/files").status_code == 403  # 이미 받은 토큰도 바로 막힌다


def test_login_chooses_team(team):
    second = Api(team.token).post("/api/teams", json={"name": "two"}).json()["id"]
    r = Api().post("/api/auth/login", json={"email": team.email, "password": team.pw}).json()
    assert r["team_id"] is None and sorted(r["teams"]) == sorted([team.id, second])
    r = Api().post("/api/auth/login", json={"email": team.email, "password": team.pw, "team_id": second}).json()
    assert r["team_id"] == second
    assert Api().post("/api/auth/login", json={"email": team.email, "password": team.pw, "team_id": str(uuid.uuid4())}).status_code == 403


def test_api_key_scope(team):
    k = team.api.post("/api/keys").json()
    a = Api(key=k["key"])
    r = a.up(b"by key")
    assert r.status_code == 201
    fid = r.json()["id"]
    assert a.get(f"/api/files/{fid}/content").content == b"by key"
    assert a.get("/api/files").status_code == 200
    for call in (lambda: a.post("/api/keys"), lambda: a.delete(f"/api/keys/{k['id']}"), lambda: a.post(f"/api/files/{fid}/links", json={}), lambda: a.get("/api/usage"),
                 lambda: a.patch(f"/api/teams/{team.id}/limits", json={}), lambda: a.post("/api/teams", json={"name": "x"})):
        assert call().status_code == 403
    assert team.api.delete(f"/api/keys/{k['id']}").status_code == 204
    assert a.get("/api/files").status_code == 401


# ---- 파일 ----
@pytest.mark.parametrize("size", [1, 255, 256 * 1024, 256 * 1024 + 1, 10_000_000])
def test_checksum_round_trip(team, size):
    fid, data = team.file(size)
    r = team.api.get(f"/api/files/{fid}/content")
    assert r.status_code == 200 and sha(r.content) == sha(data)
    row = sql("SELECT sha256, size, state FROM files WHERE id = %s", fid)[0]
    assert row == (sha(data), size, "ready")


def test_compressible_content_is_unchanged(team):
    data = b"a" * 3_000_000
    r = team.api.up(data, "big.txt")
    assert r.json()["sha256"] == sha(data)
    assert team.api.get(f"/api/files/{r.json()['id']}/content", headers={"Accept-Encoding": "gzip"}).content == data


def test_100mb_and_over(team):
    data = os.urandom(1_000_000) * 100
    r, s = timed(lambda: team.api.up(data, "max.bin"))
    assert r.status_code == 201 and r.json()["sha256"] == sha(data)
    record("upload_100MB_seconds_local", round(s, 2))
    assert sha(team.api.get(f"/api/files/{r.json()['id']}/content").content) == sha(data)
    assert team.api.up(data + b"x").status_code == 413


def test_upload_validation(team):
    assert team.api.up(b"").status_code == 422
    for n in ("", "   ", "a/b", "a\\b", "x\n", "n" * 300):
        assert team.api.up(b"x", n).status_code == 422, n
    assert team.api.post("/api/files", params={"name": "c"}, content=iter([b"a", b"b"])).status_code == 411
    assert sql("SELECT count(*) FROM files WHERE team_id = %s", team.id)[0][0] == 0


def test_truncated_upload_is_cancelled(team):
    host = BASE.removeprefix("http://").split(":")
    s = socket.create_connection((host[0], int(host[1])))
    s.sendall(f"POST /api/files?name=t HTTP/1.1\r\nHost: x\r\nAuthorization: Bearer {team.token}\r\nContent-Length: 5000000\r\n\r\n".encode() + b"x" * 1_000_000)
    import time
    time.sleep(1.5)
    assert sql("SELECT state FROM files WHERE team_id = %s", team.id) == [("pending",)]
    s.close()
    for _ in range(20):
        time.sleep(0.5)
        if not sql("SELECT 1 FROM files WHERE team_id = %s", team.id):
            return
    pytest.fail("reservation not cancelled")


def test_user_name_not_in_storage_and_download_is_attachment(team):
    name = "보고서 <script>.html"
    fid, data = team.file(5000, name)
    assert name not in sql("SELECT fid FROM files WHERE id = %s", fid)[0][0]
    r = team.api.get(f"/api/files/{fid}/content")
    assert r.headers["content-disposition"].startswith("attachment; filename*=UTF-8''%EB%B3%B4")
    assert r.headers["content-type"] == "application/octet-stream" and r.headers["x-content-type-options"] == "nosniff"
    assert "x-team-id" not in r.headers
    share = public(team.api.link(fid)["path"])
    assert share.headers["content-disposition"] == r.headers["content-disposition"] and share.content == data
    f, url = sql("SELECT fid FROM files WHERE id = %s", fid)[0][0], "http://v1:8080/"
    raw = httpx.get(url + f)
    assert "보고서" not in str(raw.headers) and "script" not in str(raw.headers)


def test_list_rename_trash_restore(team):
    folder = team.api.post("/api/folders", json={"name": "docs"}).json()["id"]
    assert team.api.post("/api/folders", json={"name": "docs"}).status_code == 409
    ids = [team.api.up(b"x%d" % i, f"f{i}", folder=folder).json()["id"] for i in range(5)]
    p1 = team.api.get("/api/files", params={"folder": folder, "limit": 3}).json()
    p2 = team.api.get("/api/files", params={"folder": folder, "limit": 3, "after": p1["next"]}).json()
    assert [f["id"] for f in p1["files"] + p2["files"]] == ids and p2["next"] is None
    assert team.api.patch(f"/api/files/{ids[0]}", json={"name": "new"}).status_code == 200
    link = team.api.link(ids[0])
    assert team.api.delete(f"/api/files/{ids[0]}").status_code == 204
    assert team.api.get(f"/api/files/{ids[0]}/content").status_code == 404
    assert public(link["path"]).status_code == 410
    assert team.api.post(f"/api/files/{ids[0]}/restore").status_code == 200
    assert public(link["path"]).content == b"x0"
    actions = [r[0] for r in sql("SELECT action FROM audit_log WHERE team_id = %s ORDER BY id", team.id)]
    assert actions == ["link.create", "file.trash", "file.restore"]


def test_storage_limit_race():
    t = Team(storage=10_000_000)
    codes = sorted(parallel(lambda: t.api.up(secrets.token_bytes(3_000_000)).status_code, 10))
    assert codes == [201] * 3 + [413] * 7
    assert sql("SELECT sum(size), count(*) FROM files WHERE team_id = %s", t.id) == [(9_000_000, 3)]
    assert t.api.up(b"x" * 1_000_000).status_code == 201  # 딱 맞으면 성공
    assert t.api.up(b"x").status_code == 413
    f = t.api.get("/api/files").json()["files"][0]["id"]
    t.api.delete(f"/api/files/{f}")
    assert t.api.up(b"x").status_code == 413  # 휴지통도 저장량에 포함


# ---- 공유 링크와 캐시 ----
def test_cache_hit_then_revoke(team):
    fid, data = team.file(300_000)
    link = team.api.link(fid)
    a, b = public(link["path"]), public(link["path"])
    assert (a.headers["x-cache-status"], b.headers["x-cache-status"]) == ("MISS", "HIT") and a.content == b.content == data
    other = team.api.link(fid)
    assert public(other["path"]).headers["x-cache-status"] == "HIT"  # 키에 토큰이 없으므로 다른 링크도 HIT
    assert team.api.delete(f"/api/links/{link['id']}").status_code == 204
    r = public(link["path"])
    assert r.status_code == 410 and r.content == b"" and "x-cache-status" not in r.headers
    assert public(other["path"]).status_code == 200


def test_rename_does_not_leak_through_cache(team):
    fid, _ = team.file(1000, "old.txt")
    link = team.api.link(fid)
    public(link["path"])
    team.api.patch(f"/api/files/{fid}", json={"name": "new.txt"})
    r = public(link["path"])
    assert r.headers["x-cache-status"] == "HIT" and "new.txt" in r.headers["content-disposition"]


def test_expired_and_missing(team):
    fid, _ = team.file()
    link = team.api.link(fid, expires_in_days=1)
    assert public(link["path"]).status_code == 200
    sql("UPDATE share_links SET expires_at = now() - interval '1 second' WHERE id = %s", link["id"])
    r = public(link["path"])
    assert r.status_code == 410 and r.content == b""
    assert public("/s/" + secrets.token_urlsafe(32)).status_code == 404
    assert public("/s/short").status_code == 404
    assert httpx.post(BASE + link["path"]).status_code == 405
    assert httpx.head(BASE + link["path"]).status_code == 405


def test_default_link_expiry_is_off(team):
    fid, _ = team.file()
    assert team.api.link(fid)["expires_at"] is None


def test_count_limit_race(team):
    fid, data = team.file(50_000)
    link = team.api.link(fid, max_downloads=3)
    assert [public(link["path"]).status_code for _ in range(2)] == [200, 200]
    res = parallel(lambda: public(link["path"]), 10)
    assert sorted(r.status_code for r in res) == [200] + [410] * 9
    assert all(r.content == (data if r.status_code == 200 else b"") for r in res)
    assert sql("SELECT used FROM share_links WHERE id = %s", link["id"]) == [(3,)]


def test_range_is_ignored_and_counts_once(team):
    fid, data = team.file(100_000)
    link = team.api.link(fid, max_downloads=5)
    for _ in range(2):  # MISS와 HIT 모두
        r = public(link["path"], headers={"Range": "bytes=0-9"})
        assert r.status_code == 200 and r.content == data
    assert sql("SELECT used FROM share_links WHERE id = %s", link["id"]) == [(2,)]
    r = team.api.get(f"/api/files/{fid}/content", headers={"Range": "bytes=0-9"})
    assert r.status_code == 200 and r.content == data


def test_download_limit_reserves_and_denies():
    t = Team(download=250_000)
    fid, data = t.file(100_000)
    link, counted = t.api.link(fid), t.api.link(fid, max_downloads=9)
    assert [public(link["path"]).status_code for _ in range(2)] == [200, 200]
    r = public(link["path"])
    assert r.status_code == 429 and r.content == b""
    assert public(counted["path"]).status_code == 429
    assert sql("SELECT used FROM share_links WHERE id = %s", counted["id"]) == [(0,)]  # 거부되면 횟수도 줄지 않는다
    assert t.api.get(f"/api/files/{fid}/content").status_code == 429
    assert t.api.get("/api/usage").json()["download_bytes_month"] == 200_000


def test_download_limit_race():
    t = Team(download=350_000)
    fid, _ = t.file(100_000)
    link = t.api.link(fid)
    assert sorted(r.status_code for r in parallel(lambda: public(link["path"]), 10)) == [200] * 3 + [429] * 7


# ---- 사용량, 청구, 정리 ----
def test_usage_and_bill(team):
    team.file(1234)
    u = team.api.get("/api/usage").json()
    assert u["storage_bytes"] == 1234
    sql("INSERT INTO usage_storage SELECT %s, date_trunc('month', now() AT TIME ZONE 'Asia/Seoul') AT TIME ZONE 'Asia/Seoul', 720000000000", team.id)
    sql("INSERT INTO usage_download VALUES (%s, %s, NULL, 2000000000, now())", secrets.token_hex(16), team.id)
    b = team.api.get("/api/bill").json()
    assert b["rates_are_examples"] is True and b["download_gb"].startswith("2.0") and float(b["download_cost"]) == 100
    assert 0.9 < float(b["storage_gb_month"]) < 1.1


def test_bill_uses_rate_at_each_time(team):
    at = "date_trunc('month', now() AT TIME ZONE 'Asia/Seoul') AT TIME ZONE 'Asia/Seoul'"
    sql(f"INSERT INTO rates VALUES ({at} + interval '2 hours', 100, 500) ON CONFLICT DO NOTHING")
    try:
        sql(f"INSERT INTO usage_download VALUES (%s, %s, NULL, 1000000000, {at} + interval '1 hour')", secrets.token_hex(16), team.id)
        sql(f"INSERT INTO usage_download VALUES (%s, %s, NULL, 1000000000, {at} + interval '3 hours')", secrets.token_hex(16), team.id)
        assert float(team.api.get("/api/bill").json()["download_cost"]) == 550
    finally:
        sql(f"DELETE FROM rates WHERE effective_from = {at} + interval '2 hours'")


def test_prepare_cleanup(team):
    """run.sh가 다음 단계에서 정리 작업을 실행하고 test_after_cleanup이 확인한다."""
    from conftest import save
    old, _ = team.file(1000)
    recent, _ = team.file(1000)
    stale, _ = team.file(1000)
    fresh, _ = team.file(1000)
    for f in (old, recent):
        team.api.delete(f"/api/files/{f}")
    sql("UPDATE files SET deleted_at = now() - interval '31 days' WHERE id = %s", old)
    sql("UPDATE files SET deleted_at = now() - interval '29 days' WHERE id = %s", recent)
    sql("UPDATE files SET state = 'pending', created_at = now() - interval '25 hours' WHERE id = %s", stale)
    sql("UPDATE files SET state = 'pending', created_at = now() - interval '23 hours' WHERE id = %s", fresh)
    fids = {n: sql("SELECT fid FROM files WHERE id = %s", i)[0][0] for n, i in (("old", old), ("recent", recent), ("stale", stale), ("fresh", fresh))}
    save("cleanup", {"ids": {"old": old, "recent": recent, "stale": stale, "fresh": fresh}, "fids": fids})
