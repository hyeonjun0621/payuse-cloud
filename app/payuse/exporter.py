"""ops에서 DB와 저장소 상태를 Prometheus 지표로 낸다: python -m payuse.exporter

링크 ID를 라벨로 쓰지 않는다. 링크별 집계는 DB에서 계산하고 상위 5개의 값만 순위로 낸다.
payuse_monitor 계정은 필요한 표만 읽을 수 있다.
"""
import http.server
import json
import os
import urllib.request

import psycopg

HOSTS = [h for h in os.environ["DATA_DB_CSV"].split(",") if h]
MASTERS = [m for m in os.environ["MASTERS"].split(",") if m]
PASSWORD = os.environ["PG_MONITOR_PASSWORD"]
LISTEN = os.environ.get("EXPORTER_LISTEN", "127.0.0.1:9103")

TOP = """
SELECT count(*) AS n FROM usage_download
 WHERE link_id IS NOT NULL AND at > now() - interval '5 minutes'
 GROUP BY link_id ORDER BY n DESC LIMIT 5
"""


def query(host, *sqls):
    with psycopg.connect(host=host, dbname="payuse", user="payuse_monitor", password=PASSWORD, connect_timeout=3,
                         options="-c statement_timeout=3s", autocommit=True) as c:
        return [c.execute(s).fetchall() for s in sqls]


def database(out):
    primaries, source = 0, None
    for h in HOSTS:
        up, role = 0, "down"
        try:
            (r,), = query(h, "SELECT pg_is_in_recovery()")
            up, role = 1, "standby" if r[0] else "primary"
        except psycopg.Error:
            pass
        out.append(f'payuse_db_up{{host="{h}",role="{role}"}} {up}')
        if role == "primary":
            primaries += 1
            source = h
        elif role == "standby" and source is None:
            source = h
    out.append(f"payuse_db_primaries {primaries}")
    if primaries:
        # 쉬고 있으면 replay_lag가 NULL이다. 끊기면 행이 없어 replicas가 0이 된다.
        rep, slots = query(
            source,
            "SELECT count(*), coalesce(max(extract(epoch FROM replay_lag)), 0) FROM pg_stat_replication WHERE state = 'streaming' AND application_name <> 'pg_receivewal'",
            "SELECT count(*) FROM pg_stat_replication WHERE state = 'streaming' AND application_name = 'pg_receivewal'",
        )
        out.append(f"payuse_db_replicas {rep[0][0]}")
        out.append(f"payuse_db_replication_lag_seconds {rep[0][1]}")
        out.append(f"payuse_db_wal_receivers {slots[0][0]}")
    if source:
        beat, top = query(source, "SELECT node, extract(epoch FROM now() - updated_at) FROM meter_positions WHERE log_id = 'heartbeat'", TOP)
        for node, age in beat:
            out.append(f'payuse_meter_age_seconds{{node="{node}"}} {age}')
        counts = [r[0] for r in top] + [0] * 5
        for i in range(5):
            out.append(f'payuse_link_downloads_per_minute{{rank="{i + 1}"}} {counts[i] / 5}')


def storage(out):
    for m in MASTERS:
        try:
            with urllib.request.urlopen(f"http://{m}/dir/status", timeout=3) as r:
                topology = json.load(r)["Topology"]
            nodes = [n for dc in topology.get("DataCenters") or [] for rack in dc.get("Racks") or [] for n in rack.get("DataNodes") or []]
            out.append(f"payuse_volume_servers {len(nodes)}")
            return
        except (OSError, ValueError, KeyError):
            continue
    raise OSError("no master")


def collect() -> str:
    out = []
    for name, fn in (("database", database), ("storage", storage)):
        part, ok = [], 1
        try:
            fn(part)
        except Exception as e:  # 한쪽이 실패해도 나머지는 낸다
            ok = 0
            print("scrape failed", name, type(e).__name__, flush=True)
        out += part
        out.append(f'payuse_scrape_ok{{part="{name}"}} {ok}')
    return "\n".join(out) + "\n"


class Handler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path != "/metrics":
            self.send_error(404)
            return
        body = collect().encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/plain; version=0.0.4")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *a):
        pass


if __name__ == "__main__":
    host, port = LISTEN.rsplit(":", 1)
    http.server.ThreadingHTTPServer((host, int(port)), Handler).serve_forever()
