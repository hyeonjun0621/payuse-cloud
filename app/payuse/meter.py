"""계량 수집기. web마다 하나씩 실행한다: python -m payuse.meter

- 1분마다 nginx 접근 로그를 읽어 usage_download에 넣는다. request_id 기본키로 중복을 막는다.
- 읽은 위치를 사용량과 **같은 트랜잭션**에 저장한다. 승격으로 최근 기록이 사라지면 위치도 함께 되돌아가
  남아 있는 로그에서 다시 읽는다.
- 매시간 저장량을 기록하고, 빠진 시간은 직전 값으로 채운 뒤 보정 표시를 남긴다.
"""
import asyncio
import collections
import logging
import os
import pathlib
import time

from . import accesslog
from .db import Unavailable, db

log = logging.getLogger("payuse.meter")
NODE = os.environ.get("METER_NODE", "local")
FOLDER = pathlib.Path(os.environ.get("METER_LOG_DIR", "/var/log/payuse"))
INTERVAL = float(os.environ.get("METER_INTERVAL", 60))
LISTEN = os.environ.get("METER_LISTEN", "127.0.0.1:9102")
BUCKETS = (0.05, 0.1, 0.2, 0.3, 0.5, 1, 2, 5)

stats = collections.Counter()
hist = [0] * len(BUCKETS)

# 팀이 없는 줄은 넣지 않는다. 링크 ID에는 외래 키가 없다.
INSERT = """
INSERT INTO usage_download (request_id, team_id, link_id, bytes, at)
SELECT r.* FROM unnest(%s::text[], %s::uuid[], %s::uuid[], %s::bigint[], %s::timestamptz[]) AS r (request_id, team_id, link_id, bytes, at)
 WHERE EXISTS (SELECT 1 FROM teams t WHERE t.id = r.team_id)
ON CONFLICT (request_id) DO NOTHING
"""

POSITION = """
INSERT INTO meter_positions (node, log_id, position, updated_at) VALUES (%s, %s, %s, now())
ON CONFLICT (node, log_id) DO UPDATE SET position = excluded.position, updated_at = now()
"""

# 모든 web이 같은 잠금을 잡으므로 두 서버가 동시에 실행해도 한 번만 기록된다.
LOCK = "SELECT pg_advisory_xact_lock(727402)"

FILL = """
INSERT INTO usage_storage (team_id, hour, bytes, corrected)
SELECT last.team_id, g.hour, last.bytes, true
  FROM (SELECT DISTINCT ON (team_id) team_id, hour, bytes FROM usage_storage
         WHERE hour < date_trunc('hour', now()) ORDER BY team_id, hour DESC) last,
       LATERAL generate_series(last.hour + interval '1 hour', date_trunc('hour', now()) - interval '1 hour', interval '1 hour') AS g (hour)
ON CONFLICT DO NOTHING
"""

# 저장이 끝난 파일과 휴지통을 센다. 올리는 중인 예약은 과금하지 않는다.
SNAPSHOT = """
INSERT INTO usage_storage (team_id, hour, bytes)
SELECT t.id, date_trunc('hour', now()), coalesce(sum(f.size) FILTER (WHERE f.state IN ('ready', 'deleted')), 0)
  FROM teams t LEFT JOIN files f ON f.team_id = t.id
 WHERE NOT EXISTS (SELECT 1 FROM usage_storage u WHERE u.team_id = t.id AND u.hour = date_trunc('hour', now()))
 GROUP BY t.id
ON CONFLICT DO NOTHING
"""


async def store(conn, log_id: str, entries: list[accesslog.Entry], position: int):
    bills = [e for e in entries if e.download and e.status == 200 and e.bytes > 0 and e.team]
    if bills:
        await conn.execute(INSERT, (
            [e.request_id for e in bills], [e.team for e in bills], [e.link for e in bills], [e.bytes for e in bills], [e.at for e in bills],
        ))
    # 예약 정산[A4]: 실제 전송량을 기록했거나 전송하지 않은 것이 확인된 예약을 지운다.
    done = [e.request_id for e in entries if e.download]
    if done:
        await conn.execute("DELETE FROM download_reservations WHERE request_id = ANY(%s)", (done,))
    await conn.execute(POSITION, (NODE, log_id, position))


