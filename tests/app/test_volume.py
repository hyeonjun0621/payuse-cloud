import collections
import time

import pytest

from conftest import Team, load, public, record, save, sha, sql, timed


@pytest.mark.base
def test_prepare_volume():
    t = Team()
    fid, data = t.file(200_000)
    save("volume", {"token": t.token, "team": t.id, "file": fid, "sha": sha(data), "link": t.api.link(fid)["path"]})


def api():
    from conftest import Api
    return Api(load("volume")["token"])


@pytest.mark.volume_down
def test_read_survives_one_volume():
    d = load("volume")
    r, s = timed(lambda: api().get(f"/api/files/{d['file']}/content"))
    record("volume_down_first_read", {"status": r.status_code, "seconds": round(s, 2)})
    assert r.status_code == 200 and sha(r.content) == d["sha"]
    r = public(d["link"])
    assert r.status_code == 200 and sha(r.content) == d["sha"]


@pytest.mark.volume_down
def test_write_with_one_volume():
    """예상은 503. 실제 결과를 기록하고, 어떤 경우에도 예약이 남지 않고 500이 없어야 한다."""
    d, seen, secs = load("volume"), collections.Counter(), []
    before = sql("SELECT count(*) FROM files WHERE team_id = %s", d["team"])[0][0]
    for i in range(6):
        r, s = timed(lambda: api().up(b"y" * 1000))
        seen[r.status_code] += 1
        secs.append(round(s, 2))
        time.sleep(1)
    record("volume_down_writes", {"status": dict(seen), "seconds": secs})
    assert set(seen) <= {201, 503}
    assert sql("SELECT count(*) FROM files WHERE team_id = %s", d["team"])[0][0] == before + seen[201]
    assert sql("SELECT count(*) FROM files WHERE team_id = %s AND state = 'pending'", d["team"])[0][0] == 0
    assert seen[201] == 0, "expected writes to fail with one volume server"


@pytest.mark.volume_up
def test_write_recovers():
    t0 = time.monotonic()
    while time.monotonic() - t0 < 60:
        r = api().up(b"z" * 1000)
        if r.status_code == 201:
            record("volume_up_write_recovered_seconds", round(time.monotonic() - t0, 1))
            return
        assert r.status_code == 503
        time.sleep(1)
    pytest.fail("writes did not recover in 60s")
