"""ops의 Prometheus에서 구간 값을 JSON으로 꺼낸다. 사용법: python3 prom.py 시작(초) 끝(초)"""
import json
import sys
import urllib.parse
import urllib.request

start, end = float(sys.argv[1]), float(sys.argv[2])
step = 15 if end - start < 7200 else 60
ROOT = 'mountpoint="/",fstype!~"tmpfs|overlay"'
DISK = 'device=~"(vd|sd)[a-z]"'
NET = 'device!~"lo|docker.*|br-.*|veth.*"'
Q = {
    "cpu": '1 - avg by (node) (rate(node_cpu_seconds_total{mode="idle"}[1m]))',
    "cpu_iowait": 'avg by (node) (rate(node_cpu_seconds_total{mode="iowait"}[1m]))',
    "cpu_steal": 'avg by (node) (rate(node_cpu_seconds_total{mode="steal"}[1m]))',
    "cpu_softirq": 'avg by (node) (rate(node_cpu_seconds_total{mode="softirq"}[1m]))',
    "load1": "node_load1",
    "memory": "1 - node_memory_MemAvailable_bytes / node_memory_MemTotal_bytes",
    "disk": f"1 - node_filesystem_avail_bytes{{{ROOT}}} / node_filesystem_size_bytes{{{ROOT}}}",
    "disk_busy": f"sum by (node) (rate(node_disk_io_time_seconds_total{{{DISK}}}[1m]))",
    "disk_write_bytes": f"sum by (node) (rate(node_disk_written_bytes_total{{{DISK}}}[1m]))",
    "disk_read_bytes": f"sum by (node) (rate(node_disk_read_bytes_total{{{DISK}}}[1m]))",
    "net_in_bytes": f"sum by (node) (rate(node_network_receive_bytes_total{{{NET}}}[1m]))",
    "net_out_bytes": f"sum by (node) (rate(node_network_transmit_bytes_total{{{NET}}}[1m]))",
    "replication_lag": "payuse_db_replication_lag_seconds",
    "responses": "sum by (class) (rate(payuse_responses_total[1m]))",
    "probe_success": 'probe_success{job="vip"}',
}
out = {"start": start, "end": end, "step": step, "queries": Q, "data": {}}
for name, q in Q.items():
    body = urllib.parse.urlencode({"query": q, "start": start, "end": end, "step": step}).encode()
    with urllib.request.urlopen("http://127.0.0.1:9090/api/v1/query_range", body, timeout=30) as r:
        found = json.load(r)["data"]["result"]
    out["data"][name] = [{"labels": {k: v for k, v in x["metric"].items() if k in ("node", "class")}, "values": x["values"]} for x in found]
json.dump(out, sys.stdout, separators=(",", ":"))
