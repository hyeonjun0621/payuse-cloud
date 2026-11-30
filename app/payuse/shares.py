"""공유 링크. 다운로드는 nginx가 매 요청 /internal/share-check를 부른 뒤 본문만 캐시한다."""
import datetime
import hmac
import uuid

from fastapi import APIRouter, Depends, HTTPException, Request, Response
from pydantic import BaseModel, Field

from . import config, quota
from .auth import Principal, digest, member, new_token
from .db import Unavailable, db
from .files import audit, degraded, disposition, request_id, stream

router = APIRouter()


class LinkIn(BaseModel):
    expires_in_days: int | None = Field(None, ge=1, le=365)
    max_downloads: int | None = Field(None, ge=1, le=1_000_000)


@router.post("/api/files/{file_id}/links", status_code=201)
async def create_link(file_id: uuid.UUID, body: LinkIn, p: Principal = Depends(member)):
    days = body.expires_in_days or config.LINK_DEFAULT_DAYS or None
    expires = datetime.datetime.now(datetime.UTC) + datetime.timedelta(days=days) if days else None
    token = new_token()
    async with db.write() as conn:
        if not await (await conn.execute("SELECT 1 FROM files WHERE id = %s AND team_id = %s AND state = 'ready'", (file_id, p.team_id))).fetchone():
            raise HTTPException(404, "file not found")
        row = await (await conn.execute(
            "INSERT INTO share_links (file_id, token_hash, expires_at, max_downloads) VALUES (%s, %s, %s, %s) RETURNING id",
            (file_id, digest(token), expires, body.max_downloads),
        )).fetchone()
        await audit(conn, p, "link.create", row["id"])
    # 원문은 이때만 보여 주고 저장하지 않는다.
    return {"id": row["id"], "path": f"/s/{token}", "expires_at": expires, "max_downloads": body.max_downloads}


@router.delete("/api/links/{link_id}", status_code=204)
async def revoke_link(link_id: uuid.UUID, p: Principal = Depends(member)):
    async with db.write() as conn:
        row = await (await conn.execute(
            "UPDATE share_links l SET revoked_at = coalesce(l.revoked_at, now()) FROM files f"
            " WHERE l.id = %s AND f.id = l.file_id AND f.team_id = %s RETURNING l.id",
            (link_id, p.team_id),
        )).fetchone()
        if not row:
            raise HTTPException(404, "link not found")
        await audit(conn, p, "link.revoke", link_id)


def internal(request: Request):
    if not hmac.compare_digest(request.headers.get("x-internal-key", "").encode(), config.INTERNAL_KEY.encode()):
        raise HTTPException(404, "not found")


class Denied(Exception):
    def __init__(self, reason: str):
        self.reason = reason


LINK = """
SELECT l.id, l.max_downloads, l.used, l.revoked_at, (l.expires_at IS NOT NULL AND l.expires_at <= now()) AS expired,
       f.id AS file_id, f.name, f.size, f.sha256, f.state, f.team_id, t.download_limit
  FROM share_links l JOIN files f ON f.id = l.file_id JOIN teams t ON t.id = f.team_id
 WHERE l.token_hash = %s
"""


def _usable(rows: list[dict]) -> dict:
    if not rows:
        raise Denied("missing")
    link = rows[0]
    if link["revoked_at"] or link["expired"] or link["state"] != "ready" or (link["max_downloads"] is not None and link["used"] >= link["max_downloads"]):
        raise Denied("gone")
    return link


async def _check_writable(conn, token_hash: bytes, rid: str) -> dict:
    link = _usable(await (await conn.execute(LINK, (token_hash,))).fetchall())
    if link["max_downloads"] is not None:
        # 조건부 UPDATE 한 번으로 횟수를 차감한다. 동시에 와도 남은 횟수만큼만 성공한다.
        row = await (await conn.execute(
            "UPDATE share_links SET used = used + 1 WHERE id = %s AND used < max_downloads AND revoked_at IS NULL"
            " AND (expires_at IS NULL OR expires_at > now()) RETURNING id",
            (link["id"],),
        )).fetchone()
        if not row:
            raise Denied("gone")
    if link["download_limit"] is not None and not await quota.reserve_download(conn, link["team_id"], rid, link["size"]):
        raise Denied("quota")  # 예외로 트랜잭션이 되돌려져 횟수도 줄지 않는다
    return link


async def _check_degraded(token_hash: bytes) -> tuple[dict, int]:
    link = _usable(await db.fetch(LINK, (token_hash,)))
    if link["max_downloads"] is not None:
        raise Denied("unavailable")
    if link["download_limit"] is None:
        return link, 0
    try:
        return link, await degraded(link["team_id"], link["download_limit"])
    except HTTPException:
        raise Denied("quota") from None


@router.get("/internal/share-check")
async def share_check(request: Request):
    internal(request)
    token_hash = digest(request.headers.get("x-share-token", ""))
    rate = 0
    try:
        try:
            if not db.writable:
                raise Unavailable
            rid = request_id(request)
            link = await db.run_write(lambda conn: _check_writable(conn, token_hash, rid))
        except Unavailable:
            link, rate = await _check_degraded(token_hash)
    except Denied as d:
        return Response(status_code=403, headers={"X-Deny-Reason": d.reason})
    except Unavailable:
        return Response(status_code=403, headers={"X-Deny-Reason": "unavailable"})
    return Response(status_code=204, headers={
        "X-File-Id": str(link["file_id"]), "X-File-Sha256": link["sha256"], "X-Link-Id": str(link["id"]),
        "X-Team-Id": str(link["team_id"]), "X-Limit-Rate": str(rate), "X-Disposition": disposition(link["name"]),
    })


@router.get("/internal/blob/{file_id}")
async def blob(file_id: uuid.UUID, request: Request):
    """검사를 통과한 뒤 nginx가 캐시에 없을 때만 부른다. 이름과 팀 정보를 넣지 않는다."""
    internal(request)
    rows = await db.fetch("SELECT fid, size FROM files WHERE id = %s AND state = 'ready'", (file_id,))
    if not rows:
        raise HTTPException(404, "not found")
    return await stream(rows[0]["fid"], {"Content-Length": str(rows[0]["size"])})
