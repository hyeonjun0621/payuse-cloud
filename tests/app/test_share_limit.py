import pytest

from conftest import parallel, public, record, sql

pytestmark = pytest.mark.share_limit


def test_rate_limit_is_429_and_does_not_count(team):
    fid, _ = team.file()
    link = team.api.link(fid, max_downloads=100)
    codes = [r.status_code for r in parallel(lambda: public(link["path"]), 30)]
    record("share_limit_30_parallel", {str(c): codes.count(c) for c in sorted(set(codes))})
    assert set(codes) == {200, 429}
    assert sql("SELECT used FROM share_links WHERE id = %s", link["id"])[0][0] == codes.count(200)


def test_default_expiry_on(team):
    fid, _ = team.file()
    assert team.api.link(fid)["expires_at"] is not None
