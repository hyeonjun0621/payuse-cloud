# 시험 실행 전용 이미지
FROM python:3.12.16-slim-bookworm
ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1
RUN pip install --no-cache-dir pytest==9.2.0 httpx==0.28.1 "psycopg[binary]==3.3.9"
WORKDIR /tests
CMD ["pytest", "-p", "no:cacheprovider"]
