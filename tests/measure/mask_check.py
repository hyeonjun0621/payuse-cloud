"""공개 전 검사: evidence와 docs에 공용 IPv4, 공유 토큰, 로그인 토큰이 없는지 본다. 이미지는 사람이 본다.

사용법: python tests/measure/mask_check.py. 값은 출력하지 않고 파일과 줄 번호만 낸다.
"""
import gzip
import ipaddress
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
IP = re.compile(r"(?<![\d.])(?:\d{1,3}\.){3}\d{1,3}(?![\d.])")
SECRET = re.compile(r"/s/[A-Za-z0-9_-]{20,64}|eyJ[A-Za-z0-9_-]{10,}\.|Bearer [A-Za-z0-9]|X-Api-Key[\"': ]+[A-Za-z0-9_-]{20,}", re.I)
OK = {"8.8.8.8", "1.1.1.1", "4.19.2.0"}  # 마지막은 CloudStack 버전


def public(s):
    try:
        return ipaddress.ip_address(s).is_global and s not in OK
    except ValueError:
        return False


bad = n = 0
for base in ("evidence", "docs"):
    for p in sorted((ROOT / base).rglob("*")):
        if not p.is_file() or p.suffix in (".png", ".jpg", ".pdf", ".docx"):
            continue
        raw = gzip.decompress(p.read_bytes()) if p.suffix == ".gz" else p.read_bytes()
        n += 1
        for i, line in enumerate(raw.decode("utf-8", "replace").splitlines(), 1):
            if line.startswith("kernel "):  # 버전이 주소처럼 보일 수 있다
                continue
            hits = ["public ip"] * any(public(x) for x in IP.findall(line)) + ["token"] * bool(SECRET.search(line))
            for h in hits:
                bad += 1
                print(f"{p.relative_to(ROOT).as_posix()}:{i} {h}")
print(f"files={n} found={bad}")
sys.exit(1 if bad else 0)
