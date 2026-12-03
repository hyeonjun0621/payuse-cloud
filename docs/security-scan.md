# 보안 검사 결과와 조치 (W13)

검사일 2026-12-01. 도구: Trivy 0.76.2, Conftest v0.71.1, gitleaks 8.30.1 (모두 Docker). 0건은 "검사한 규칙에서 찾지 못함"이며 안전하다는 뜻이 아니다.

## 1. Terraform

| 검사 | 결과 |
|---|---|
| Trivy config (terraform) | 0건. **CloudStack 자원은 검사하지 못함** |
| Conftest P1~P3 | 정상 예제 2개 통과, 위반 예제 9개 차단 (evidence/W13/policy-test.txt) |
| 실제 plan에 Conftest | 5개 규칙 모두 통과, 실패 0 (evidence/G4/20261202-042811/policy-real-plan.txt). 이때 plan은 변경 없음 |

**Trivy의 범위 확인**: 같은 `0.0.0.0/0` 규칙을 `aws_security_group`과 `cloudstack_firewall`에 넣은 시험 파일에서 AWS는 AWS-0107(HIGH)로 잡고 CloudStack은 잡지 못했다. 그래서 방화벽 출발지, 사양, 태그는 Conftest 규칙으로 검사한다. tflint에는 CloudStack 규칙이 없어 실행하지 않았다(공식 규칙 목록은 확인하지 않음).

정책 예제를 만들며 P2가 "사양을 알 수 없는 VM"을 통과시키는 구멍을 찾아 고쳤다(ai-log 25번).

## 2. Dockerfile (evidence/W13/trivy-config.txt)

| 파일 | 항목 | 조치 |
|---|---|---|
| app/Dockerfile | DS-0026 HEALTHCHECK 없음 (LOW). S1 개선으로 `/ship` 폴더를 추가한 뒤 다시 검사해도 같은 1건 (2026-12-03, evidence/S1/trivy-config-app.txt) | 미조치. 하나의 이미지를 API, 수집기, exporter가 함께 써 공통 검사가 없다. API는 HAProxy의 `/readyz`, 나머지는 지표로 확인 |
| tests/*/Dockerfile | DS-0002 root 사용 (HIGH), DS-0026 (LOW) | 미조치. 배포하지 않는 시험 전용 이미지. 템플릿 시험은 ufw와 VRRP에 root가 필요 |

## 3. 이미지 (HIGH, CRITICAL)

| 이미지 | 결과 | 상태 |
|---|---|---|
| payuse-app | 조치 전 HIGH 100, CRITICAL 2 (수정판 있음 6: libpam 4, libzstd1, zlib1g) → 조치 후 HIGH 94, CRITICAL 2 (수정판 있음 **0**) | 조치함: 빌드 때 OS 패키지 갱신. 갱신이 실패하면 빌드도 실패하게 함 |
| postgres:16.16-bookworm | OS HIGH 116, CRITICAL 3. gosu HIGH 25, CRITICAL 1 | 아래 |
| nginx:1.30.8 | HIGH 71, CRITICAL 1. 수정판 있음 1 (libzstd1 CVE-2026-124851) | 아래. evidence/W13/image-scan-actions.txt |
| seaweedfs:4.54 | OS HIGH 2 (libcrypto3 등 openssl, 수정판 있음), weed 0 | 아래 |
| grafana:13.3.2 | OS HIGH 2, 본체 HIGH 1 (openfga), 번들 플러그인 8개에 HIGH 15. CRITICAL 0 | 아래 |
| prometheus:v3.16.0 | HIGH 1씩 (prometheus, promtool: golang.org/x/net CVE-2026-78661). CRITICAL 0 | 아래 |
| blackbox-exporter:v0.29.1 | HIGH 1 (같은 CVE). CRITICAL 0 | 아래 |
| node-exporter:v1.13.1 | 0건 | - |

nginx부터 node-exporter까지는 PC 메모리가 부족해 GitHub Actions(v0.1.3)에서 검사했다. 같은 실행에서 payuse-app과 postgres도 PC 결과와 같은 수가 나왔다.

앱의 Python 패키지에서는 HIGH·CRITICAL이 나오지 않았다(0건).

| 항목 | 판단 |
|---|---|
| zlib1g CVE-2023-45853 (CRITICAL) | 미조치. Debian이 고치지 않기로 함(will_not_fix). 앱은 zip 파일을 만들지 않음 |
| libsqlite3-0 CVE-2025-7458 (CRITICAL) | 미조치. 수정판 없음. 앱은 SQLite를 쓰지 않음 |
| libxml2 CVE-2026-6653 (CRITICAL, postgres) | 미조치. 수정 보류됨(fix_deferred). 앱은 PostgreSQL의 XML 기능을 쓰지 않고, 앱 계정은 DDL을 할 수 없음 |
| gosu의 Go 표준 라이브러리 CVE-2025-68121 등 (CRITICAL 1, HIGH 25) | 미조치. 공식 이미지에 들어 있는 프로그램. 컨테이너 시작 때 root에서 postgres로 바꾸는 데만 쓰고 네트워크를 다루지 않음. 공식 이미지가 갱신되면 다이제스트를 바꿈 |
| nginx의 libxml2 CVE-2026-6653 (CRITICAL) | 미조치. 검사 결과에 수정판 없음. 설정에서 XML·XSLT 모듈을 불러오지 않음 |
| nginx의 libzstd1, seaweedfs·grafana의 openssl, Go 모듈 (수정판 있음) | 미조치(2026-12-02 사용자 결정). Docker Hub에서 확인한 최신 태그가 이미 쓰는 것과 같음. SeaweedFS만 4.56이 있으나 측정 직전이라 4.54 유지(weed 프로그램은 0건). 모니터링 도구는 127.0.0.1에서만 열림 |
| 나머지 수정판 없는 HIGH | 미조치. 수정판이 나오면 다이제스트를 갱신. PostgreSQL은 ufw와 pg_hba로 정해진 VM만 접속 |

## 4. 시크릿

| 검사 | 결과 |
|---|---|
| 커밋 이력 전체 (3개) | 0건 |
| 작업 폴더 | 3건, 모두 실제 시크릿 아님: 커밋하지 않는 provider README의 예시 2건, 시험용 값 1건(수정함) |

커밋하지 않은 새 파일이 많으므로 **커밋 뒤, 공개 전에 이력 전체를 다시 검사한다.**
