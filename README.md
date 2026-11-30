# 페이유즈 클라우드 (PayUse Cloud)

동아리·학회가 저장한 용량과 다운로드한 양만큼 요금을 내는 종량제 파일 클라우드입니다.
Solid Cloud(Apache CloudStack)에 Terraform으로 구축하는 수업 과제이며, 실제 결제는 하지 않습니다.

> **현재 상태: G1 준비, 파일 API 로컬 시험 통과.** 클라우드에는 배포하지 않았고 클라우드 측정 결과는 없습니다. 진행 상황은 [STATUS.md](STATUS.md)에 있습니다.

![설계 구성도](docs/diagrams/arch2.png)

위 그림은 구현 전 설계입니다.

| 문서 | 내용 |
|---|---|
| [docs/DESIGN.md](docs/DESIGN.md) | 설계서 |
| [docs/PLAN.md](docs/PLAN.md) | 계획서 |
| [docs/ISSUES.md](docs/ISSUES.md) | 문서의 모순, 빠진 값, 구현 위험 |
| [STATUS.md](STATUS.md) | 단계별 상태와 결정 사항 |
| [ai-log.md](ai-log.md) | AI 활용 기록 |
| [THIRD_PARTY.md](THIRD_PARTY.md) | 오픈소스 목록 |

## 실행 방법

G1(네트워크, VM 5대, VIP 시험) 코드와 파일 API를 작성했습니다. 둘을 합친 배포는 아직 없습니다.

1. 필요: Terraform 1.9 이상, Git Bash, Python 3, VPN. 템플릿 시험에는 Docker
2. 클라우드 없이 하는 검사

   ```bash
   terraform -chdir=terraform init -backend=false
   terraform -chdir=terraform fmt -check -recursive
   terraform -chdir=terraform validate
   python tests/g1/test_tools.py
   bash tests/templates/run.sh
   bash tests/local/run.sh      # 파일 API 전체 시험 (PostgreSQL 2, SeaweedFS 5, API 2, nginx)
   ```

3. 실제 배포와 시험: [docs/runbooks/G1.md](docs/runbooks/G1.md)

### 시크릿이 남는 곳

| 위치 | 남는 값 | 다루는 방법 |
|---|---|---|
| `terraform.tfstate`, `tfplan` | user_data 전체(VRRP 인증값 포함). `sensitive`는 화면 출력만 가린다 | 커밋·제출·공유 금지, `tfplan`은 쓰고 나서 삭제 |
| VM의 user_data | VRRP 인증값. 콘솔 권한이 있거나 VM 안의 관리자는 볼 수 있다 | 다른 곳에서 쓰는 비밀번호를 넣지 않음 |
| VM의 `/etc/payuse/keepalived.conf`, `/etc/keepalived/keepalived.conf` | VRRP 인증값 | 권한 0600 |
| 환경 변수, `terraform.tfvars` | API 키 | 저장소 밖, 끝나면 `unset` |

API 키는 provider 설정에만 쓰이고 user_data에는 들어가지 않습니다. VRRP 인증값은 같은 격리망 안에서 평문으로 전송되므로 강한 보호 수단이 아닙니다. SSH는 공개키만 허용하지만, 템플릿의 기본 콘솔 비밀번호는 잠겼을 때 복구용으로 남아 있습니다.

## 주요 수치

측정 후 근거 파일과 함께 적습니다.
