import httpx
import pytest

from conftest import load, sql

pytestmark = pytest.mark.share_limit  # 정리 작업을 실행한 다음 단계에서 함께 돈다


def test_after_cleanup():
    d = load("cleanup")
    left = {str(r[0]) for r in sql("SELECT id FROM files WHERE id = ANY(%s::uuid[])", list(d["ids"].values()))}
    assert left == {d["ids"]["recent"], d["ids"]["fresh"]}
    for n, fid in d["fids"].items():
        for v in ("v1", "v2"):
            code = httpx.get(f"http://{v}:8080/{fid}").status_code
            assert code == (404 if n in ("old", "stale") else 200), (n, v, code)
