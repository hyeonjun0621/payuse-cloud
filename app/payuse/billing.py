"""청구 계산[B4]. Decimal만 쓰고 단가 이력을 각 시각에 적용한다. 청구 월은 Asia/Seoul 기준이다."""
import datetime
import re
from decimal import ROUND_HALF_UP, Decimal

from . import quota

GB = Decimal(10) ** 9

# 월 안에서 단가가 바뀔 수 있으므로, 같은 단가가 적용되는 구간끼리 바이트를 더한다.
USAGE = """
SELECT r.effective_from, r.{price} AS price, coalesce(sum(u.bytes), 0)::numeric AS bytes
  FROM {table} u
  JOIN LATERAL (SELECT * FROM rates r WHERE r.effective_from <= u.{at} ORDER BY r.effective_from DESC LIMIT 1) r ON true
 WHERE u.team_id = %s AND u.{at} >= %s AND u.{at} < %s
 GROUP BY r.effective_from, r.{price} ORDER BY r.effective_from
"""
STORAGE = USAGE.format(price="storage_price", table="usage_storage", at="hour")
DOWNLOAD = USAGE.format(price="download_price", table="usage_download", at="at")
CORRECTED = "SELECT count(*) AS n FROM usage_storage WHERE team_id = %s AND hour >= %s AND hour < %s AND corrected"


def month_range(month: str | None) -> tuple[datetime.datetime, datetime.datetime]:
    """'YYYY-MM' 또는 이번 달. 잘못된 값이면 ValueError"""
    if month is None:
        start = quota.month_start()
    else:
        if not re.fullmatch(r"20\d\d-(0[1-9]|1[0-2])", month):
            raise ValueError("month")
        start = datetime.datetime(int(month[:4]), int(month[5:]), 1, tzinfo=quota.KST)
    end = (start + datetime.timedelta(days=32)).replace(day=1)
    return start, end


def hours(start: datetime.datetime, end: datetime.datetime) -> Decimal:
    return Decimal(int((end - start).total_seconds()) // 3600)


def compute(storage: list[dict], download: list[dict], month_hours: Decimal) -> dict:
    """구간별 바이트 합과 단가로 청구액을 계산한다."""
    gb_month = sum((Decimal(r["bytes"]) for r in storage), Decimal(0)) / GB / month_hours
    gb = sum((Decimal(r["bytes"]) for r in download), Decimal(0)) / GB
    s = sum((Decimal(r["bytes"]) / GB / month_hours * Decimal(r["price"]) for r in storage), Decimal(0))
    d = sum((Decimal(r["bytes"]) / GB * Decimal(r["price"]) for r in download), Decimal(0))

    def q(v: Decimal, places: str) -> str:
        return str(v.quantize(Decimal(places), rounding=ROUND_HALF_UP))

    return {
        "storage_gb_month": q(gb_month, "0.000001"), "download_gb": q(gb, "0.000001"),
        "storage_cost": q(s, "0.0001"), "download_cost": q(d, "0.0001"), "total": q(s + d, "0.0001"),
    }
