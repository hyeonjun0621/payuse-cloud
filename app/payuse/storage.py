"""SeaweedFS 접근. 파일을 통째로 메모리에 올리지 않고 조각으로 주고받는다."""
import asyncio
import hashlib
import secrets
import time
from typing import AsyncIterator

import httpx

from . import config


class StorageError(Exception):
    """저장소 장애"""


class BadUpload(Exception):
    """받은 길이가 Content-Length와 다름"""


CHUNK = 256 * 1024
_client: httpx.AsyncClient | None = None
_locations: dict[str, tuple[float, list[str]]] = {}


async def start():
    global _client
    _client = httpx.AsyncClient(
        timeout=httpx.Timeout(config.WEED_TIMEOUT),
        limits=httpx.Limits(max_connections=200, max_keepalive_connections=20),
        # 압축된 응답을 받으면 체크섬과 길이가 달라진다.
        headers={"Accept-Encoding": "identity"},
    )


async def stop():
    if _client:
        await _client.aclose()


async def _master(path: str, params: dict) -> dict:
    last: Exception | None = None
    for m in config.WEED_MASTERS:
        try:
            r = await _client.get(f"http://{m}{path}", params=params, timeout=httpx.Timeout(config.WEED_TIMEOUT, connect=1.5))
            body = r.json()
            if r.status_code < 400 and not body.get("error"):
                return body
            last = StorageError(f"master status {r.status_code}")
        except (httpx.HTTPError, ValueError) as e:
            last = e
    raise StorageError("no master available") from last


async def assign() -> tuple[str, str]:
    """쓸 수 있는 volume이 모두 차면 SeaweedFS가 새 volume을 만드는 동안(T2에서 약 1.2초) 거절한다.
    그 사이의 업로드가 바로 503이 되지 않도록 잠깐 기다렸다가 다시 묻는다 (ISSUES L13)."""
    for attempt in range(config.WEED_ASSIGN_RETRIES + 1):
        try:
            b = await _master("/dir/assign", {"replication": config.WEED_REPLICATION})
            return b["fid"], b["url"]
        except (StorageError, KeyError) as e:
            if attempt == config.WEED_ASSIGN_RETRIES:
                raise StorageError("assign failed") from e
            await asyncio.sleep(config.WEED_ASSIGN_RETRY_SECONDS)


async def _lookup(fid: str) -> list[str]:
    vid = fid.split(",")[0]
    hit = _locations.get(vid)
    if hit and hit[0] > time.monotonic():
        return hit[1]
    b = await _master("/dir/lookup", {"volumeId": vid})
    urls = [x["url"] for x in b.get("locations", [])]
    if not urls:
        raise StorageError("volume not found")
    _locations[vid] = (time.monotonic() + 5, urls)
    return urls


async def put(fid: str, url: str, size: int, chunks: AsyncIterator[bytes]) -> str:
    """조각을 그대로 흘려보내며 sha256을 계산한다."""
    boundary = secrets.token_hex(16)
    # 사용자 파일 이름은 저장소에 넘기지 않는다.
    head = (f'--{boundary}\r\nContent-Disposition: form-data; name="file"; filename="blob"\r\n'
            "Content-Type: application/octet-stream\r\n\r\n").encode()
    tail = f"\r\n--{boundary}--\r\n".encode()
    digest = hashlib.sha256()
    failure: list[Exception] = []

    async def body():
        seen = 0
        yield head
        try:
            async for c in chunks:
                seen += len(c)
                if seen > size:
                    raise BadUpload
                digest.update(c)
                yield c
            if seen != size:
                raise BadUpload
        except Exception as e:
            failure.append(e)
            raise
        yield tail

    try:
        r = await _client.post(
            f"http://{url}/{fid}", content=body(), timeout=httpx.Timeout(config.WEED_UPLOAD_TIMEOUT, connect=2),
            headers={"Content-Type": f"multipart/form-data; boundary={boundary}", "Content-Length": str(len(head) + size + len(tail))},
        )
    except Exception as e:
        if failure:
            raise failure[0]
        if isinstance(e, (httpx.HTTPError, httpx.StreamError)):
            raise StorageError("upload failed") from e
        raise
    if r.status_code >= 300:
        raise StorageError(f"upload status {r.status_code}")
    return digest.hexdigest()


async def open_stream(fid: str) -> tuple[httpx.Response, AsyncIterator[bytes]]:
    """살아 있는 복제본을 찾아 연다. 첫 응답 전에 실패한 복제본은 건너뛴다."""
    last: Exception | None = None
    for url in await _lookup(fid):
        try:
            req = _client.build_request("GET", f"http://{url}/{fid}", timeout=httpx.Timeout(config.WEED_TIMEOUT, connect=1.5))
            r = await _client.send(req, stream=True)
            if r.status_code == 200:
                return r, r.aiter_raw(CHUNK)
            last = StorageError(f"read status {r.status_code}")
            await r.aclose()
        except httpx.HTTPError as e:
            last = e
    _locations.pop(fid.split(",")[0], None)
    raise StorageError("no replica available") from last


async def sha256_of(fid: str) -> tuple[str, int]:
    r, it = await open_stream(fid)
    digest, n = hashlib.sha256(), 0
    try:
        async for c in it:
            digest.update(c)
            n += len(c)
    except httpx.HTTPError as e:
        raise StorageError("read back failed") from e
    finally:
        await r.aclose()
    return digest.hexdigest(), n


async def delete(fid: str):
    """없는 파일은 이미 지워진 것으로 본다."""
    last: Exception | None = None
    for url in await _lookup(fid):
        try:
            r = await _client.delete(f"http://{url}/{fid}", timeout=httpx.Timeout(config.WEED_TIMEOUT, connect=1.5))
            if r.status_code in (200, 202, 404):
                return
            last = StorageError(f"delete status {r.status_code}")
        except httpx.HTTPError as e:
            last = e
    raise StorageError("delete failed") from last


async def delete_quietly(fid: str):
    try:
        await asyncio.wait_for(delete(fid), 5)
    except (StorageError, asyncio.TimeoutError):
        pass  # pending 정리 작업이 다시 지운다
