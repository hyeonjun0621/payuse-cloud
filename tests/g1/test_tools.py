"""probe.py와 analyze.py를 로컬 가짜 HTTPS 서버로 시험한다. 실행: python tests/g1/test_tools.py"""
import http.server
import pathlib
import re
import ssl
import subprocess
import sys
import tempfile
import threading
import time

HERE = pathlib.Path(__file__).resolve().parent
node = {"name": "web-1"}


class H(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        body = f"node={node['name']}\n".encode()
        self.send_response(200)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *a):
        pass


def serve(port, cert, key):
    s = http.server.ThreadingHTTPServer(("127.0.0.1", port), H)
    c = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    c.load_cert_chain(cert, key)
    s.socket = c.wrap_socket(s.socket, server_side=True)
    threading.Thread(target=s.serve_forever, daemon=True).start()
    return s


def main():
    with tempfile.TemporaryDirectory() as d:
        cert, key, out = f"{d}/c.pem", f"{d}/k.pem", f"{d}/o.csv"
        subprocess.run(["openssl", "req", "-x509", "-newkey", "rsa:2048", "-nodes", "-days", "1", "-subj", "//CN=t" if sys.platform == "win32" else "/CN=t",
                        "-keyout", key, "-out", cert], check=True, capture_output=True)
        s = serve(0, cert, key)
        port = s.server_address[1]
        pr = subprocess.Popen([sys.executable, str(HERE / "probe.py"), "127.0.0.1", out, "--port", str(port), "--seconds", "12"])
        time.sleep(4)
        s.shutdown(); s.server_close(); t0 = time.time()
        time.sleep(3)
        node["name"] = "web-2"
        s = serve(port, cert, key); down = time.time() - t0
        pr.wait()
        s.shutdown()
        r = subprocess.run([sys.executable, str(HERE / "analyze.py"), out], capture_output=True, text=True, check=True).stdout
        print(r)
        m = re.findall(r"duration=([\d.]+)s failed=(\d+) (\S+) -> (\S+)", r)
        assert len(m) == 1, "expected one outage"
        assert abs(float(m[0][0]) - down) < 0.5, (m, down)
        assert m[0][2:] == ("web-1", "web-2")
        print(f"tool test passed: actual downtime {down:.2f}s, measured {m[0][0]}s")


main()
