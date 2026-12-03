"""계량 로그 중계(S1 개선) 시험. DB와 네트워크 없이 실행: python tests/unit/test_relay.py"""
import json
import os
import pathlib
import sys
import tempfile
import unittest

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[2] / "app"))
os.environ["RELAY_SOURCES"] = "192.168.10.11 192.168.10.12"
os.environ["RELAY_MAX_BYTES"] = "600"
from payuse import accesslog, relay  # noqa: E402

ROW = {"time": "2026-12-01T10:00:00+09:00", "request_id": "0" * 31 + "1", "method": "GET", "uri": "/s/-", "status": 200,
       "body": 100, "team": "", "link": "", "file": "", "cache": "HIT", "seconds": 0.01}


def message(n=1, host=b"web-1 "):
    body = json.dumps({**ROW, "request_id": f"{n:032x}"}).encode()
    return b"<190>Dec  3 10:00:00 " + host + b"payuse: " + body


class Relay(unittest.TestCase):
    def setUp(self):
        self.t = tempfile.TemporaryDirectory()
        relay.FOLDER = pathlib.Path(self.t.name)
        relay.MAX_BYTES = 600

    def tearDown(self):
        self.t.cleanup()

    def test_header_removed_and_parsed(self):
        for host in (b"web-1 ", b""):  # nginx nohostname 여부와 관계없이
            line = relay.line_of(message(7, host))
            self.assertTrue(line.startswith(b"{") and line.endswith(b"}\n"))
            self.assertEqual(accesslog.parse(line).request_id, f"{7:032x}")

    def test_bad_messages_dropped(self):
        for bad in (b"<190>no json", b"{broken", b"<190>x: {\"a\":1\n}"):
            self.assertIsNone(relay.line_of(bad))

    def test_unknown_source_ignored(self):
        r = relay.Relay()
        r.datagram_received(message(), ("192.168.10.99", 5000))
        self.assertEqual(r.dropped, 1)
        self.assertEqual(list(relay.FOLDER.iterdir()), [])

    def test_files_per_web_and_rotation(self):
        r = relay.Relay()
        for i in range(1, 9):
            r.datagram_received(message(i), ("192.168.10.11", 5000))
        r.datagram_received(message(100), ("192.168.10.12", 5000))
        folder = relay.FOLDER / "192.168.10.11"
        files = accesslog.files(folder)
        self.assertGreaterEqual(len(files), 2)  # 600바이트마다 순환
        self.assertEqual(files[-1].name, "access.log")
        rids = [accesslog.parse(x).request_id for f in files for x in f.read_bytes().splitlines()]
        self.assertEqual(rids, [f"{i:032x}" for i in range(1, 9)])  # 순서대로, 빠짐없이
        self.assertEqual(len((relay.FOLDER / "192.168.10.12" / "access.log").read_bytes().splitlines()), 1)
        for w in r.writers.values():
            w.f.close()


if __name__ == "__main__":
    unittest.main(verbosity=2)
