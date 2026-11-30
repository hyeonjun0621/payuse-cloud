FROM python:3.12.16-slim-bookworm

ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1
WORKDIR /srv
COPY requirements.txt constraints.txt ./
RUN pip install --no-cache-dir -r requirements.txt -c constraints.txt
COPY alembic.ini .
COPY migrations migrations
COPY payuse payuse
RUN useradd --system --uid 10001 --no-create-home payuse
USER payuse

# 접근 로그를 끈다. 공유 토큰과 요청 주소가 로그에 남지 않게 하고, 계량은 nginx 로그로 한다.
CMD ["uvicorn", "payuse.main:app", "--host", "0.0.0.0", "--port", "8000", "--no-access-log", "--no-server-header"]
