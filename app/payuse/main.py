import contextlib
import logging

import psycopg
from fastapi import FastAPI, Request
from fastapi.responses import JSONResponse

from . import files, shares, storage, teams
from .db import Unavailable, db

logging.basicConfig(level=logging.WARNING, format="%(levelname)s %(name)s %(message)s")
# httpx는 INFO에서 저장소 주소를 남긴다.
logging.getLogger("httpx").setLevel(logging.WARNING)
log = logging.getLogger("payuse")


@contextlib.asynccontextmanager
async def lifespan(_: FastAPI):
    await storage.start()
    await db.start()
    yield
    await db.stop()
    await storage.stop()


app = FastAPI(title="PayUse Cloud", docs_url=None, redoc_url=None, openapi_url=None, lifespan=lifespan)
app.include_router(teams.router)
app.include_router(files.router)
app.include_router(shares.router)


def unavailable(*_):
    return JSONResponse({"detail": "service unavailable"}, 503, headers={"Retry-After": "5"})


app.add_exception_handler(Unavailable, unavailable)
app.add_exception_handler(storage.StorageError, unavailable)


@app.exception_handler(psycopg.Error)
async def db_error(request: Request, exc: psycopg.Error):
    # 주소에는 토큰이 있을 수 있으므로 남기지 않는다.
    log.error("db error %s %s", type(exc).__name__, exc.sqlstate)
    return JSONResponse({"detail": "internal error"}, 500)


@app.get("/healthz")
async def healthz():
    """프로세스만 검사한다."""
    return {"ok": True}


@app.get("/readyz")
async def readyz():
    """DB 읽기까지만 검사한다. Primary가 없어도 읽을 수 있으면 준비된 것이다[A1]."""
    await db.fetch("SELECT 1")
    return {"ok": True, "writable": db.writable}
