"""DB 없이 하는 계량·청구 시험. 실행: python tests/unit/test_metering.py"""
import datetime
import json
import pathlib
import sys
import tempfile
import unittest
import uuid
from decimal import Decimal

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[2] / "app"))
from payuse import accesslog, billing  # noqa: E402

TEAM = str(uuid.uuid4())


def line(n, **kw):
    d = {"time": "2026-12-01T10:00:00+09:00", "request_id": f"{n:032x}", "method": "GET", "uri": "/s/-", "status": 200,
         "body": 100, "team": TEAM, "link": "", "file": "", "cache": "HIT", "seconds": 0.01}
    return (json.dumps({**d, **kw}) + "\n").encode()


class Log(unittest.TestCase):
    def setUp(self):
        self.t = tempfile.TemporaryDirectory()
        self.d = pathlib.Path(self.t.name)
        self.log = self.d / "access.log"
        self.pos = {}

    def tearDown(self):
        self.t.cleanup()

    def collect(self):
        """수집기와 같은 순서로 읽는다."""
        out = []
        for p in accesslog.files(self.d):
            i = accesslog.identity(p)
            if i is None:
                continue
            lines, self.pos[i] = accesslog.read(p, self.pos.get(i, 0))
            out += [e.request_id for e in map(accesslog.parse, lines) if e]
        return [int(x, 16) for x in out]

    def append(self, data, name="access.log"):
        with open(self.d / name, "ab") as f:
            f.write(data)

    def test_partial_line_is_read_once_when_complete(self):
        whole = line(2)
        self.append(line(1) + whole[:40])
        self.assertEqual(self.collect(), [1])
        self.assertEqual(self.collect(), [])
        self.append(whole[40:])
        self.assertEqual(self.collect(), [2])

    def test_partial_first_line(self):
        self.append(line(1)[:30])
        self.assertEqual(self.collect(), [])
        self.append(line(1)[30:])
        self.assertEqual(self.collect(), [1])

    def test_rotation_loses_and_repeats_nothing(self):
        self.append(line(1) + line(2))
        self.assertEqual(self.collect(), [1, 2])
        self.append(line(3))
        self.log.rename(self.d / "access.log.1")
        self.append(line(4), "access.log.1")  # nginx가 다시 열기 전까지 옛 파일에 계속 쓴다
        self.append(line(5))
        self.assertEqual(self.collect(), [3, 4, 5])
        (self.d / "access.log.1").rename(self.d / "access.log.2")
        self.log.rename(self.d / "access.log.1")
        self.append(line(6))
        self.assertEqual(self.collect(), [6])

    def test_restart_from_saved_position(self):
        self.append(line(1) + line(2))
        self.collect()
        saved = dict(self.pos)
        self.append(line(3))
        self.pos = saved
        self.assertEqual(self.collect(), [3])
        self.pos = {}  # 위치를 잃으면 모두 다시 읽고, 중복은 DB의 request_id가 막는다
        self.assertEqual(self.collect(), [1, 2, 3])

    def test_order_and_unrelated_files(self):
        for n in ("access.log", "access.log.1", "access.log.2", "access.log.10", "access.log.gz", "error.log"):
            (self.d / n).write_bytes(line(1))
        self.assertEqual([p.name for p in accesslog.files(self.d)], ["access.log.10", "access.log.2", "access.log.1", "access.log"])

    def test_parse(self):
        e = accesslog.parse(line(1, body=7))
        self.assertTrue(e.download and e.bytes == 7 and str(e.team) == TEAM and e.link is None)
        self.assertTrue(accesslog.parse(line(1, uri=f"/api/files/{uuid.uuid4()}/content")).download)
        self.assertFalse(accesslog.parse(line(1, uri="/api/files")).download)
        self.assertFalse(accesslog.parse(line(1, method="POST")).download)
        for bad in (b"not json\n", b"{}\n", b"[]\n", b"1\n", line(1, request_id="x"), line(1, body=-1), line(1, time="x"), line(1, time="2026-12-01T10:00:00")):
            self.assertIsNone(accesslog.parse(bad), bad)


class Bill(unittest.TestCase):
    def test_design_example(self):
        # 30일 중 10일은 30 GB, 20일은 10 GB
        bytes_hours = (30 * 240 + 10 * 480) * 10**9
        r = billing.compute([{"bytes": Decimal(bytes_hours), "price": Decimal(100)}], [], Decimal(720))
        self.assertEqual(r["storage_gb_month"], "16.666667")
        self.assertEqual(r["total"], "1666.6667")

    def test_price_change_in_month(self):
        s = [{"bytes": Decimal(360 * 10**9), "price": Decimal(100)}, {"bytes": Decimal(360 * 10**9), "price": Decimal(200)}]
        self.assertEqual(billing.compute(s, [], Decimal(720))["storage_cost"], "150.0000")

    def test_download_price_zero(self):
        r = billing.compute([], [{"bytes": Decimal(5 * 10**9), "price": Decimal(0)}], Decimal(720))
        self.assertEqual((r["download_gb"], r["download_cost"]), ("5.000000", "0.0000"))

    def test_large_values_are_exact(self):
        r = billing.compute([], [{"bytes": Decimal(10**18 + 1), "price": Decimal("0.000001")}], Decimal(720))
        self.assertEqual(r["download_gb"], "1000000000.000000")

    def test_month_boundaries_are_seoul_time(self):
        for month, h, start_utc in (("2026-12", 744, "2026-11-30T15:00:00"), ("2027-02", 672, "2027-01-31T15:00:00"), ("2028-02", 696, "2028-01-31T15:00:00")):
            a, b = billing.month_range(month)
            self.assertEqual(int(billing.hours(a, b)), h)
            self.assertEqual(a.astimezone(datetime.UTC).replace(tzinfo=None).isoformat(), start_utc)
        for bad in ("2026-13", "2026-1", "x", "2026-12-01", "2026-00"):
            self.assertRaises(ValueError, billing.month_range, bad)


if __name__ == "__main__":
    unittest.main()
