"""파일과 폴더 API"""
import asyncio
import re
import uuid
from urllib.parse import quote

import psycopg
from fastapi import APIRouter, Depends, HTTPException, Query, Request
from fastapi.responses import StreamingResponse
from pydantic import BaseModel

from . import config, quota, storage
from .auth import Principal, file_access, member
from .db import Unavailable, db

router = APIRouter(prefix="/api")
_slots = asyncio.Semaphore(config.UPLOAD_CONCURRENCY)
_background: set[asyncio.Task] = set()
REQUEST_ID = re.compile(r"^[0-9a-f]{32}$")


def clean_name(name: str) -> str:
    # 공백을 지우기 전에 검사한다. 먼저 지우면 끝의 줄바꿈이 통과한다.
    bad = "/" in name or "\\" in name or any(ord(c) < 32 or ord(c) == 127 for c in name)
    name = name.strip()
    if bad or not name or len(name.encode()) > 255:
        raise HTTPException(422, "invalid name")
    return name


def disposition(name: str) -> str:
    """파일 이름은 응답 헤더에만 쓰고 항상 첨부로 내려보낸다."""
    return f"attachment; filename*=UTF-8''{quote(name, safe='')}"


def request_id(request: Request) -> str:
    rid = request.headers.get("x-request-id", "")
    return rid if REQUEST_ID.match(rid) else uuid.uuid4().hex


async def audit(conn, p: Principal, action: str, target):
    await conn.execute("INSERT INTO audit_log (team_id, actor, action, target) VALUES (%s, %s, %s, %s)", (p.team_id, p.actor, action, str(target)))


async def finish(coro):
    """클라이언트가 끊어도 정리 작업은 끝까지 한다."""
    t = asyncio.create_task(coro)
    _background.add(t)
    t.add_done_callback(_background.discard)
    return await asyncio.shield(t)


class FolderIn(BaseModel):
    name: str
    parent_id: uuid.UUID | None = None


class RenameIn(BaseModel):
    name: str


@router.post("/folders", status_code=201)
async def create_folder(body: FolderIn, p: Principal = Depends(member)):
    name = clean_name(body.name)
    try:
        async with db.write() as conn:
            if body.parent_id and not await (await conn.execute("SELECT 1 FROM folders WHERE id = %s AND team_id = %s", (body.parent_id, p.team_id))).fetchone():
                raise HTTPException(404, "folder not found")
            row = await (await conn.execute("INSERT INTO folders (team_id, parent_id, name) VALUES (%s, %s, %s) RETURNING id", (p.team_id, body.parent_id, name))).fetchone()
    except psycopg.errors.UniqueViolation:
        raise HTTPException(409, "folder exists") from None
    return {"id": row["id"], "name": name}


@router.get("/files")
async def list_files(folder: uuid.UUID | None = None, after: int = Query(0, ge=0), limit: int = Query(50, ge=1, le=200), p: Principal = Depends(file_access)):
    # 목록은 Primary가 없으면 Standby로 제공한다[A1].
    rows = await db.fetch_strict(
        "SELECT id, seq, name, size, sha256, created_at FROM files WHERE team_id = %s AND folder_id IS NOT DISTINCT FROM %s"
        " AND state = 'ready' AND seq > %s ORDER BY seq LIMIT %s",
        (p.team_id, folder, after, limit + 1),
    )
    more = len(rows) > limit
    rows = rows[:limit]
    nxt = rows[-1]["seq"] if more else None
    for r in rows:
        del r["seq"]
    return {"files": rows, "next": nxt}


async def _reserve(p: Principal, name: str, folder: uuid.UUID | None, size: int) -> uuid.UUID:
    async with db.write() as conn:
        if folder and not await (await conn.execute("SELECT 1 FROM folders WHERE id = %s AND team_id = %s", (folder, p.team_id))).fetchone():
            raise HTTPException(404, "folder not found")
        team = await quota.lock_team(conn, p.team_id)
        if team["storage_limit"] is not None and await quota.storage_used(conn, p.team_id) + size > team["storage_limit"]:
            raise HTTPException(413, "storage limit exceeded")
        row = await (await conn.execute("INSERT INTO files (team_id, folder_id, name, size) VALUES (%s, %s, %s, %s) RETURNING id", (p.team_id, folder, name, size))).fetchone()
        return row["id"]


async def _cancel(file_id: uuid.UUID, fid: str | None):
    """예약 취소. 실패해도 24시간 뒤 정리 작업이 처리한다."""
    if fid:
        await storage.delete_quietly(fid)
    try:
        async with db.write() as conn:
            await conn.execute("DELETE FROM files WHERE id = %s AND state = 'pending'", (file_id,))
    except Unavailable:
        pass


