FROM python:3.12.16-slim-bookworm

ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1
# 기반 이미지가 만들어진 뒤 나온 보안 수정을 받는다. 빌드 시점에 따라 OS 패키지 버전이 달라진다.
# 응답이 끊긴 연결에서 끝없이 기다리지 않게 시간을 제한한다. 다시 시도는 deploy/setup.sh가 한다.
RUN printf 'Acquire::http::Timeout "20";\nAcquire::Retries "3";\n' >/etc/apt/apt.conf.d/90payuse \
    && timeout 180 apt-get update -q -o APT::Update::Error-Mode=any && timeout 300 apt-get upgrade -y -q && rm -rf /var/lib/apt/lists/*
WORKDIR /srv
COPY requirements.txt constraints.txt ./
RUN timeout 400 pip install --no-cache-dir --timeout 20 --retries 5 -r requirements.txt -c constraints.txt
COPY alembic.ini .
COPY migrations migrations
COPY payuse payuse
RUN useradd --system --uid 10001 --no-create-home payuse \
    # ops의 계량 중계(S1 개선)가 쓰는 폴더. 이름 있는 볼륨은 처음 붙을 때 이 소유자를 물려받는다.
    && install -d -o payuse -g payuse -m 0755 /ship
USER payuse

# 접근 로그를 끈다. 공유 토큰과 요청 주소가 로그에 남지 않게 하고, 계량은 nginx 로그로 한다.
CMD ["uvicorn", "payuse.main:app", "--host", "0.0.0.0", "--port", "8000", "--no-access-log", "--no-server-header"]
