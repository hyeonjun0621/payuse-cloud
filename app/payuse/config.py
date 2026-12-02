"""환경 변수 설정. 시크릿에는 기본값을 두지 않는다."""
import os


def _int(name: str, default: int) -> int:
    return int(os.environ.get(name, default))


DB_HOSTS = [h.strip() for h in os.environ["DB_HOSTS"].split(",")]  # Primary로 시작한 서버를 앞에 둔다
DB_NAME = os.environ.get("DB_NAME", "payuse")
DB_USER = os.environ.get("DB_USER", "payuse_app")
DB_PASSWORD = os.environ["DB_PASSWORD"]
DB_CONNECT_TIMEOUT = _int("DB_CONNECT_TIMEOUT", 3)
DB_STATEMENT_TIMEOUT = _int("DB_STATEMENT_TIMEOUT", 3)
DB_GUARD_TIMEOUT = float(os.environ.get("DB_GUARD_TIMEOUT", 3))
DB_POOL_MAX = _int("DB_POOL_MAX", 10)
DB_PROBE_INTERVAL = float(os.environ.get("DB_PROBE_INTERVAL", 1))
DB_PROBE_TIMEOUT = float(os.environ.get("DB_PROBE_TIMEOUT", 1.5))

WEED_MASTERS = [m.strip() for m in os.environ["WEED_MASTERS"].split(",")]
WEED_REPLICATION = os.environ.get("WEED_REPLICATION", "001")
WEED_TIMEOUT = float(os.environ.get("WEED_TIMEOUT", 5))
WEED_UPLOAD_TIMEOUT = float(os.environ.get("WEED_UPLOAD_TIMEOUT", 30))
WEED_ASSIGN_RETRIES = 3  # 새 volume을 만드는 동안 거절되면 다시 묻는 횟수
WEED_ASSIGN_RETRY_SECONDS = 1.0

JWT_SECRET = os.environ["JWT_SECRET"]
INTERNAL_KEY = os.environ["INTERNAL_KEY"]
if len(JWT_SECRET) < 32 or len(INTERNAL_KEY) < 32:
    raise RuntimeError("JWT_SECRET and INTERNAL_KEY must be at least 32 characters")
JWT_SECONDS = 3600
JWT_LEEWAY_SECONDS = 5  # 서버 사이 시계 차이 허용. 만료도 이만큼 늦게 판정한다

MAX_FILE = _int("MAX_FILE", 100_000_000)
UPLOAD_CONCURRENCY = _int("UPLOAD_CONCURRENCY", 10)
UPLOAD_IDLE_TIMEOUT = float(os.environ.get("UPLOAD_IDLE_TIMEOUT", 15))

# S4 개선 전후를 비교하기 위해 켜고 끈다. 0은 끔을 뜻한다.
LINK_DEFAULT_DAYS = _int("LINK_DEFAULT_DAYS", 0)
DEFAULT_STORAGE_LIMIT = _int("DEFAULT_STORAGE_LIMIT", 0)
DEFAULT_DOWNLOAD_LIMIT = _int("DEFAULT_DOWNLOAD_LIMIT", 0)

# Primary가 없을 때 상한이 있는 팀의 다운로드 속도(초당 바이트)[A11]
DEGRADED_RATE = _int("DEGRADED_RATE", 1_000_000)

TRASH_DAYS = _int("TRASH_DAYS", 30)
PENDING_HOURS = _int("PENDING_HOURS", 24)
