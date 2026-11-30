"""내 PC(VPN)에서 공용 IP의 포트를 검사한다. 443과 2201만 열려 있어야 한다.

사용법: python tests/g1/external.py 공용IP
"""
import concurrent.futures
import socket
import sys

PORTS = [22, 80, 443, 2201, 2202, 3000, 5432, 8080, 9090, 9100, 9333]
EXPECT = {443, 2201}


def is_open(port):
    s = socket.socket()
    s.settimeout(3)
    try:
        s.connect((sys.argv[1], port))
        return True
    except OSError:
        return False
    finally:
        s.close()


with concurrent.futures.ThreadPoolExecutor(16) as ex:
    opened = {p for p, o in zip(PORTS, ex.map(is_open, PORTS)) if o}
print("open:", sorted(opened), "expected:", sorted(EXPECT))
sys.exit(opened != EXPECT)
