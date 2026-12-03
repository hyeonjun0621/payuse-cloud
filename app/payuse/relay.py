"""계량 로그 중계 (S1 개선, ops에서 실행): python -m payuse.relay

web의 nginx가 syslog(UDP)로 보낸 접근 로그 한 줄을 보낸 web별 파일(/ship/<IP>/access.log)에 그대로 쓴다.
ops의 계량 수집기가 그 파일을 읽어 DB에 넣는다. 같은 request_id라 web의 수집기와 겹쳐도 한 번만 과금된다.

- 허용한 web 주소에서 온 것만 받는다(ufw도 막지만 한 번 더 확인).
- 파일이 커지면 nginx 로그와 같은 이름(access.log.1 … .7)으로 순환한다. 수집기는 첫 줄 해시로 파일을 알아본다.
- UDP라 일부가 빠질 수 있다. 빠진 줄은 web의 파일에 남아 있으면 web의 수집기가 채운다.
"""
import asyncio
import logging
import os
import pathlib

log = logging.getLogger("payuse.relay")
LISTEN = os.environ.get("RELAY_LISTEN", "127.0.0.1:5140")
SOURCES = set(os.environ.get("RELAY_SOURCES", "").split())
FOLDER = pathlib.Path(os.environ.get("RELAY_DIR", "/ship"))
MAX_BYTES = int(os.environ.get("RELAY_MAX_BYTES", 100_000_000))
KEEP = 7


def line_of(message: bytes) -> bytes | None:
    """syslog 머리말("<190>Dec  3 10:00:00 web-1 payuse: ")을 떼고 JSON 한 줄만 남긴다."""
    start, end = message.find(b"{"), message.rstrip().rfind(b"}")
    if start < 0 or end < start or b"\n" in message[start:end]:
        return None
    return message[start:end + 1] + b"\n"


class Writer:
    def __init__(self, folder: pathlib.Path):
        self.folder = folder
        folder.mkdir(parents=True, exist_ok=True)
        self.path = folder / "access.log"
        self.f = open(self.path, "ab")

    def write(self, line: bytes):
        self.f.write(line)
        self.f.flush()
        if self.f.tell() >= MAX_BYTES:
            self.rotate()

    def rotate(self):
        self.f.close()
        for i in range(KEEP - 1, 0, -1):
            old = self.folder / f"access.log.{i}"
            if old.exists():
                old.replace(self.folder / f"access.log.{i + 1}")
        self.path.replace(self.folder / "access.log.1")
        self.f = open(self.path, "ab")


class Relay(asyncio.DatagramProtocol):
    def __init__(self):
        self.writers: dict[str, Writer] = {}
        self.dropped = 0

    def datagram_received(self, data: bytes, addr):
        ip = addr[0]
        line = line_of(data)
        if ip not in SOURCES or line is None:
            self.dropped += 1
            if self.dropped % 100 == 1:
                log.warning("dropped %s messages (last from %s)", self.dropped, ip)
            return
        if ip not in self.writers:
            self.writers[ip] = Writer(FOLDER / ip)
        self.writers[ip].write(line)


async def main():
    logging.basicConfig(level=logging.WARNING, format="%(levelname)s %(name)s %(message)s")
    if not SOURCES:
        raise SystemExit("RELAY_SOURCES is empty")
    host, port = LISTEN.rsplit(":", 1)
    loop = asyncio.get_running_loop()
    await loop.create_datagram_endpoint(Relay, local_addr=(host, int(port)))
    await asyncio.Event().wait()


if __name__ == "__main__":
    asyncio.run(main())