@router.post("/files", status_code=201)
async def upload(request: Request, name: str, folder: uuid.UUID | None = None, p: Principal = Depends(file_access)):
    name = clean_name(name)
    raw = request.headers.get("content-length")
    if raw is None or not raw.isdigit():
        raise HTTPException(411, "content-length required")
    size = int(raw)
    if size == 0:
        raise HTTPException(422, "empty file")
    if size > config.MAX_FILE:
        raise HTTPException(413, "file too large")
    if not db.writable:
        raise Unavailable

    async def chunks():
        it = request.stream().__aiter__()
        while True:
            try:
                c = await asyncio.wait_for(it.__anext__(), config.UPLOAD_IDLE_TIMEOUT)
            except StopAsyncIteration:
                return
            if c:
                yield c

    try:
        await asyncio.wait_for(_slots.acquire(), config.WEED_UPLOAD_TIMEOUT)
    except asyncio.TimeoutError:
        raise HTTPException(503, "too many uploads") from None
    file_id, fid = None, None
    try:
        file_id = await _reserve(p, name, folder, size)
        try:
            fid, url = await storage.assign()
            # 올리기 전에 파일 ID를 남겨 두면 중간에 끊겨도 정리 작업이 찾아 지울 수 있다.
            async with db.write() as conn:
                await conn.execute("UPDATE files SET fid = %s WHERE id = %s", (fid, file_id))
            sha = await storage.put(fid, url, size, chunks())
            if await storage.sha256_of(fid) != (sha, size):
                raise storage.StorageError("checksum mismatch")
        except BaseException:
            await finish(_cancel(file_id, fid))
            raise
        # 이 커밋의 성공 여부를 모를 수 있으므로, 실패해도 내용을 지우지 않고 정리 작업에 맡긴다.
        async with db.write() as conn:
            await conn.execute("UPDATE files SET state = 'ready', sha256 = %s WHERE id = %s", (sha, file_id))
    except storage.BadUpload:
        raise HTTPException(422, "body length mismatch") from None
    except asyncio.TimeoutError:
        raise HTTPException(408, "upload stalled") from None
    finally:
        _slots.release()
    return {"id": file_id, "name": name, "size": size, "sha256": sha}


async def _own(conn, p: Principal, file_id: uuid.UUID, state: str) -> dict:
    row = await (await conn.execute("SELECT * FROM files WHERE id = %s AND team_id = %s AND state = %s FOR UPDATE", (file_id, p.team_id, state))).fetchone()
    if not row:
        raise HTTPException(404, "file not found")
    return row


@router.get("/files/{file_id}/content")
async def download(file_id: uuid.UUID, request: Request, p: Principal = Depends(file_access)):
    rows = await db.fetch_strict("SELECT f.*, t.download_limit FROM files f JOIN teams t ON t.id = f.team_id WHERE f.id = %s AND f.team_id = %s AND f.state = 'ready'", (file_id, p.team_id))
    if not rows:
        raise HTTPException(404, "file not found")
    f = rows[0]
    rate = await check_download(f["team_id"], f["download_limit"], f["size"], request_id(request))
    headers = {"Content-Disposition": disposition(f["name"]), "Content-Length": str(f["size"]), "X-Content-Type-Options": "nosniff", "X-Team-Id": str(p.team_id), "Accept-Ranges": "none", "Cache-Control": "private, no-store"}
    if rate:
        headers["X-Accel-Limit-Rate"] = str(rate)
    return await stream(f["fid"], headers)


async def check_download(team_id: uuid.UUID, limit: int | None, size: int, rid: str) -> int:
    """상한을 확인하고 제한할 속도를 돌려준다. 0은 제한 없음. 상한 초과면 429."""
    if limit is None:
        return 0
    if db.writable:
        try:
            if not await db.run_write(lambda conn: quota.reserve_download(conn, team_id, rid, size)):
                raise HTTPException(429, "download limit exceeded")
            return 0
        except Unavailable:
            pass
    return await degraded(team_id, limit)


async def degraded(team_id: uuid.UUID, limit: int) -> int:
    """Primary가 없을 때[A11]: 예약 없이, 알려진 사용량이 상한 미만이면 속도를 제한해 허용한다."""
    used = (await db.fetch(quota.DOWNLOAD, {"t": team_id, "m": quota.month_start()}))[0]["n"]
    if used >= limit:
        raise HTTPException(429, "download limit exceeded")
    return config.DEGRADED_RATE


async def stream(fid: str, headers: dict) -> StreamingResponse:
    r, it = await storage.open_stream(fid)

    async def body():
        try:
            async for c in it:
                yield c
        finally:
            await r.aclose()

    return StreamingResponse(body(), media_type="application/octet-stream", headers=headers)


@router.patch("/files/{file_id}")
async def rename(file_id: uuid.UUID, body: RenameIn, p: Principal = Depends(file_access)):
    name = clean_name(body.name)
    async with db.write() as conn:
        await _own(conn, p, file_id, "ready")
        await conn.execute("UPDATE files SET name = %s WHERE id = %s", (name, file_id))
    return {"id": file_id, "name": name}


@router.delete("/files/{file_id}", status_code=204)
async def trash(file_id: uuid.UUID, p: Principal = Depends(file_access)):
    async with db.write() as conn:
        await _own(conn, p, file_id, "ready")
        await conn.execute("UPDATE files SET state = 'deleted', deleted_at = now() WHERE id = %s", (file_id,))
        await audit(conn, p, "file.trash", file_id)


@router.post("/files/{file_id}/restore")
async def restore(file_id: uuid.UUID, p: Principal = Depends(file_access)):
    async with db.write() as conn:
        await _own(conn, p, file_id, "deleted")
        await conn.execute("UPDATE files SET state = 'ready', deleted_at = NULL WHERE id = %s", (file_id,))
        await audit(conn, p, "file.restore", file_id)
    return {"id": file_id}
