"""읽기와 쓰기 접속을 나누고, 서버 상태를 요청과 별도로 주기 검사한다[A1][C9].

- 쓰기: 다중 호스트 + target_session_attrs=read-write
- 읽기: 다중 호스트 + target_session_attrs=any
- 응답하지 않는 서버는 다음 요청부터 뒤로 밀어, 요청마다 접속 제한 시간을 기다리지 않게 한다.
"""
import asyncio
import contextlib
import logging

import psycopg
from psycopg.rows import dict_row
from psycopg_pool import AsyncConnectionPool, PoolTimeout

from . import config

log = logging.getLogger("payuse.db")
FAILURES = (psycopg.OperationalError, psycopg.errors.ReadOnlySqlTransaction, psycopg.InterfaceError, PoolTimeout, asyncio.TimeoutError)


class Unavailable(Exception):
    """DB를 쓸 수 없음"""


def conninfo(hosts: list[str], attrs: str) -> str:
    return psycopg.conninfo.make_conninfo(
        host=",".join(hosts),
        dbname=config.DB_NAME,
        user=config.DB_USER,
        password=config.DB_PASSWORD,
        target_session_attrs=attrs,
        connect_timeout=config.DB_CONNECT_TIMEOUT,
        tcp_user_timeout=config.DB_STATEMENT_TIMEOUT * 1000,
        options=f"-c statement_timeout={config.DB_STATEMENT_TIMEOUT}s -c lock_timeout={config.DB_STATEMENT_TIMEOUT}s",
    )


