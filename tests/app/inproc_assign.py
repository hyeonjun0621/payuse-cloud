"""API 컨테이너 안에서 실행한다. 새 volume을 만드는 동안 거절되면 다시 묻고, 계속 거절되면 StorageError여야 한다."""
import asyncio
import time

import httpx

from payuse import config, storage


def master(fail_times):
    n = {"calls": 0}

    def handle(req):
        n["calls"] += 1
        if n["calls"] <= fail_times:
            return httpx.Response(406, json={"error": "no writable volumes"})
        return httpx.Response(200, json={"fid": "3,01637037d6", "url": "v:8080"})
    return n, handle


async def main():
    bad = 0
    masters = len(config.WEED_MASTERS)
    # 첫 시도에서 모든 마스터가 거절하고 두 번째 시도에서 성공
    n, h = master(masters)
    storage._client = httpx.AsyncClient(transport=httpx.MockTransport(h))
    t = time.monotonic()
    fid, _ = await storage.assign()
    took = time.monotonic() - t
    ok = fid == "3,01637037d6" and 0.9 < took < 2.5
    print("ok  " if ok else "FAIL", f"retried then assigned ({took:.1f}s, calls={n['calls']})")
    bad += not ok
    # 계속 거절하면 재시도 횟수만큼 기다린 뒤 실패
    n, h = master(10**6)
    storage._client = httpx.AsyncClient(transport=httpx.MockTransport(h))
    t = time.monotonic()
    try:
        await storage.assign()
        ok = False
    except storage.StorageError:
        took = time.monotonic() - t
        want = config.WEED_ASSIGN_RETRIES * config.WEED_ASSIGN_RETRY_SECONDS
        ok = want - 0.1 < took < want + 1.5 and n["calls"] == masters * (config.WEED_ASSIGN_RETRIES + 1)
    print("ok  " if ok else "FAIL", f"gives up after retries ({took:.1f}s, calls={n['calls']})")
    bad += not ok
    raise SystemExit(1 if bad else 0)


asyncio.run(main())
