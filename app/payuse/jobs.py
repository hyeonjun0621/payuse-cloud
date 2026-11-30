"""정리 작업. 실행: python -m payuse.jobs cleanup

- 휴지통에 30일 지난 파일을 완전히 삭제한다.
- 24시간 지난 pending(끝나지 않은 업로드)을 정리한다.
- DB 자체가 유실돼 기록이 사라진 파일은 찾을 수 없다(한계).
"""
import asyncio
import sys

from . import config, storage
from .db import db

TARGET = """
SELECT id, fid, state FROM files
 WHERE ((state = 'deleted' AND deleted_at < now() - make_interval(days => %s))
     OR (state = 'pending' AND created_at < now() - make_interval(hours => %s)))
   AND NOT (id = ANY(%s))
 ORDER BY id LIMIT 1 FOR UPDATE SKIP LOCKED
"""


async def cleanup() -> dict:
    done, failed = 0, []
    while True:
        async with db.write() as conn:
            row = await (await conn.execute(TARGET, (config.TRASH_DAYS, config.PENDING_HOURS, failed))).fetchone()
            if not row:
                return {"removed": done, "failed": len(failed)}
            # 행을 잠근 채 내용을 먼저 지운다. 실패하면 행을 남겨 다음에 다시 한다.
            try:
                if row["fid"]:
                    await asyncio.wait_for(storage.delete(row["fid"]), 4)
            except (storage.StorageError, asyncio.TimeoutError):
                failed.append(row["id"])
                continue
            await conn.execute("DELETE FROM files WHERE id = %s", (row["id"],))
            await conn.execute("INSERT INTO audit_log (actor, action, target) VALUES ('job:cleanup', 'file.purge', %s)", (str(row["id"]),))
            done += 1


async def main():
    if sys.argv[1:] != ["cleanup"]:
        sys.exit("usage: python -m payuse.jobs cleanup")
    await storage.start()
    await db.start()
    try:
        result = await cleanup()
        print(result)
    finally:
        await db.stop()
        await storage.stop()
    sys.exit(1 if result["failed"] else 0)


if __name__ == "__main__":
    asyncio.run(main())