async def collect() -> int:
    n = 0
    async with db.write() as conn:
        rows = await (await conn.execute("SELECT log_id, position FROM meter_positions WHERE node = %s", (NODE,))).fetchall()
    known = {r["log_id"]: r["position"] for r in rows}
    for path in accesslog.files(FOLDER):
        try:
            log_id = accesslog.identity(path)
            if log_id is None:
                continue
            pos = known.get(log_id, 0)
            while True:
                lines, new = accesslog.read(path, pos)
                if new == pos:
                    break
                parsed = [accesslog.parse(x) for x in lines]
                entries = [e for e in parsed if e]
                async with db.write() as conn:
                    await store(conn, log_id, entries, new)
                stats["bad_lines"] += len(parsed) - len(entries)
                observe(entries)
                n += len(entries)
                pos = known[log_id] = new
        except FileNotFoundError:
            continue  # 읽는 사이에 순환됨. 다음에 다시 읽는다.
    async with db.write() as conn:
        await conn.execute(POSITION, (NODE, "heartbeat", 0))
    return n


def observe(entries):
    for e in entries:
        stats[f"status_{e.status // 100}xx"] += 1
        if e.listing and e.status == 200:
            stats["list_count"] += 1
            stats["list_seconds"] += e.seconds
            for i, b in enumerate(BUCKETS):
                hist[i] += e.seconds <= b


async def snapshot() -> int:
    async with db.write() as conn:
        await conn.execute(LOCK)
        filled = (await conn.execute(FILL)).rowcount
        if filled:
            await conn.execute("INSERT INTO audit_log (actor, action, target) VALUES ('job:meter', 'usage.corrected', %s)", (f"{filled} team-hours",))
            log.warning("filled %s missing team-hours", filled)
        await conn.execute(SNAPSHOT)
    return filled


async def cycle():
    for name, job in (("collect", collect), ("snapshot", snapshot)):
        try:
            await job()
            stats[f"{name}_ok"] = time.time()
        except Unavailable:
            stats[f"{name}_errors"] += 1
        except Exception:
            stats[f"{name}_errors"] += 1
            log.exception("%s failed", name)


def metrics() -> str:
    out = []
    for i, b in enumerate(BUCKETS):
        out.append(f'payuse_list_seconds_bucket{{le="{b}"}} {hist[i]}')
    out.append(f'payuse_list_seconds_bucket{{le="+Inf"}} {stats["list_count"]}')
    out.append(f"payuse_list_seconds_count {stats['list_count']}")
    out.append(f"payuse_list_seconds_sum {stats['list_seconds']}")
    for c in "2345":
        out.append(f'payuse_responses_total{{class="{c}xx"}} {stats[f"status_{c}xx"]}')
    out.append(f"payuse_meter_bad_lines_total {stats['bad_lines']}")
    for job in ("collect", "snapshot"):
        out.append(f'payuse_meter_errors_total{{job="{job}"}} {stats[f"{job}_errors"]}')
        out.append(f'payuse_meter_last_success_seconds{{job="{job}"}} {stats[f"{job}_ok"]}')
    return "\n".join(out) + "\n"


async def serve(reader: asyncio.StreamReader, writer: asyncio.StreamWriter):
    try:
        await asyncio.wait_for(reader.readuntil(b"\r\n\r\n"), 5)
        body = metrics().encode()
        writer.write(b"HTTP/1.1 200 OK\r\nContent-Type: text/plain; version=0.0.4\r\nConnection: close\r\nContent-Length: %d\r\n\r\n" % len(body) + body)
        await writer.drain()
    except (asyncio.TimeoutError, asyncio.IncompleteReadError, asyncio.LimitOverrunError, ConnectionError):
        pass
    finally:
        writer.close()


async def main():
    logging.basicConfig(level=logging.WARNING, format="%(levelname)s %(name)s %(message)s")
    await db.start()
    host, port = LISTEN.rsplit(":", 1)
    server = await asyncio.start_server(serve, host, int(port))
    try:
        while True:
            began = time.monotonic()
            await cycle()
            await asyncio.sleep(max(0.1, INTERVAL - (time.monotonic() - began)))
    finally:
        server.close()
        await db.stop()


if __name__ == "__main__":
    asyncio.run(main())
