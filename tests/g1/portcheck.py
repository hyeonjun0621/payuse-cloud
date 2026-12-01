"""DESIGN 3.2 허용 목록을 다른 VM에서 검사한다 (VM 안에서 python3로 실행).

사용법: python3 portcheck.py ops|web-1|web-2|data-1|data-2
open/refused = 방화벽을 지남 (refused는 아직 서비스가 없다는 뜻), timeout = 막힘
"""
import concurrent.futures
import socket
import sys

NET = "192.168.10."
IP = {"vip": NET + "10", "web-1": NET + "11", "web-2": NET + "12", "data-1": NET + "21", "data-2": NET + "22", "ops": NET + "31"}
PORTS = [22, 80, 443, 3000, 4444, 5432, 8080, 9090, 9100, 9102, 9333, 18080, 19333]
ALLOW = {
    "web": {22: {"ops"}, 443: {"ops"}, 8080: {"web"}, 9100: {"ops"}, 9102: {"ops"}},
    "data": {22: {"ops"}, 5432: {"web", "data", "ops"}, 8080: {"web", "data", "ops"}, 9333: {"web", "data", "ops"},
             18080: {"web", "data", "ops"}, 19333: {"web", "data", "ops"}, 9100: {"ops"}},
    "ops": {9333: {"web", "data", "ops"}, 19333: {"web", "data", "ops"}},
}
role = lambda n: "web" if n in ("web-1", "web-2", "vip") else n.split("-")[0]


def state(ip, port):
    s = socket.socket()
    s.settimeout(2)
    try:
        s.connect((ip, port))
        return "open"
    except ConnectionRefusedError:
        return "refused"
    except (TimeoutError, OSError):
        return "timeout"
    finally:
        s.close()


def main():
    me = sys.argv[1]
    jobs = [(n, p) for n in IP if n != me and not (n == "vip" and me.startswith("web")) for p in PORTS]
    with concurrent.futures.ThreadPoolExecutor(32) as ex:
        res = list(ex.map(lambda j: state(IP[j[0]], j[1]), jobs))
    bad = 0
    for (n, p), st in zip(jobs, res):
        allowed = role(me) in ALLOW[role(n)].get(p, set())
        if (st != "timeout") != allowed:
            bad += 1
            print(f"MISMATCH {me} -> {n}:{p} expected={'allow' if allowed else 'block'} got={st}")
    print(f"{me}: checked={len(jobs)} mismatch={bad}")
    sys.exit(1 if bad else 0)


main()
