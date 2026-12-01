"""계량 수집기 시험. 수집기 2개가 같은 로그를 동시에 읽는 상태에서 실행한다."""
import datetime
import json
import os
import time
import uuid

import httpx
import pytest

from conftest import BASE, Api, Team, public, sha, sql

pytestmark = pytest.mark.meter


def until(fn, seconds=30):
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        if fn():
            return True
        time.sleep(0.5)
    return fn()


def total(team_id):
    return sql("SELECT coalesce(sum(bytes), 0)::bigint, count(*) FROM usage_download WHERE team_id = %s", team_id)[0]


def test_downloads_are_metered_once_by_two_collectors():
    t = Team()
    fid, data = t.file(300_000)
    link = t.api.link(fid)
    for _ in range(3):
        assert public(link["path"]).content == data
    assert t.api.get(f"/api/files/{fid}/content").content == data
    assert until(lambda: total(t.id) == (1_200_000, 4)), total(t.id)
    time.sleep(5)  # 두 수집기가 몇 번 더 돌아도 그대로여야 한다
    assert total(t.id) == (1_200_000, 4)
    links = sql("SELECT count(*) FROM usage_download WHERE team_id = %s AND link_id = %s", t.id, uuid.UUID(link["id"]))[0][0]
    assert links == 3


def test_denied_and_uploads_are_not_billed():
    t = Team()
    fid, _ = t.file(1000)
    link = t.api.link(fid)
    t.api.delete(f"/api/links/{link['id']}")
    assert public(link["path"]).status_code == 410
    t.api.get("/api/files")
    time.sleep(6)
    assert total(t.id) == (0, 0)


def test_interrupted_download_is_billed_by_bytes_sent():
    t = Team()
    fid, data = t.file(60_000_000)
    with httpx.stream("GET", BASE + t.api.link(fid)["path"], timeout=60) as r:
        for _ in r.iter_raw(100_000):
            break
    assert until(lambda: total(t.id)[1] == 1), total(t.id)
    assert 0 < total(t.id)[0] < len(data), total(t.id)


def test_reservation_is_settled():
    t = Team(download=1_000_000)
    fid, _ = t.file(400_000)
    link = t.api.link(fid)["path"]
    assert public(link).status_code == 200 and public(link).status_code == 200
    assert public(link).status_code == 429
    assert until(lambda: total(t.id) == (800_000, 2))
    assert until(lambda: sql("SELECT count(*) FROM download_reservations WHERE team_id = %s", t.id)[0][0] == 0)
    assert t.api.get("/api/usage").json()["download_bytes_month"] == 800_000
    assert public(link).status_code == 429


def test_usage_reaches_bill_api():
    t = Team()
    fid, data = t.file(2_000_000)
    assert sha(public(t.api.link(fid)["path"]).content) == sha(data)
    assert until(lambda: t.api.get("/api/bill").json()["download_gb"] == "0.002000")
    b = t.api.get("/api/bill").json()
    assert b["rates_are_examples"] is True and b["download_cost"] == "0.1000"


def test_storage_snapshot_once_per_hour_and_includes_trash():
    t = Team()
    fid, _ = t.file(5000)
    t.api.delete(f"/api/files/{fid}")
    assert until(lambda: sql("SELECT count(*) FROM usage_storage WHERE team_id = %s", t.id)[0][0] == 1)
    sql("DELETE FROM usage_storage WHERE team_id = %s", t.id)
    assert until(lambda: sql("SELECT bytes, corrected FROM usage_storage WHERE team_id = %s", t.id) == [(5000, False)])
    time.sleep(5)
    assert sql("SELECT count(*) FROM usage_storage WHERE team_id = %s", t.id)[0][0] == 1


def test_pending_uploads_are_not_billed():
    t = Team()
    sql("INSERT INTO files (team_id, name, size) VALUES (%s, 'p', 777)", t.id)
    sql("DELETE FROM usage_storage WHERE team_id = %s", t.id)
    assert until(lambda: sql("SELECT bytes FROM usage_storage WHERE team_id = %s", t.id) == [(0,)])


def test_missing_hours_are_filled_and_marked():
    t = Team()
    before = sql("SELECT count(*) FROM audit_log WHERE action = 'usage.corrected'")[0][0]
    sql("INSERT INTO usage_storage (team_id, hour, bytes) VALUES (%s, date_trunc('hour', now()) - interval '4 hours', 1234)", t.id)
    q = "SELECT count(*) FILTER (WHERE corrected), min(bytes), max(bytes) FROM usage_storage WHERE team_id = %s AND hour < date_trunc('hour', now())"
    assert until(lambda: sql(q, t.id)[0] == (3, 1234, 1234)), sql(q, t.id)
    assert until(lambda: sql("SELECT count(*) FROM audit_log WHERE action = 'usage.corrected'")[0][0] > before)
    assert t.api.get("/api/bill").json()["corrected_hours"] >= 1 or datetime.datetime.now().day == 1


def test_bill_design_example_and_past_month():
    t = Team()
    sql("""INSERT INTO usage_storage (team_id, hour, bytes)
           SELECT %s, h, CASE WHEN h < '2026-09-11T00:00:00+09' THEN 30000000000 ELSE 10000000000 END
             FROM generate_series('2026-09-01T00:00:00+09'::timestamptz, '2026-09-30T23:00:00+09', interval '1 hour') h""", t.id)
    b = t.api.get("/api/bill", params={"month": "2026-09"}).json()
    assert b["storage_gb_month"] == "16.666667" and b["storage_cost"] == "1666.6667" and b["corrected_hours"] == 0
    assert t.api.get("/api/bill", params={"month": "2026-13"}).status_code == 422


def test_month_boundary_uses_seoul_time():
    t = Team()
    for at, n in (("2026-08-31T23:59:59+09", 1_000_000_000), ("2026-09-01T00:00:00+09", 2_000_000_000), ("2026-10-01T00:00:00+09", 4_000_000_000)):
        sql("INSERT INTO usage_download VALUES (%s, %s, NULL, %s, %s)", uuid.uuid4().hex, t.id, n, at)
    got = [t.api.get("/api/bill", params={"month": m}).json()["download_gb"] for m in ("2026-08", "2026-09", "2026-10")]
    assert got == ["1.000000", "2.000000", "4.000000"]


def test_metrics_endpoint():
    body = httpx.get(os.environ["METER"] + "/metrics", timeout=10).text
    values = {x.rsplit(" ", 1)[0]: float(x.rsplit(" ", 1)[1]) for x in body.splitlines()}
    assert values['payuse_meter_last_success_seconds{job="collect"}'] > time.time() - 60
    assert values["payuse_list_seconds_count"] >= 1 and "link" not in body
    assert json.dumps(values)


def test_monitor_role_is_read_only():
    import psycopg
    with psycopg.connect(os.environ["SUPER_DSN"], autocommit=True) as c:
        for table, p, want in (("usage_download", "SELECT", True), ("usage_download", "INSERT", False), ("users", "SELECT", False), ("share_links", "SELECT", False)):
            assert c.execute("SELECT has_table_privilege('payuse_monitor', %s, %s)", (table, p)).fetchone()[0] is want, (table, p)
