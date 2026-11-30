"""가입, 로그인, 팀, API 키, 사용량과 청구"""
import datetime
import uuid
from decimal import Decimal

import psycopg
import psycopg.sql
from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, Field

from . import config, quota
from .auth import Principal, admin, digest, hash_password, issue, member, new_token, user, verify_password
from .db import Unavailable, db
from .files import audit, clean_name

router = APIRouter(prefix="/api")


class RegisterIn(BaseModel):
    email: str = Field(pattern=r"^[^@\s]{1,64}@[^@\s]{1,189}$")
    password: str = Field(min_length=10, max_length=128)


class LoginIn(BaseModel):
    email: str = Field(max_length=254)
    password: str = Field(max_length=128)
    team_id: uuid.UUID | None = None


class TeamIn(BaseModel):
    name: str


class MemberIn(BaseModel):
    email: str = Field(max_length=254)
    role: str = Field("member", pattern="^(admin|member)$")


class LimitsIn(BaseModel):
    """null은 상한 없음"""
    storage_limit: int | None = Field(None, ge=0)
    download_limit: int | None = Field(None, ge=0)


@router.post("/auth/register", status_code=201)
async def register(body: RegisterIn):
    if not db.writable:
        raise Unavailable
    pw = await hash_password(body.password)
    try:
        async with db.write() as conn:
            row = await (await conn.execute("INSERT INTO users (email, password_hash) VALUES (%s, %s) RETURNING id", (body.email, pw))).fetchone()
    except psycopg.errors.UniqueViolation:
        raise HTTPException(409, "email exists") from None
    return {"id": row["id"]}


@router.post("/auth/login")
async def login(body: LoginIn):
    rows = await db.fetch_strict("SELECT id, password_hash FROM users WHERE lower(email) = lower(%s)", (body.email,))
    if not await verify_password(rows[0]["password_hash"] if rows else None, body.password):
        raise HTTPException(401, "invalid credentials")
    uid = rows[0]["id"]
    teams = [r["team_id"] for r in await db.fetch_strict("SELECT team_id FROM team_members WHERE user_id = %s", (uid,))]
    if body.team_id is not None:
        if body.team_id not in teams:
            raise HTTPException(403, "not a team member")
        team = body.team_id
    else:
        team = teams[0] if len(teams) == 1 else None
    return {"token": issue(uid, team), "team_id": team, "teams": teams}


@router.post("/teams", status_code=201)
async def create_team(body: TeamIn, p: Principal = Depends(user)):
    name = clean_name(body.name)
    async with db.write() as conn:
        row = await (await conn.execute(
            "INSERT INTO teams (name, storage_limit, download_limit) VALUES (%s, %s, %s) RETURNING id",
            (name, config.DEFAULT_STORAGE_LIMIT or None, config.DEFAULT_DOWNLOAD_LIMIT or None),
        )).fetchone()
        try:
            await conn.execute("INSERT INTO team_members VALUES (%s, %s, 'admin')", (row["id"], p.user_id))
        except psycopg.errors.ForeignKeyViolation:
            raise HTTPException(401, "invalid token") from None
    return {"id": row["id"], "name": name, "token": issue(p.user_id, row["id"])}


def same_team(p: Principal, team_id: uuid.UUID):
    """경로의 팀 ID는 확인에만 쓴다. 다른 팀은 없는 것으로 답한다."""
    if p.team_id != team_id:
        raise HTTPException(404, "team not found")


@router.post("/teams/{team_id}/members", status_code=201)
async def add_member(team_id: uuid.UUID, body: MemberIn, p: Principal = Depends(member)):
    same_team(p, team_id)
    if p.role != "admin":
        raise HTTPException(403, "admin required")
    async with db.write() as conn:
        row = await (await conn.execute("SELECT id FROM users WHERE lower(email) = lower(%s)", (body.email,))).fetchone()
        if not row:
            raise HTTPException(404, "user not found")
        try:
            async with conn.transaction():
                await conn.execute("INSERT INTO team_members VALUES (%s, %s, %s)", (p.team_id, row["id"], body.role))
        except psycopg.errors.UniqueViolation:
            raise HTTPException(409, "already a member") from None
        await audit(conn, p, "member.add", row["id"])
    return {"user_id": row["id"], "role": body.role}


