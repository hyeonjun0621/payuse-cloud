"""nginx 접근 로그 읽기. DB를 쓰지 않으므로 따로 시험할 수 있다.

- 완성된 줄(줄바꿈으로 끝난 줄)만 읽는다. 부분 줄은 다음에 이어서 읽는다.
- 파일은 첫 줄의 해시로 구별한다. 이름이 바뀌어도(순환) 같은 파일로 알아보고, inode가 재사용돼도 헷갈리지 않는다.
"""
import dataclasses
import datetime
import hashlib
import json
import pathlib
import re
import uuid

CONTENT = re.compile(r"^/api/files/[0-9a-f-]{36}/content$")
RID = re.compile(r"^[0-9a-f]{32}$")
MAX_BATCH = 4 * 1024 * 1024


@dataclasses.dataclass
class Entry:
    request_id: str
    team: uuid.UUID | None
    link: uuid.UUID | None
    bytes: int
    at: datetime.datetime
    status: int
    download: bool
    listing: bool
    seconds: float


def _uuid(v) -> uuid.UUID | None:
    try:
        return uuid.UUID(v)
    except (ValueError, AttributeError, TypeError):
        return None


def parse(line: bytes) -> Entry | None:
    """형식이 다르면 None"""
    try:
        d = json.loads(line)
        rid, status, body = d["request_id"], int(d["status"]), int(d["body"])
        at = datetime.datetime.fromisoformat(d["time"])
        if not RID.match(rid) or body < 0 or at.tzinfo is None:
            return None
        uri = d["uri"]
        return Entry(
            request_id=rid, team=_uuid(d.get("team")), link=_uuid(d.get("link")), bytes=body, at=at, status=status,
            download=d["method"] == "GET" and (uri == "/s/-" or bool(CONTENT.match(uri))),
            listing=d["method"] == "GET" and uri == "/api/files", seconds=float(d["seconds"]),
        )
    except (ValueError, KeyError, TypeError):
        return None


def identity(path: pathlib.Path) -> str | None:
    """첫 줄이 완성된 파일만 이름을 갖는다."""
    with open(path, "rb") as f:
        first = f.readline(65536)
    return hashlib.sha256(first).hexdigest() if first.endswith(b"\n") else None


def files(folder: pathlib.Path) -> list[pathlib.Path]:
    """오래된 것부터 access.log.7 … access.log.1, access.log"""

    def age(p: pathlib.Path) -> int:
        tail = p.name.removeprefix("access.log").lstrip(".")
        return int(tail) if tail.isdigit() else 0

    found = [p for p in folder.glob("access.log*") if p.name == "access.log" or p.name.rpartition(".")[2].isdigit()]
    return sorted(found, key=age, reverse=True)


def read(path: pathlib.Path, offset: int) -> tuple[list[bytes], int]:
    """offset 뒤의 완성된 줄과 새 offset. 한 번에 MAX_BATCH까지만 읽는다."""
    with open(path, "rb") as f:
        f.seek(offset)
        data = f.read(MAX_BATCH)
    end = data.rfind(b"\n") + 1
    return data[:end].splitlines(), offset + end
