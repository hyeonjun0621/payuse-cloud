"""API 컨테이너 안에서 실행한다. 다른 web이 시계가 조금 빠른 상태로 발급한 토큰을 받고, 많이 어긋나거나 만료된 토큰은 거절해야 한다."""
import asyncio
import secrets
import time

import httpx
import jwt

from payuse import config
from payuse.db import db
from payuse.main import app


def token(user, iat, exp):
    return jwt.encode({"sub": user, "team": None, "iat": iat, "exp": exp}, config.JWT_SECRET, algorithm="HS256")


async def main():
    await db.start()
    c = httpx.AsyncClient(transport=httpx.ASGITransport(app=app), base_url="http://t")
    cred = {"email": f"{secrets.token_hex(6)}@test.invalid", "password": secrets.token_hex(12)}
    assert (await c.post("/api/auth/register", json=cred)).status_code == 201
    user = jwt.decode((await c.post("/api/auth/login", json=cred)).json()["token"], options={"verify_signature": False})["sub"]
    now = int(time.time())
    cases = [("iat +1s (다른 web 시계가 빠름)", now + 1, now + 3600, 201),
             ("iat +30s", now + 30, now + 3600, 401),
             ("만료 30초 지남", now - 3600, now - 30, 401)]
    bad = 0
    for name, iat, exp, want in cases:
        s = (await c.post("/api/teams", json={"name": "t"}, headers={"Authorization": f"Bearer {token(user, iat, exp)}"})).status_code
        print(("ok  " if s == want else "FAIL"), name, s)
        bad += s != want
    await db.stop()
    raise SystemExit(1 if bad else 0)


asyncio.run(main())
