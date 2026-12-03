# 작업 규칙

페이유즈 클라우드(PayUse Cloud): 동아리·학회용 종량제 파일 클라우드.
Solid Cloud(Apache CloudStack)에 Terraform으로 구축한다.

## 현재 단계

`STATUS.md`를 따른다. 사용자가 다음 프롬프트를 보내기 전에는 다음 단계를 시작하지 않는다.

## 기준 문서

1. 과제 안내서 (상위 폴더의 PDF, 커밋하지 않음)
2. `docs/DESIGN.md` (구조, 값, 동작)
3. `docs/PLAN.md` (순서, 완료 기준)

상위 폴더의 `REPORT.docx`, `docs/REPORT.md`는 OpenStack 등 틀린 전제가 있어 구현 기준으로 쓰지 않는다.
문서끼리 다르거나 실제 환경과 다르면 임의로 고르지 않는다. 차이와 추천안을 알리고 결정을 기다린다.
알려진 문제는 `docs/ISSUES.md`에 있다. 사용자가 결정한 내용은 `STATUS.md`에 적고 기준 문서보다 우선한다.

## 지켜야 할 것

- 저장소는 이 폴더(project/)에만 둔다. 수업 자료는 커밋하지 않는다.
- `terraform.tfvars`, `*.tfstate`, `.env`, 키 파일은 열거나 출력하지 않는다. 시크릿 값을 묻지 않는다.
- `terraform plan/apply/destroy`, `git push`, VM 정지·삭제는 직접 실행하지 않는다.
  명령, 목적, 예상 변화, 되돌리는 방법을 알리고 사용자가 실행한 결과를 받는다.
- 결과를 요청할 때는 키와 IP를 가릴 수 있게 필요한 부분만 요청한다.
- `fmt`, `validate`, 단위 시험, 로컬 Docker 시험은 실행해도 된다. 도구 설치는 먼저 묻는다.
- 실행하지 않은 것을 성공했다고 쓰지 않는다. 측정값, 캡처, 요금을 만들어 내지 않는다.
- Provider 속성은 cloudstack/cloudstack 0.5.0 스키마(`terraform providers schema -json`)로 확인한다.
- 도구와 이미지 버전은 공식 문서로 확인해 고정하고 `THIRD_PARTY.md`에 이름, 버전, 라이선스, 출처를 적는다.
- 설계서에 없는 기능을 추가하지 않는다. 자동 DB 페일오버, 실제 결제, 쿠버네티스는 제외한다.
- 자원은 기본 5대(7 vCPU, 14 GiB, 100 GiB). data-3은 S1 개선 전까지 만들지 않는다.
- SSH로 고친 서버 설정은 반드시 코드에 반영하고 재생성으로 확인한다.
- 쉘 스크립트와 템플릿은 LF로 저장한다(`.gitattributes`).
- 공격 재현은 본인 VM 안에서 더미 값과 직접 만든 스크립트로만 한다. 실제 개인정보를 쓰지 않는다.
- 이름, 학번, 이메일을 문서와 코드에 쓰지 않는다.

## 검사 명령

아래를 실행한다. 아직 없는 코드는 생긴 뒤에 실행한다.

| 대상 | 명령 | 조건 |
|---|---|---|
| Terraform 형식 | `terraform -chdir=terraform fmt -check -recursive` | Terraform 코드 작성 후 |
| Terraform 문법 | `terraform -chdir=terraform init -backend=false`, `terraform -chdir=terraform validate` | 같음 |
| 정적 분석 | Trivy 0.76.2 (Docker). 결과와 조치는 docs/security-scan.md | 이미지·Dockerfile 수정 후 |
| 정책 | `bash policy/run.sh` (Docker) | policy 수정 후 |
| 계량 단위 | `python tests/unit/test_metering.py`, `python tests/unit/test_relay.py` | accesslog, billing, relay 수정 후 |
| 계량 중계 통합 | `RELAY=1 bash tests/deploy/run.sh` (Docker, 약 10분) | relay, meter_to_ops 수정 후 |
| 배포 통합 | `bash tests/deploy/run.sh` (Docker, 약 9분) | deploy, app 수정 후 |
| 알림 규칙 | promtool test rules (`.github/workflows/check.yml` 참고) | deploy/monitor 수정 후 |
| 템플릿·VIP | `bash tests/templates/run.sh` (Docker) | templates, bootstrap 수정 후 |
| G1 도구 | `python tests/g1/test_tools.py` | tests/g1 수정 후 |
| 앱 시험 | `bash tests/local/run.sh` (Docker, 약 4분). 월이 바뀌는 시각에는 다시 실행 | app, config/nginx, tests 수정 후 |
| 측정 도구 | `python tests/unit/test_report.py`, `bash tests/measure/test_local.sh` (Docker, 약 6분) | tests/measure 수정 후 |
| 공개 전 IP·토큰 | `python tests/measure/mask_check.py` | evidence 추가 후 |
| 시크릿 | `bash tests/secret-scan.sh` (Docker). 커밋 대상 파일과 이력 전체 | 커밋과 공개 전 |

## 완료 기준

- `docs/PLAN.md` 5장의 작업별 완료 기준과 6장의 게이트 G1~G7
- 근거 파일(출력, 시험 결과, 캡처)이 있어야 `STATUS.md`에 완료로 적는다.
- 클라우드 동작은 사용자가 건넨 실제 출력으로만 판정한다.

## 기록

AI가 한 일과 틀린 점은 그때그때 `ai-log.md`에 적는다. 일어나지 않은 일은 적지 않는다.