class Database:
    def __init__(self):
        self.status: dict[str, str] = {}  # host -> primary | standby | down
        self.read_pool: AsyncConnectionPool | None = None
        self.write_pool: AsyncConnectionPool | None = None
        self._task: asyncio.Task | None = None
        self._closing: set[asyncio.Task] = set()
        self._changed = asyncio.Event()  # 서버 상태가 바뀔 때마다 새 것으로 바뀐다

    @property
    def writable(self) -> bool:
        return "primary" in self.status.values()

    async def start(self):
        await self._refresh()
        self._task = asyncio.create_task(self._monitor())

    async def stop(self):
        if self._task:
            self._task.cancel()
        for pool in (self.read_pool, self.write_pool):
            if pool:
                with contextlib.suppress(Exception):
                    await asyncio.wait_for(pool.close(timeout=1), 2)

    async def _monitor(self):
        while True:
            await asyncio.sleep(config.DB_PROBE_INTERVAL)
            try:
                await self._refresh()
            except Exception:
                log.exception("db probe failed")

    async def _probe(self, host: str) -> str:
        async def query():
            async with await psycopg.AsyncConnection.connect(conninfo([host], "any"), autocommit=True) as c:
                row = await (await c.execute("SELECT pg_is_in_recovery()")).fetchone()
                return "standby" if row[0] else "primary"

        task = asyncio.create_task(query())
        done, _ = await asyncio.wait({task}, timeout=config.DB_PROBE_TIMEOUT)
        if not done:
            # 멈춘 서버에서는 취소도 오래 걸릴 수 있어 기다리지 않는다.
            task.cancel()
            self._closing.add(task)
            task.add_done_callback(self._forget)
            return "down"
        try:
            return task.result()
        except Exception:
            return "down"

    def _forget(self, task: asyncio.Task):
        self._closing.discard(task)
        if not task.cancelled():
            task.exception()

    async def _refresh(self):
        result = await asyncio.gather(*(self._probe(h) for h in config.DB_HOSTS))
        status = dict(zip(config.DB_HOSTS, result))
        if status == self.status and self.read_pool:
            return
        log.warning("db status %s", status)
        order = sorted(config.DB_HOSTS, key=lambda h: ("primary", "standby", "down").index(status[h]))
        old = (self.read_pool, self.write_pool)
        self.read_pool = await self._open(conninfo(order, "any"))
        self.write_pool = await self._open(conninfo(order, "read-write")) if "primary" in result else None
        self.status = status
        self._changed.set()
        self._changed = asyncio.Event()
        for pool in old:
            if pool:
                t = asyncio.create_task(self._close(pool))
                self._closing.add(t)
                t.add_done_callback(self._forget)

    @staticmethod
    async def _open(info: str) -> AsyncConnectionPool:
        pool = AsyncConnectionPool(
            info, min_size=0, max_size=config.DB_POOL_MAX, timeout=config.DB_CONNECT_TIMEOUT, max_idle=60,
            reconnect_timeout=config.DB_CONNECT_TIMEOUT, kwargs={"row_factory": dict_row}, open=False,
        )
        await pool.open(wait=False)
        return pool

    @staticmethod
    async def _close(pool: AsyncConnectionPool):
        await asyncio.sleep(config.DB_STATEMENT_TIMEOUT)  # 진행 중인 요청이 끝날 시간을 준다
        await pool.close(timeout=1)

    @contextlib.asynccontextmanager
    async def _tx(self, pool: AsyncConnectionPool | None):
        if pool is None:
            raise Unavailable
        try:
            async with asyncio.timeout(config.DB_CONNECT_TIMEOUT + config.DB_STATEMENT_TIMEOUT):
                async with pool.connection() as conn:
                    yield conn
        except FAILURES as e:
            raise Unavailable from e

    def write(self):
        """쓰기 트랜잭션. Primary가 없으면 기다리지 않고 바로 Unavailable."""
        return self._tx(self.write_pool if self.writable else None)

    def read(self):
        return self._tx(self.read_pool)

    async def _guard(self, work):
        """work를 따로 실행하고, 오래 걸리거나 쓰던 서버가 멈춘 것이 확인되면 기다리지 않고 포기한다.

        멈춘 서버에서는 취소조차 응답을 기다리므로, 취소는 뒤에서 진행하게 둔다.
        포기한 쓰기가 나중에 반영될 수 있으므로, 중복되어도 안전한 작업에만 쓴다.
        """
        before = {h for h, s in self.status.items() if s != "down"}
        task = asyncio.create_task(work)
        loop = asyncio.get_running_loop()
        end = loop.time() + config.DB_GUARD_TIMEOUT
        while True:
            changed = asyncio.create_task(self._changed.wait())
            await asyncio.wait({task, changed}, timeout=max(0, end - loop.time()), return_when=asyncio.FIRST_COMPLETED)
            changed.cancel()
            if task.done():
                return task.result()
            lost = before - {h for h, s in self.status.items() if s != "down"}
            if lost or loop.time() >= end:
                task.cancel()
                self._closing.add(task)
                task.add_done_callback(self._forget)
                raise Unavailable

    async def run_write(self, fn):
        """fn(conn)을 쓰기 트랜잭션으로 실행한다. 멈춘 서버를 기다리지 않는다."""

        async def work():
            async with self.write() as conn:
                return await fn(conn)

        return await self._guard(work())

    async def fetch_strict(self, sql: str, params: tuple = ()) -> list[dict]:
        """권한과 폐기 확인용. 뒤처진 Standby를 피하려고 쓰기 서버를 먼저 읽고, 막 멈춘 순간이면 읽기 서버로 다시 시도한다."""
        if self.writable:
            try:

                async def query(conn):
                    return await (await conn.execute(sql, params)).fetchall()

                return await self.run_write(query)
            except Unavailable:
                pass
        return await self.fetch(sql, params)

    async def fetch(self, sql: str, params: tuple = ()) -> list[dict]:
        async def query():
            async with self.read() as conn:
                return await (await conn.execute(sql, params)).fetchall()

        pool = self.read_pool
        try:
            return await self._guard(query())
        except Unavailable:
            # 서버가 막 멈춘 순간이면, 상태 검사가 접속 순서를 바꿀 때까지 잠깐 기다렸다 한 번 더 한다.
            if self.read_pool is pool:
                try:
                    await asyncio.wait_for(self._changed.wait(), config.DB_PROBE_INTERVAL + config.DB_PROBE_TIMEOUT)
                except asyncio.TimeoutError:
                    pass
            return await self._guard(query())


db = Database()
