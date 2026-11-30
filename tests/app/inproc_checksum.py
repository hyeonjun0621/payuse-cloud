"""API 컨테이너 안에서 실행한다. 다시 읽은 체크섬이 다르면 503이고 예약과 저장 내용이 지워져야 한다."""
import asyncio

import httpx

from payuse import storage
from payuse.db import db
from payuse.main import app


async def main():
    await storage.start()
    await db.start()
    c = httpx.AsyncClient(transport=httpx.ASGITransport(app=app), base_url="http://t")
    import secrets
    email = f"{secrets.token_hex(6)}@test.invalid"
    cred = {"email": email, "password": secrets.token_hex(12)}
    assert (await c.post("/api/auth/register", json=cred)).status_code == 201
    tok = (await c.post("/api/auth/login", json=cred)).json()["token"]
    r = await c.post("/api/teams", json={"name": "t"}, headers={"Authorization": f"Bearer {tok}"})
    team, h = r.json()["id"], {"Authorization": f"Bearer {r.json()['token']}"}
    stored, real_put, real_sha = [], storage.put, storage.sha256_of

    async def put(fid, *a):
        stored.append(fid)
        return await real_put(fid, *a)

    async def wrong(fid):
        s, n = await real_sha(fid)
        return "0" * 64, n

    storage.put, storage.sha256_of = put, wrong
    r = await c.post("/api/files?name=a", content=b"hello", headers=h)
    assert r.status_code == 503, r.status_code
    storage.sha256_of = real_sha
    assert await db.fetch("SELECT 1 FROM files WHERE team_id = %s", (team,)) == []
    try:
        await storage.sha256_of(stored[0])
        raise SystemExit("FAIL: content left in storage")
    except storage.StorageError:
        pass
    assert (await c.post("/api/files?name=a", content=b"hello", headers=h)).status_code == 201
    print("ok: checksum mismatch -> 503, reservation and content removed")
    await db.stop()
    await storage.stop()


asyncio.run(main())
