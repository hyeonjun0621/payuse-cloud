"""표를 만드는 계산 시험. 실행: python tests/unit/test_report.py"""
import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[1] / "measure"))
import report  # noqa: E402

assert report.percentile([], 95) is None
assert report.percentile(list(range(1, 101)), 95) == 95
assert report.percentile([5], 99) == 5
assert report.percentile([3, 1, 2], 50) == 2


def seq(pattern, step=200):
    return [(i * step, c == "o") for i, c in enumerate(pattern)]


assert report.outages(seq("o" * 50)) == []
# 5번째부터 3번 실패하고 이어서 성공: 1000 ms에서 시작해 1600 ms에 복구
assert report.outages(seq("ooooo" + "xxx" + "o" * 30)) == [(1000, 1600, 3)]
# 잠깐 성공했다가 다시 실패하면 한 번의 중단이다
assert report.outages(seq("o" + "x" + "o" * 10 + "x" + "o" * 30)) == [(200, 2600, 2)]
# 끝날 때까지 연속 성공이 없으면 복구 안 됨
assert report.outages(seq("o" + "x" * 5 + "o" * 10)) == [(200, None, 5)]
# 두 번의 중단. 연속 성공 25번을 채운 뒤의 실패는 다른 중단이다
assert report.outages(seq("x" + "o" * 25 + "x" + "o" * 25)) == [(0, 200, 1), (5200, 5400, 1)]
# 끝난 순서대로 적혀 순서가 섞여도 보낸 시각으로 계산한다
assert report.outages(list(reversed(seq("oxo" + "o" * 30)))) == [(200, 400, 1)]
print("ok: report calculations")
