# 오픈소스 목록

설계에 나온 후보다. 버전과 라이선스는 사용하기 직전에 공식 문서로 확인해 채운다. 빈칸을 추측으로 채우지 않는다.

| 이름 | 용도 | 버전 | 라이선스 | 출처 | 확인 |
|---|---|---|---|---|---|
| CloudStack Terraform provider | IaC | ~> 0.5.0 (로컬 0.5.0 스키마 확인) | 미확인 | https://registry.terraform.io/providers/cloudstack/cloudstack | 일부 |
| SeaweedFS | 파일 저장 | 4.54 (sha256:4b42c212543a0acd4c0e675215ecdcaf62a186ef98def76c7e12701871222d15) | Apache-2.0 (README 표기, LICENSE 원문 미확인) | https://github.com/seaweedfs/seaweedfs | 일부 |
| PostgreSQL | DB | 16.16-bookworm (sha256:cd0e9518bda5f2ea667ff84d22795d089720c883f288e215d97ce57437e8ef37) | 미확인 | Docker Hub 공식 이미지 | 일부 |
| FastAPI | API | 0.163.1 | MIT (PyPI 표기) | https://pypi.org/project/fastapi/ | 확인 |
| uvicorn | API 서버 | 0.54.0 | BSD-3-Clause (PyPI 표기) | https://pypi.org/project/uvicorn/ | 확인 |
| psycopg, psycopg-pool | DB 접속 | 3.3.9, 3.3.3 | LGPL-3.0-only (PyPI 표기). 고치지 않고 라이브러리로만 사용 | https://pypi.org/project/psycopg/ | 확인 |
| Alembic, SQLAlchemy | 마이그레이션 | 1.20.1, 2.1.9 | MIT (PyPI 표기) | https://pypi.org/project/alembic/ | 확인 |
| argon2-cffi | 비밀번호 해시 | 25.1.0 | MIT (PyPI 표기) | https://pypi.org/project/argon2-cffi/ | 확인 |
| PyJWT | 로그인 토큰 | 2.15.1 | MIT (PyPI 표기) | https://pypi.org/project/PyJWT/ | 확인 |
| httpx | 저장소 호출, 시험 | 0.28.1 | BSD-3-Clause (PyPI 표기) | https://pypi.org/project/httpx/ | 확인 |
| pytest | 시험 | 9.2.0 | MIT (PyPI 표기) | https://pypi.org/project/pytest/ | 확인 |
| 간접 Python 의존성 | - | app/constraints.txt | 미확인 | PyPI | 일부 |
| python (Docker 이미지) | API·시험 실행 | 3.12.16-slim-bookworm (다이제스트 미확인) | 미확인 | Docker Hub 공식 이미지 | 일부 |
| nginx (Docker 이미지) | W6 캐시·프록시 | 1.30.8 (sha256:755983e0e0e568e4c86297cc91485d7a6f9fb73e42d8a19cdba3eac9e8b8cfc9) | 미확인 | Docker Hub 공식 이미지 | 일부 |
| nginx | 캐시·프록시, G1 시험 응답 | 1.24.0-2ubuntu7.21 (Ubuntu 24.04 저장소, Docker 시험 때 버전. VM은 설치 시점의 저장소 버전을 받으므로 G1에서 다시 확인) | 미확인 | Ubuntu 패키지 | 일부 |
| HAProxy | 부하 분산 | 2.8.30-0ubuntu0.24.04.2 (Ubuntu 24.04 저장소, Docker 시험 때 버전. 설치된 버전은 /var/lib/payuse/versions.txt) | 미확인 | Ubuntu 패키지 | 일부 |
| docker.io, docker-compose-v2 | 컨테이너 실행 | 29.1.3-0ubuntu3~24.04.2, 2.40.3+ds1-0ubuntu1~24.04.1 (같음) | 미확인 | Ubuntu 패키지 | 일부 |
| keepalived | VIP | 1:2.2.8-1build2 (Ubuntu 24.04 저장소, Docker 시험 때 버전. VM은 설치 시점의 저장소 버전을 받으므로 G1에서 다시 확인) | 미확인 | Ubuntu 패키지 | 일부 |
| ufw | VM 방화벽 | 0.36.2-6 (Ubuntu 24.04 저장소, Docker 시험 때 버전. VM은 설치 시점의 저장소 버전을 받으므로 G1에서 다시 확인) | 미확인 | Ubuntu 패키지 | 일부 |
| ubuntu (Docker 이미지) | 템플릿 시험 전용 | 24.04 태그 (다이제스트 고정 안 함) | 미확인 | Docker Hub 공식 이미지 | 일부 |
| Prometheus | 지표, 알림 | v3.16.0 (compose.ops.yml에 다이제스트) | Apache-2.0 (GitHub 표기) | https://github.com/prometheus/prometheus | 확인 |
| Grafana | 대시보드 | 13.3.2 (같음) | AGPL-3.0 (GitHub 표기). 고치지 않고 사용 | https://github.com/grafana/grafana | 확인 |
| blackbox_exporter | VIP HTTPS 검사 | v0.29.1 (같음) | Apache-2.0 (GitHub 표기) | https://github.com/prometheus/blackbox_exporter | 확인 |
| node_exporter | VM 지표 | v1.13.1 (같음) | Apache-2.0 (GitHub 표기) | https://github.com/prometheus/node_exporter | 확인 |
| k6 | 부하 시험 | 미정 | 미확인 | 미확인 | 미확인 |
| Conftest | 정책 시험 | v0.71.1 (Docker openpolicyagent/conftest) | 미확인 (GitHub API가 판별하지 못함) | https://github.com/open-policy-agent/conftest | 일부 |
| Trivy | 이미지·Dockerfile 검사 | 0.76.2 (Docker aquasec/trivy) | Apache-2.0 (GitHub 표기) | https://github.com/aquasecurity/trivy | 확인 |
| gitleaks | 시크릿 검사 | 8.30.1 (Docker zricethezav/gitleaks@sha256:c00b6bd0aeb3071cbcb79009cb16a60dd9e0a7c60e2be9ab65d25e6bc8abbb7f) | MIT (GitHub 표기) | https://github.com/gitleaks/gitleaks | 확인 |
| k6 | 부하 시험 (T1) | 2.4.0 (sha256:d41bb79cd8de5a7ad619b53570e3712633e8bff0937010a5c6c57a4747e7a276) | AGPL-3.0 (GitHub 표기). 고치지 않고 사용 | https://github.com/grafana/k6 | 확인 |
