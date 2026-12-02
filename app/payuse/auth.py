"""인증. 팀 ID는 토큰이나 API 키에서만 얻고, 요청마다 DB에서 다시 확인한다."""
import asyncio
import hashlib
import secrets
import time
import uuid
from dataclasses import dataclass

import jwt
from argon2 import PasswordHasher
from argon2.exceptions import InvalidHashError, VerificationError
from fastapi import HTTPException, Request

from . import config
from .db import db

_hasher = PasswordHasher()
_dummy = _hasher.hash(secrets.token_hex(16))


@dataclass
class Principal:
    actor: str
    user_id: uuid.UUID | None
    team_id: uuid.UUID | None
    role: str | None  # admin | member | None
    is_key: bool = False


def digest(token: str) -> bytes:
    """무작위 256비트 토큰의 해시. 추측할 수 없는 값이라 느린 해시가 필요 없다."""
    return hashlib.sha256(token.encode()).digest()


def new_token() -> str:
    return secrets.token_urlsafe(32)


async def hash_password(pw: str) -> str:
    return await asyncio.to_thread(_hasher.hash, pw)


async def verify_password(stored: str | None, pw: str) -> bool:
    """없는 사용자도 같은 시간을 쓰게 해 가입 여부를 드러내지 않는다."""

    def check():
        try:
            return _hasher.verify(stored or _dummy, pw)
        except (VerificationError, InvalidHashError):
            return False

    return await asyncio.to_thread(check) and stored is not None


def issue(user_id: uuid.UUID, team_id: uuid.UUID | None) -> str:
    now = int(time.time())
    return jwt.encode(
        {"sub": str(user_id), "team": str(team_id) if team_id else None, "iat": now, "exp": now + config.JWT_SECONDS},
        config.JWT_SECRET, algorithm="HS256",
    )


async def principal(request: Request) -> Principal:
    key = request.headers.get("x-api-key")
    if key:
        rows = await db.fetch_strict("SELECT id, team_id FROM api_keys WHERE key_hash = %s AND revoked_at IS NULL", (digest(key),))
        if not rows:
            raise HTTPException(401, "invalid api key")
        return Principal(f"key:{rows[0]['id']}", None, rows[0]["team_id"], None, True)

    scheme, _, token = request.headers.get("authorization", "").partition(" ")
    if scheme.lower() != "bearer" or not token:
        raise HTTPException(401, "authentication required")
    try:
        # web 두 대가 번갈아 받으므로 서버 시계가 조금 달라도 방금 발급한 토큰을 받는다(iat가 미래라는 오류 방지).
        claims = jwt.decode(token, config.JWT_SECRET, algorithms=["HS256"], options={"require": ["exp", "sub"]},
                            leeway=config.JWT_LEEWAY_SECONDS)
        user_id = uuid.UUID(claims["sub"])
        team_id = uuid.UUID(claims["team"]) if claims.get("team") else None
    except (jwt.PyJWTError, ValueError):
        raise HTTPException(401, "invalid token") from None
    if team_id is None:
        return Principal(f"user:{user_id}", user_id, None, None)
    rows = await db.fetch_strict("SELECT role FROM team_members WHERE team_id = %s AND user_id = %s", (team_id, user_id))
    if not rows:
        raise HTTPException(403, "not a team member")
    return Principal(f"user:{user_id}", user_id, team_id, rows[0]["role"])


async def user(request: Request) -> Principal:
    p = await principal(request)
    if p.is_key:
        raise HTTPException(403, "api key not allowed")
    return p


async def member(request: Request) -> Principal:
    """팀 소속 사용자 (API 키 제외)"""
    p = await user(request)
    if p.team_id is None:
        raise HTTPException(403, "team required")
    return p


async def file_access(request: Request) -> Principal:
    """파일 읽기·쓰기. 팀 소속 사용자와 API 키[B2]"""
    p = await principal(request)
    if p.team_id is None:
        raise HTTPException(403, "team required")
    return p


async def admin(request: Request) -> Principal:
    p = await member(request)
    if p.role != "admin":
        raise HTTPException(403, "admin required")
    return p
