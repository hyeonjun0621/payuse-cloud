"""VIP 요청을 일정 간격으로 보내 시각과 결과를 CSV로 남긴다.

사용법: python tests/g1/probe.py 주소 출력.csv [--seconds 300] [--interval 0.2] [--timeout 1.0]
앞선 요청이 늦어져도 간격이 밀리지 않게 요청마다 따로 보낸다. 연결을 재사용하지 않는다.
CSV에는 대상 주소를 적지 않는다.
"""
import argparse
import concurrent.futures
import csv
import datetime
import http.client
import ssl
import threading
import time


def main():
    p = argparse.ArgumentParser()
    p.add_argument("host")
    p.add_argument("out")
    p.add_argument("--port", type=int, default=443)
    p.add_argument("--seconds", type=float, default=300)
    p.add_argument("--interval", type=float, default=0.2)
    p.add_argument("--timeout", type=float, default=1.0)
    a = p.parse_args()
    ctx = ssl.create_default_context()
    ctx.check_hostname = False
    ctx.verify_mode = ssl.CERT_NONE  # G1은 자체 서명 인증서를 쓴다
    lock = threading.Lock()
    last = {"key": None}

    with open(a.out, "w", newline="", encoding="utf-8") as fh:
        w = csv.writer(fh, lineterminator="\n")
        w.writerow(["seq", "sent_at", "ok", "node", "ms", "error"])

        def one(seq):
            sent = datetime.datetime.now().astimezone()
            t0 = time.perf_counter()
            ok, node, err = 0, "", ""
            conn = http.client.HTTPSConnection(a.host, a.port, timeout=a.timeout, context=ctx)
            try:
                conn.request("GET", "/healthz")
                res = conn.getresponse()
                body = res.read(200).decode("utf-8", "replace").strip()
                ok = int(res.status == 200 and body.startswith("node="))
                node = body[5:] if ok else ""
                err = "" if ok else f"http {res.status}"
            except Exception as e:  # 모든 실패를 실패로 기록한다
                err = type(e).__name__
            finally:
                conn.close()
            ms = round((time.perf_counter() - t0) * 1000, 1)
            with lock:
                w.writerow([seq, sent.isoformat(timespec="milliseconds"), ok, node, ms, err])
                fh.flush()
                key = node or "FAIL"
                if key != last["key"]:
                    print(sent.strftime("%H:%M:%S.%f")[:-3], key, err, flush=True)
                    last["key"] = key

        start = time.perf_counter()
        n = int(a.seconds / a.interval)
        with concurrent.futures.ThreadPoolExecutor(max_workers=64) as ex:
            try:
                for i in range(n):
                    delay = start + i * a.interval - time.perf_counter()
                    if delay > 0:
                        time.sleep(delay)
                    ex.submit(one, i)
            except KeyboardInterrupt:
                print("stopping")


main()
