"""대시보드 payuse.json을 만든다. 화면에서 고치지 않고 이 파일을 고친 뒤 다시 실행한다.

실행: python deploy/monitor/grafana/dashboards/make.py
"""
import json
import pathlib

DS = {"type": "prometheus", "uid": "prometheus"}
panels = []
x = y = 0


def add(title, exprs, kind="timeseries", w=8, h=7, unit="short", steps=None, decimals=None, opts=None):
    global x, y
    if x + w > 24:
        x, y = 0, y + 7
    targets = [{"refId": chr(65 + i), "datasource": DS, "expr": e, "legendFormat": leg, "instant": kind == "stat"} for i, (e, leg) in enumerate(exprs)]
    defaults = {"unit": unit, "thresholds": {"mode": "absolute", "steps": [{"color": c, "value": v} for v, c in (steps or [(None, "green")])]}}
    if decimals is not None:
        defaults["decimals"] = decimals
    panels.append({"id": len(panels) + 1, "title": title, "type": kind, "datasource": DS, "gridPos": {"x": x, "y": y, "w": w, "h": h},
                   "targets": targets, "fieldConfig": {"defaults": defaults, "overrides": []}, "options": opts or {}})
    x += w


add("가용성 (최근 24시간)", [('avg_over_time(probe_success{job="vip"}[24h])', "")], "stat", 6, unit="percentunit", decimals=3, steps=[(None, "red"), (0.95, "orange"), (0.995, "green")])
add("목록 API p95 (5분)", [("payuse:list_p95_seconds:5m", "")], "stat", 6, unit="s", decimals=3, steps=[(None, "green"), (0.3, "red")])
add("DB 복제 지연", [("payuse_db_replication_lag_seconds", "")], "stat", 6, unit="s", steps=[(None, "green"), (60, "red")])
add("volume 서버", [("payuse_volume_servers", "")], "stat", 6, steps=[(None, "red"), (2, "green")])
add("울리는 알림", [('max by (alertname) (ALERTS{alertstate="firing"})', "{{alertname}}")], w=24, opts={"legend": {"displayMode": "table", "placement": "right", "calcs": []}})
add("외부 검사 성공률 (5분)", [("payuse:availability:5m", "VIP")], unit="percentunit")
add("검사 응답 시간", [('probe_duration_seconds{job="vip"}', "VIP")], unit="s")
add("목록 API 지연", [("payuse:list_p95_seconds:5m", "p95"), ("histogram_quantile(0.5, sum by (le) (rate(payuse_list_seconds_bucket[5m])))", "p50")], unit="s")
add("응답 코드별 요청", [("sum by (class) (rate(payuse_responses_total[5m]))", "{{class}}")], unit="reqps")
add("Primary 수와 Standby 수", [("payuse_db_primaries", "primary"), ("payuse_db_replicas", "standby"), ("payuse_db_wal_receivers", "WAL 수신")])
add("계량 수집 후 경과 시간", [("payuse_meter_age_seconds", "{{node}}")], unit="s")
add("링크별 분당 다운로드 상위 5개", [("payuse_link_downloads_per_minute", "{{rank}}위")])
add("ufw 차단 (5분)", [("increase(payuse_ufw_block_total[5m])", "{{node}} 전체"), ("increase(payuse_ufw_out_block_total[5m])", "{{node}} 나감 차단"), ("increase(payuse_ufw_out_unlisted_total[5m])", "{{node}} 나감 목록 밖(기록만)")])
add("CPU 사용률", [('1 - avg by (node) (rate(node_cpu_seconds_total{mode="idle"}[2m]))', "{{node}}")], unit="percentunit")
add("메모리 사용률", [("1 - node_memory_MemAvailable_bytes / node_memory_MemTotal_bytes", "{{node}}")], unit="percentunit")
add("디스크 사용률", [('1 - node_filesystem_avail_bytes{mountpoint="/",fstype!~"tmpfs|overlay"} / node_filesystem_size_bytes{mountpoint="/",fstype!~"tmpfs|overlay"}', "{{node}}")], unit="percentunit")
add("지표 수집 상태", [("up", "{{job}} {{node}}{{instance}}")])

board = {"uid": "payuse", "title": "PayUse Cloud", "timezone": "Asia/Seoul", "schemaVersion": 39, "refresh": "15s", "editable": False,
         "time": {"from": "now-1h", "to": "now"}, "panels": panels}
pathlib.Path(__file__).with_name("payuse.json").write_text(json.dumps(board, ensure_ascii=False, indent=1) + "\n", encoding="utf-8", newline="\n")
