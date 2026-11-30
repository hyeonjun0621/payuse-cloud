"""용량과 다운로드 상한. 팀 행을 잠근 트랜잭션 안에서 계산해 동시에 넘지 못하게 한다."""
import datetime
import uuid
from zoneinfo import ZoneInfo

KST = ZoneInfo("Asia/Seoul")

# 휴지통과 예약 중인 파일도 저장량에 넣는다.
STORAGE = "SELECT coalesce(sum(size), 0)::bigint AS n FROM files WHERE team_id = %s"

# 정산되지 않은 예약은 사용한 것으로 센다. 정산(W8)은 예약을 지우고 실제 전송량을 기록한다.
DOWNLOAD = """
SELECT (SELECT coalesce(sum(bytes), 0) FROM usage_download WHERE team_id = %(t)s AND at >= %(m)s)::bigint
     + (SELECT coalesce(sum(r.bytes), 0) FROM download_reservations r
         WHERE r.team_id = %(t)s AND r.created_at >= %(m)s
           AND NOT EXISTS (SELECT 1 FROM usage_download u WHERE u.request_id = r.request_id))::bigint AS n
"""


def month_start(now: datetime.datetime | None = None) -> datetime.datetime:
    now = (now or datetime.datetime.now(KST)).astimezone(KST)
    return now.replace(day=1, hour=0, minute=0, second=0, microsecond=0)


async def lock_team(conn, team_id: uuid.UUID) -> dict:
    return await (await conn.execute("SELECT storage_limit, download_limit FROM teams WHERE id = %s FOR UPDATE", (team_id,))).fetchone()


async def storage_used(conn, team_id: uuid.UUID) -> int:
    return (await (await conn.execute(STORAGE, (team_id,))).fetchone())["n"]


async def download_used(conn, team_id: uuid.UUID) -> int:
    return (await (await conn.execute(DOWNLOAD, {"t": team_id, "m": month_start()})).fetchone())["n"]


async def reserve_download(conn, team_id: uuid.UUID, request_id: str, size: int) -> bool:
    """상한 안이면 예약하고 True. 상한이 없는 팀은 예약하지 않는다."""
    team = await lock_team(conn, team_id)
    if team["download_limit"] is None:
        return True
    # nginx가 같은 요청을 다른 API로 다시 보낸 경우 두 번 예약하지 않는다.
    if await (await conn.execute("SELECT 1 FROM download_reservations WHERE request_id = %s AND team_id = %s", (request_id, team_id))).fetchone():
        return True
    if await download_used(conn, team_id) + size > team["download_limit"]:
        return False
    await conn.execute("INSERT INTO download_reservations (request_id, team_id, bytes) VALUES (%s, %s, %s) ON CONFLICT DO NOTHING", (request_id, team_id, size))
    return True