@router.patch("/teams/{team_id}/limits")
async def set_limits(team_id: uuid.UUID, body: LimitsIn, p: Principal = Depends(member)):
    same_team(p, team_id)
    if p.role != "admin":
        raise HTTPException(403, "admin required")
    async with db.write() as conn:
        for field in body.model_fields_set & {"storage_limit", "download_limit"}:
            await conn.execute(psycopg.sql.SQL("UPDATE teams SET {} = %s WHERE id = %s").format(psycopg.sql.Identifier(field)), (getattr(body, field), p.team_id))
        await audit(conn, p, "team.limits", p.team_id)
        return await (await conn.execute("SELECT storage_limit, download_limit FROM teams WHERE id = %s", (p.team_id,))).fetchone()


@router.post("/keys", status_code=201)
async def create_key(p: Principal = Depends(admin)):
    key = new_token()
    async with db.write() as conn:
        row = await (await conn.execute("INSERT INTO api_keys (team_id, key_hash) VALUES (%s, %s) RETURNING id", (p.team_id, digest(key)))).fetchone()
        await audit(conn, p, "key.create", row["id"])
    return {"id": row["id"], "key": key}


@router.delete("/keys/{key_id}", status_code=204)
async def revoke_key(key_id: uuid.UUID, p: Principal = Depends(admin)):
    async with db.write() as conn:
        row = await (await conn.execute("UPDATE api_keys SET revoked_at = coalesce(revoked_at, now()) WHERE id = %s AND team_id = %s RETURNING id", (key_id, p.team_id))).fetchone()
        if not row:
            raise HTTPException(404, "key not found")
        await audit(conn, p, "key.revoke", key_id)


@router.get("/usage")
async def usage(p: Principal = Depends(member)):
    team = (await db.fetch_strict("SELECT storage_limit, download_limit FROM teams WHERE id = %s", (p.team_id,)))[0]
    stored = (await db.fetch_strict(quota.STORAGE, (p.team_id,)))[0]["n"]
    down = (await db.fetch_strict(quota.DOWNLOAD, {"t": p.team_id, "m": quota.month_start()}))[0]["n"]
    return {"storage_bytes": stored, "download_bytes_month": down, **team}


@router.get("/bill")
async def bill(p: Principal = Depends(member)):
    """이번 달 현재까지의 예상 청구액[B4]. 빠진 시간 보정과 다운로드 수집은 W8에서 한다."""
    start = quota.month_start()
    end = (start + datetime.timedelta(days=32)).replace(day=1)
    hours = Decimal(int((end - start).total_seconds() // 3600))
    sql = """
        SELECT coalesce(sum(u.bytes * (SELECT r.{price} FROM rates r WHERE r.effective_from <= u.{at} ORDER BY r.effective_from DESC LIMIT 1)), 0) AS cost,
               coalesce(sum(u.bytes), 0) AS bytes
          FROM {table} u WHERE u.team_id = %s AND u.{at} >= %s AND u.{at} < %s"""
    s = (await db.fetch_strict(sql.format(price="storage_price", at="hour", table="usage_storage"), (p.team_id, start, end)))[0]
    d = (await db.fetch_strict(sql.format(price="download_price", at="at", table="usage_download"), (p.team_id, start, end)))[0]
    gb = Decimal(10) ** 9
    storage_cost, download_cost = Decimal(s["cost"]) / gb / hours, Decimal(d["cost"]) / gb
    return {
        "month": start.strftime("%Y-%m"), "rates_are_examples": True,
        "storage_gb_month": str(round(Decimal(s["bytes"]) / gb / hours, 6)), "download_gb": str(round(Decimal(d["bytes"]) / gb, 6)),
        "storage_cost": str(round(storage_cost, 4)), "download_cost": str(round(download_cost, 4)), "total": str(round(storage_cost + download_cost, 4)),
    }
