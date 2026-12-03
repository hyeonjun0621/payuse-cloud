# 설계서

> 2026-11-30 사용자 결정(docs/ISSUES.md A1~A11, B1~B10)을 반영했다. 상위 폴더의 docx 원본은 바꾸지 않았다. 바뀐 곳에는 [A1]처럼 번호를 적었다.

## 1. 설계 목표와 전제

서버 1대가 멈춰도 다운로드를 유지하고, 사용량을 빠짐없이 세는 파일 클라우드를 설계한다. 이 문서는 구현 전 설계이며 성능과 동작은 아직 검증하지 않았다.

### 1.1 설계 목표

| 구분 | 목표 |
| --- | --- |
| 가용성 | 성공 응답 99.9%. 5xx, 타임아웃, 연결 실패를 실패로 집계 |
| 지연 | 파일 목록 API p95 300 ms 이하 (150 RPS) |
| 업로드 | 10 MB p95 3초 이하 (동시 20명) |
| 페일오버 | LB·앱 10초 이하 |
| 복구 | 메타데이터 RPO 5분, 저장 완료된 파일 내용 RPO 0, RTO 15분 이하 |
| 계량 | 실제 전송량과 청구량 오차 1% 이하 |

### 1.2 확인된 환경 제약

| 항목 | 확인 내용 | 근거 |
| --- | --- | --- |
| 플랫폼 | Apache CloudStack 4.19.2.0 (KVM) | 실습 W2 |
| provider | `cloudstack/cloudstack` ~> 0.5.0 | 실습 W9, 로컬 스키마 |
| 사양 | Small 1 vCPU/2 GB, Medium 2/4 | 실습 W1 |
| 루트 디스크 | 실습 기본 20 GB, 루트와 데이터 디스크를 합쳐 한도 적용 | 실습 W9, 매뉴얼 02 |
| VIP | 격리망에서 VRRP 멀티캐스트와 보조 IP 동작 확인 | 실습 W3 |
| 접속 | VPN은 격리망으로 직접 라우팅되지 않음. 포트포워딩 필요 | 실습 W1 |
| 방화벽 | Security Groups 사용 불가. VM 간 제한은 ufw로만 가능 | 실습 W7 |
| 아웃바운드 | 격리망은 기본 차단, 필요한 포트만 개방 | 실습 W1 |

**구현 첫날 확인할 것**: 본인 계정 한도, 격리망 추가 가능 여부, VIP로 향하는 포트포워딩, 템플릿의 최소 루트 디스크, 안티 어피니티 허용 여부.

## 2. 아키텍처

### 2.1 구성도

![arch2.png](diagrams/arch2.png)

그림 1. 전체 구성. data-3은 S1 개선 때 추가

외부 요청은 가상 라우터에서 VIP로 들어온다. 두 web 서버의 HAProxy가 두 API로 분산하고, 파일 내용은 SeaweedFS에, 나머지 정보는 PostgreSQL에 저장한다.

### 2.2 자원 배분

| VM | 사양 | 고정 IP | 역할 |
| --- | --- | --- | --- |
| web-1 | Medium 2/4 | 192.168.10.11 | keepalived MASTER, HAProxy, nginx, API, 계량 수집 |
| web-2 | Medium 2/4 | 192.168.10.12 | keepalived BACKUP, 나머지 동일 |
| data-1 | Small 1/2 | 192.168.10.21 | PostgreSQL Primary, SeaweedFS volume·master |
| data-2 | Small 1/2 | 192.168.10.22 | PostgreSQL Standby, SeaweedFS volume·master |
| ops | Small 1/2 | 192.168.10.31 | Bastion, 모니터링, SeaweedFS master, 백업, k6 |
| VIP | - | 192.168.10.10 | web-1 또는 web-2가 보유 |
| data-3 (S1 개선) | Small 1/2 | 192.168.10.23 | SeaweedFS volume |

| 단계 | VM | vCPU | 메모리 | 볼륨 | 주 스토리지 |
| --- | --- | --- | --- | --- | --- |
| 기본 | 5 | 7 | 14 GiB | 5 | 100 GiB |
| S1 개선 후 | 6 | 8 | 16 GiB | 6 | 120 GiB |
| 한도 | 8 | 8 | 16 GiB | 8 | 120 GiB |

개선 후에는 CPU, 메모리, 디스크를 모두 쓴다. 추가 확장은 증설이 필요하다. 루트 20 GB에서 OS와 이미지에 약 8~10 GB를 쓴다고 예상해 테스트 데이터는 논리 4.5 GB(복제 후 9 GB)로 제한한다.

### 2.3 REPORT.docx 구성에서 바꾼 이유

| 변경 | 얻은 것 | 양보한 것 |
| --- | --- | --- |
| LB와 앱을 web 서버로 통합 | 디스크 40 GB 절약, 실패한 서버를 대체할 여유 | LB와 앱의 장애 범위가 같아짐 |
| 저장소와 DB를 data 서버로 통합 | 120 GiB 안에서 이중화 | data-1 장애 때 DB 승격과 복제 저하가 함께 발생 |
| 모니터링을 ops로 분리 | 서비스 서버 장애 때 관측 유지 | ops는 이중화하지 않음 |
| 데이터 디스크 대신 루트 디스크 사용 | 볼륨 한도 준수 | 저장 용량이 작음 |

### 2.4 SPOF 분석

| 요소 | 대책 | 남는 위험 |
| --- | --- | --- |
| web 1대 | VIP 이동, HAProxy health check | 처리 중 요청 실패 |
| data 1대 | 파일 2중 복제, DB Standby 수동 승격 | 새 업로드 중단. 승격 전 DB 쓰기 중단 |
| ops | 서비스 경로에서 제외 | 관측·백업 중단. data까지 함께 멈추면 master 과반 상실 |
| 가상 라우터 | 플랫폼 제공, 학생이 이중화 불가 | 외부 접속 전체 중단 가능. 한계로 명시 |
| 물리 호스트 | host anti-affinity 시도 | 허용되지 않으면 동시 장애 가능 |

## 3. 네트워크와 접근 제어

격리망 하나(192.168.10.0/24)를 쓴다. 경계는 가상 라우터 방화벽과 VM별 ufw 두 겹이다.

### 3.1 외부에서 들어오는 경로

| 공용 포트 | 대상 | 허용 출발지 | 용도 |
| --- | --- | --- | --- |
| 443 | VIP:443 | 10.0.0.10/32 (VPN SNAT 주소) [F1] | 서비스 HTTPS |
| 2201 | ops:22 | 10.0.0.10/32 (VPN SNAT 주소) [F1] | 관리 SSH |

web과 data의 SSH는 ops를 거친다. Grafana와 DB는 공용 포트를 열지 않고 SSH 터널로만 본다. HTTPS는 자체 서명 인증서를 쓰고 그 한계를 리포트에 적는다.

### 3.2 VM별 ufw 허용 목록

| 대상 | 포트 | 출발지 |
| --- | --- | --- |
| web | 443 | 라우터에서 들어온 VPN 요청, ops (부하 시험) |
| web | VRRP (112) | 상대 web |
| web | 8080 (nginx) | web-1, web-2 |
| data | 5432 | web, 상대 data, ops (WAL 수신) |
| data | 8080 (SeaweedFS volume) | web, data, ops |
| data·ops | 9333, 19333 (master) | web, data, ops |
| data | 18080 (volume gRPC) | web, data, ops |
| 전체 | 9100 (node exporter) | ops |
| web·data | 22 | ops |
| ops | 22 | 라우터에서 들어온 VPN 요청 |
| web | 9102 (계량 수집기 지표) [B5][K6] | ops |
| ops | Prometheus 9090, Grafana 3000, blackbox 9115, exporter 9103은 127.0.0.1에만 엶 [K7] | - |
| ops | UDP 5140 계량 로그 수신 (S1 개선 `meter_to_ops`, scenarios/S1 5.2) [B6] | web |

PC는 10.8.0.x를 받지만 Solid Cloud에는 VPN 사용자가 모두 10.0.0.10으로 보인다고 안내받았다. VPN 사용자끼리는 IP로 구분할 수 없다 [F1]. 포워딩 후 출발지 IP는 보존된다(G1에서 443과 2201 확인). 따라서 라우터 방화벽과 ufw가 모두 이 주소만 허용한다. Docker가 공개한 포트는 ufw를 우회할 수 있으므로 host 네트워크나 내부 IP 바인딩을 쓰고, 다른 VM에서 포트 검사로 확인한다.

### 3.3 나가는 경로

UDP 53, TCP 80, TCP 443만 허용한다. NTP는 UDP 123을 추가한다. 이 규칙은 라우터를 지나는 통신에만 적용되며, VM 사이 통신은 ufw로만 막을 수 있다. VM별 ufw 나가는 허용 목록은 S4 개선(`s4_hardening`)에서 차단으로 바꾸며, 그 전에는 목록 밖 연결을 허용하고 기록만 한다(scenarios/S4 5장).

## 4. 구성 요소

| 요소 | 동작 | 핵심 설정 |
| --- | --- | --- |
| keepalived | VIP 보유 서버 선출 | priority 110/100, HAProxy 검사 실패 시 VIP 반납 |
| HAProxy | TLS 종료, 두 nginx로 분산 | `/readyz` 2초 간격, 2회 실패 시 제외 |
| nginx | 캐시, 요청 제한, 계량 로그 | `auth_request`, `proxy_cache`, request ID |
| 파일 API | 권한, 업로드, 공유, 사용량 | 상태 없음. 세션은 서명 토큰 |
| 계량 수집기 | 로그를 DB에 기록 | request ID로 중복 방지, 읽은 위치 저장 |
| SeaweedFS | 파일 2중 복제 | 복제값 001, master 3개 |
| PostgreSQL | 메타데이터, 사용량 | 비동기 스트리밍 복제, WAL 보관 |
| 모니터링 | 지표, 알림 | Prometheus, Grafana, exporter. 로그 서버는 두지 않고 ufw 로그 건수를 지표 파일로 내보내 node exporter로 수집 [A7] |

웹 프레임워크는 FastAPI, DB는 PostgreSQL 16을 기본으로 한다. 이미지 버전은 구현 때 고정하고 THIRD_PARTY.md에 적는다. SeaweedFS volume 크기와 nginx 캐시 상한은 공식 문서와 서버의 여유 공간을 확인해 구현 때 정한다 [B8].

**SeaweedFS 장애 특성 (공식 위키 기준)**: 복제본 하나라도 쓰기에 실패하면 요청 전체가 실패한다. 남은 복제본으로 읽기는 가능하다. 복제본은 자동 복구되지 않아 `volume.fix.replication`을 실행해야 한다. 따라서 data 1대가 멈추면 새 업로드가 실패하는 것이 예상 동작이며, S1에서 실측한다.

## 5. 데이터 설계

### 5.1 테이블

| 테이블 | 주요 열 | 제약 |
| --- | --- | --- |
| users | id, email, password_hash | email 유일, 테스트 계정만 사용 |
| teams | id, name, storage_limit, download_limit | - |
| team_members | team_id, user_id, role | (team_id, user_id) 기본키 |
| api_keys | id, team_id, key_hash, revoked_at | 원문을 저장하지 않음 |
| files | id, team_id, folder_id, name, size, sha256, fid, state, deleted_at | state: pending, ready, deleted |
| folders | id, team_id, parent_id, name | 같은 위치 이름 중복 금지 |
| share_links | id, file_id, token_hash, expires_at, max_downloads, used, revoked_at | 토큰 원문을 저장하지 않음 |
| usage_download | request_id, team_id, link_id, bytes, at | request_id 기본키 |
| usage_storage | team_id, hour, bytes | (team_id, hour) 기본키 |
| rates | effective_from, storage_price, download_price | 단가 변경 이력 |
| audit_log | actor, action, target, at | 삭제·폐기·키 변경 기록 |

모든 조회는 인증에서 얻은 team_id로 제한한다. 요청 본문의 team_id를 믿지 않는다.

### 5.2 일관성 규칙

- **업로드**: 용량 예약(pending) → 파일 저장·체크섬 확인 → ready로 변경. 실패하면 예약을 취소한다.
- **고아 파일**: 파일은 저장됐지만 DB 기록이 없으면 매일 점검해 24시간 지난 것만 삭제한다.
- **용량 상한**: 팀 행을 잠그고 예약하여 동시 업로드가 상한을 넘지 못하게 한다.
- **삭제**: 휴지통 30일 동안은 저장량에 포함한다. 완전 삭제 시 파일 내용을 지운다.
- **한계**: DB 복제는 비동기다. Primary를 잃으면 파일 내용은 남아도 최근 메타데이터가 사라질 수 있다. 그래서 파일 RPO 0은 내용에만 적용하고 메타데이터는 5분으로 따로 정한다.

## 6. API

| 방법 | 경로 | 설명 | 권한 |
| --- | --- | --- | --- |
| POST | `/api/auth/register`, `/api/auth/login` | 가입, 로그인 | 공개 |
| POST | `/api/teams`, `/api/teams/{id}/members` | 팀 생성, 팀원 추가 | 로그인 / 관리자 |
| GET | `/api/files?folder=` | 목록 (쪽 나눔) | 멤버 |
| POST | `/api/files` | 업로드 (최대 100 MB) | 멤버 |
| GET | `/api/files/{id}/content` | 다운로드 | 멤버 |
| PATCH, DELETE | `/api/files/{id}` | 이름 변경, 휴지통 | 멤버 |
| POST | `/api/files/{id}/restore` | 휴지통 복원 [B1] | 멤버 |
| PATCH | `/api/teams/{id}/limits` | 저장·다운로드 상한 설정 [B1] | 관리자 |
| POST | `/api/folders` | 폴더 생성 | 멤버 |
| POST | `/api/files/{id}/links` | 공유 링크 발급 | 멤버 |
| DELETE | `/api/links/{id}` | 링크 폐기 | 멤버 |
| GET | `/s/{token}` | 공유 다운로드 | 유효한 링크 |
| GET | `/api/usage`, `/api/bill` | 사용량, 예상 청구액 | 멤버 |
| POST, DELETE | `/api/keys` | API 키 발급, 폐기 | 관리자 |
| GET | `/healthz`, `/readyz` | 프로세스 생존 / DB 읽기 가능 | 내부 |

오류는 인증 실패 401, 권한 없음 403, 없음 404, 폐기·만료 링크 410, 용량 초과 413, 속도 제한 429, 저장소·쓰기 DB 장애 503으로 통일한다. 공유 다운로드의 검사 API는 403과 사유 헤더를 주고, nginx가 사유에 따라 410·429·503으로 바꾼다 [A3]. API 키로는 해당 팀의 파일 읽기·쓰기만 할 수 있고 키 관리는 할 수 없다 [B2]. 로그인 토큰은 1시간 유효하며 서버 폐기 목록이 없는 점을 한계로 적는다 [B3]. `/readyz`는 Primary 장애로 두 앱이 동시에 빠지지 않도록 프로세스와 읽기 전용 접속의 DB 읽기만 검사하고 [A1], 쓰기 가능 여부는 별도 지표로 본다.

## 7. 처리 흐름

### 7.1 업로드와 다운로드

![flow_req.png](diagrams/flow_req.png)

그림 2. 요청 처리 흐름

캐시에 파일이 있어도 nginx는 매번 API에 링크 검사를 요청한다. 폐기, 만료, 횟수 초과, 팀 상한 초과는 캐시 HIT에서도 즉시 거부된다. 캐시 키는 파일 ID와 체크섬이며 링크 토큰은 로그와 키에 남기지 않는다. 횟수 차감은 DB에서 원자적으로 처리한다. 공유 링크는 이어받기(Range)를 지원하지 않고 요청 1회를 1회로 센다. 팀 다운로드 상한이 있으면 시작 전에 파일 크기를 예약하고, 끝난 뒤 실제 전송량으로 정산한다 [A4].

### 7.2 계량과 청구

![flow_meter.png](diagrams/flow_meter.png)

그림 3. 계량과 청구 흐름

- 전송량은 nginx의 `$body_bytes_sent`로 센다. 중간에 끊긴 다운로드는 실제 보낸 만큼만 과금한다.
- 같은 로그를 다시 읽어도 request_id 기본키 때문에 두 번 과금되지 않는다.
- 저장 GB·월 = 월 전체 시간별 저장 바이트 합 ÷ 10⁹ ÷ 그 달의 시간 수
- 청구액 = 저장 GB·월 × 저장 단가 + 다운로드 GB × 다운로드 단가
- 스냅샷이 빠진 시간은 직전 값으로 채우고 보정 사실을 기록한다. 1 GB는 10⁹바이트로 통일한다.
- 예: 30일 중 10일은 30 GB, 20일은 10 GB면 (30×240 + 10×480) ÷ 720 = 약 16.67 GB·월이다. 줄인 용량은 다음 달이 아니라 줄인 시각부터 반영된다.
- 청구 월은 Asia/Seoul 기준이다. 진행 중인 달은 현재까지의 사용량만 보여 주고, 월 중 단가가 바뀌면 각 시각에 유효한 단가를 적용한다 [B4]. 판매 단가는 W16 원가 조사 전까지 예시값으로 표시한다 [B9].
- 저장과 다운로드를 모두 과금한다(2026-11-30 결정). 단가는 단가 표로 분리한다.

### 7.3 페일오버

| 장애 | 자동 | 수동 | 예상 영향 |
| --- | --- | --- | --- |
| web-1 정지 | VIP 이동, HAProxy가 앱 제외 | 없음 | 수 초 끊김 (목표 10초) |
| data-2 정지 | 읽기는 남은 복제본 | 복구 후 `volume.fix.replication` | 새 업로드 실패 |
| data-1 정지 | 읽기는 Standby와 남은 복제본으로 유지 [A1], master 재선출 | data-2 DB 승격 | 승격 전 쓰기 실패, 승격 후에도 새 업로드 실패 |

DB 승격 절차: data-1 정지 확인 → data-1 VM을 격리해 두 개의 Primary를 막음 → data-2 승격 → 앱 쓰기 확인 → data-1은 새 Standby로 다시 구성. 승격 뒤에는 새 Primary에 복제 슬롯을 만들고 ops의 WAL 수신을 다시 시작한 다음 basebackup을 새로 받으며, 보관이 끊긴 구간을 기록한다 [A9]. 쓰기는 `host=data-1,data-2 target_session_attrs=read-write`, 읽기는 `target_session_attrs=any`로 따로 접속한다 [A1]. Primary가 없으면 목록과 횟수 제한 없는 링크는 Standby로 제공하고, 쓰기와 횟수 제한 링크는 503으로 거부한다. 다운로드 상한이 있는 팀은 예약을 생략하고, Standby에 남은 사용량이 상한 미만일 때만 속도 제한을 걸어 허용한다. 전송량은 nginx 로그에서 나중에 과금하며, 승격 전까지 상한을 조금 넘을 수 있다 [A11]. 횟수 제한 링크는 이때도 503이다. 기존 연결은 끊고 다시 맺어야 하므로 연결 제한 시간 3초와 재시도를 둔다.

## 8. 보안 설계

| 영역 | 설계 | 확인 방법 |
| --- | --- | --- |
| 전송 구간 | 외부 HTTPS | 평문 포트 접속 거부 |
| 비밀번호·키 | 비밀번호는 Argon2 해시, 키·토큰은 해시 | DB 값 확인 |
| 팀 분리 | 서버에서 team_id 강제 | 다른 팀 파일 요청이 404 |
| DB 권한 | 앱 계정은 DDL 불가, 복제 계정 분리 | 권한 조회 |
| 공유 링크 | 기본 만료 7일, 횟수·속도 제한 (S4 개선으로 적용) | 초과 요청 거부 |
| 업로드 | 크기 제한, 경로에 파일 이름을 쓰지 않음, 다운로드는 첨부로 응답 | 시험 |
| 시크릿 | `TF_VAR_*` 또는 저장소 밖 tfvars | gitleaks 이력 검사 |
| 감사 | 폐기·삭제·키 변경 기록 | audit_log |

Terraform 변수에 `sensitive`를 붙여도 값은 state와 user_data에 남는다. state는 로컬에만 두고 접근 권한을 제한하며 제출하지 않는다. 내부 구간은 암호화하지 않는 한계를 적는다.

## 9. 모니터링과 SLO

| SLI | 계산 | 알림 |
| --- | --- | --- |
| 가용성 | 외부 검사 성공 수 ÷ 전체 검사 수 | 5분간 실패 5% 이상 |
| 지연 | 목록 API p95 | 5분간 300 ms 초과 |
| DB 복제 | 복제 지연 시간 | 60초 초과 |
| 저장소 | 살아 있는 volume 서버 수 | 2대 미만 |
| 계량 | 마지막 수집 후 경과 시간 | 5분 초과 |
| 남용 | 링크별 분당 다운로드 | 평시 측정 후 임계값 결정 |
| 자원 | CPU, 메모리, 디스크 | 디스크 80% 초과 |

링크 ID를 Prometheus 라벨로 쓰면 시계열이 크게 늘어난다. 링크별 집계는 DB 조회로 계산하고 상위 값만 지표로 낸다. 알림은 Grafana 화면 기록을 기본으로 하고 외부 웹훅은 선택이다 [B7]. 웹훅 주소는 시크릿으로 다룬다. ufw 로그 건수가 평소보다 늘면 알린다 [A7].

## 10. 백업과 복구

| 대상 | 방법 | 주기 | 보관 |
| --- | --- | --- | --- |
| DB | basebackup | 매일 | ops |
| WAL | ops에서 pg_receivewal 연속 수신 | 연속 | ops |
| 파일 내용 | 2중 복제 + 휴지통 30일 | 상시 | data |
| 설정·코드 | Git, Terraform | 변경마다 | 저장소 |

복제는 백업이 아니다. 잘못된 삭제는 복제본에도 반영된다. 파일 내용의 별도 백업은 디스크가 부족해 두지 않으며, 휴지통을 거친 삭제만 되돌릴 수 있다. 같은 클라우드 안에 백업이 있는 점도 한계로 적는다.

**복구 시험**: 기준 행 입력 → 시각 기록 → 테이블 훼손 → ops의 별도 인스턴스로 시점 복구 → 행 확인. RPO는 마지막 복구된 쓰기와 훼손 시각의 차이, RTO는 훼손 시각부터 서비스 쓰기 성공까지로 잰다.

## 11. Terraform 설계

### 11.1 모듈과 자원

| 모듈 | 자원 (provider 0.5.0 스키마에서 존재 확인) |
| --- | --- |
| network | `cloudstack_network` |
| access | `cloudstack_ipaddress`, `cloudstack_firewall`, `cloudstack_port_forward`, `cloudstack_egress_firewall` (VM 다음에 생성, ISSUES L12) |
| compute | `cloudstack_instance`, `cloudstack_affinity_group`, `cloudstack_secondary_ipaddress` |
| 조회 | `cloudstack_zone`, `cloudstack_template`, `cloudstack_service_offering` (data) |

### 11.2 주요 변수

| 변수 | 예시 값 | 설명 |
| --- | --- | --- |
| `api_key`, `secret_key` | 없음 (sensitive) | CloudStack API |
| `name_prefix` | 학번 | 자원 이름 |
| `vpn_cidr` | 10.0.0.10/32 | 허용 출발지 [F1] |
| `network_cidr` | 192.168.10.0/24 | 격리망 |
| `data_count` | 2 | S1 개선 때 3 |
| `repo_ref` | 태그 | 배포 버전 고정 |
| `db_password`, `jwt_secret` | 없음 (sensitive) | 앱 시크릿 |

### 11.3 구현 규칙

- VIP는 web-1의 보조 IP로 예약하고, 포트포워딩의 `vm_guest_ip`에 지정한다. web-2가 VIP를 받은 뒤에도 전달되는지 G1에서 시험한다. 실패하면 `cloudstack_loadbalancer_rule`로 두 web에 직접 분산한다. VIP 경로가 web-1 VM에 묶이므로 G1에서 web-1의 정지와 재생성을 따로 시험하고, 로그 유실용 재생성 시험은 web-2에서 한다 [A2].
- cloud-init은 시크릿 파일을 쓰고, 공개 저장소의 고정 태그를 받아 역할별 스크립트를 실행한다. 저장소 공개는 시크릿 전체 이력 검사 뒤 사용자가 직접 push한다 [A8]. user_data를 작게 유지하고 버전을 재현하기 위해서다.
- user_data는 첫 부팅에만 실행되므로, 변경하면 해당 VM을 `-replace`로 다시 만든다. data VM은 데이터가 사라지므로 먼저 복제 상태를 확인하고 한 대씩 교체한다.
- `expunge = true`로 쿼터를 바로 돌려받는다. 모든 VM에 `tags`로 project와 role을 붙인다.
- DB Standby는 Primary가 준비될 때까지 cloud-init에서 재시도한다.
- `.terraform.lock.hcl`은 저장소에 포함하고 state와 실제 tfvars는 제외한다.

### 11.4 정책 (Conftest, plan JSON 검사)

| # | 규칙 | 위반 시험 |
| --- | --- | --- |
| P1 | 방화벽 출발지에 0.0.0.0/0 금지 | 2201 규칙을 전체 공개 |
| P2 | Small·Medium 외 사양 금지 | Large 지정 |
| P3 | VM에 project, role 태그 필수 | 태그 제거 |

Trivy·Checkov의 기본 규칙은 CloudStack 자원을 거의 다루지 않을 수 있다. 실제 탐지 범위를 확인하고, 0건을 안전하다는 뜻으로 쓰지 않는다. 컨테이너 이미지와 Dockerfile 검사 결과를 함께 낸다.

### 11.5 배포와 대응 흐름

![flow_ops.png](diagrams/flow_ops.png)

그림 4. 배포 흐름과 시나리오 대응 흐름

## 12. 시나리오 설계

### 12.1 S1 장애: web-1과 data-1 동시 정지

| 항목 | 내용 |
| --- | --- |
| 목표 | 횟수 제한 없는 링크의 다운로드 중단 10초 이하, 업로드 15분 안에 복구, 계량 유실 0건 |
| 재현 | 5 RPS를 유지하며 두 VM 강제 정지 |
| 예상 | VIP 이동, DB 쓰기 중단, 업로드 실패, 기존 파일 조회 유지 |
| 임시 조치 | data-2 DB 승격, 정지 VM 복구 여부 판단 |
| 개선 | `data_count` 2 → 3, 계량 로그를 DB와 ops에 실시간 중복 전송 |
| 재측정 | 같은 절차로 업로드 실패 수, 중단 시간, 유실 건수 비교 |

- REPORT의 "중단 없음"은 VIP 이동 시간과 맞지 않아 10초 이하로 바꿨다.
- 강제 정지만으로는 web-1의 로그가 디스크에 남아 재부팅 후 수집될 수 있다. 유실 여부는 **web-2를 정지 후 재생성**하는 조건에서 따로 시험한다 [A2].
- data-3을 추가해도 이미 2중 복제된 볼륨의 쓰기는 멈출 수 있다. 개선 효과는 남은 2대에 새 볼륨이 할당되는지로 판단한다.

### 12.2 S4 보안 사고: 키·링크 유출과 비정상 통신

| 항목 | 내용 |
| --- | --- |
| 목표 | 탐지 5분, 차단 10분, 팀별 다운로드 상한 적용 |
| 재현 | 더미 API 키를 시험 저장소에 커밋, ops에서 대량 다운로드, web-1에서 ops:4444로 모의 통신 |
| 탐지 | gitleaks, 링크별 다운로드 알림, ufw 로그 건수 알림 [A7] |
| 조치 | 링크·키 폐기, 출발지 차단, 감사 기록 확인 |
| 개선 | 기본 만료 7일, 링크별 속도 제한, 팀 상한, VM별 ufw 아웃바운드 허용 목록 |
| 재측정 | 전송 GB, 예상 과금액, 탐지·차단 시간 |

안내서의 S4는 비정상 외부 통신과 시크릿 유출을 함께 다루므로 REPORT의 링크 유출에 모의 통신을 더했다. 4444 통신은 본인 VM 사이에서만 하며 실제 공격 도구는 쓰지 않는다. 개선 전 측정에서는 링크 만료·속도·팀 상한 값을 설정하지 않고 ufw 아웃바운드는 허용하되 로그만 남긴다. 제한 값은 개선 단계에서 켠다.

## 13. 시험 설계

| 구분 | 시험 | 통과 기준 |
| --- | --- | --- |
| 기능 | 업로드 후 체크섬 비교 | 일치 |
| 권한 | 다른 팀 파일 접근 | 404 |
| 캐시 보안 | HIT 확인 후 링크 폐기, 재요청 | 410, 본문 없음 |
| 오류 변환 | 폐기·만료, 속도 초과, 쓰기 DB 중단 [A3] | 410, 429, 503이 그대로 전달 |
| Primary 중단 | Primary를 멈추고 목록, 제한 없는 링크, 제한 링크, 업로드 요청 [A1] | 앞의 둘은 성공, 뒤의 둘은 503 |
| 상한 팀 | Primary를 멈추고 상한 미만 팀과 상한 초과 팀의 제한 없는 링크 요청, 승격 후 사용량 확인 [A11] | 미만은 속도 제한을 받으며 성공, 초과는 거부, 전송량이 빠짐없이 반영 |
| 이어받기 | Range 요청 [A4] | 전체 파일 200, 횟수 1회 |
| 횟수 제한 | 남은 횟수 1에서 동시 요청 10개 | 1개만 성공 |
| 용량 경쟁 | 상한 직전 동시 업로드 | 상한을 넘지 않음 |
| 계량 | 같은 로그 두 번 처리 | 합계 동일 |
| 청구 | 7.2절 예시 입력 | 약 16.67 GB·월 |
| 재현 | destroy 후 apply | 수동 작업 없이 기능 시험 통과 |
| 접근 | 다른 VM에서 포트 검사 | 3.2절 목록 외 차단 |

성능·복구 시험(T1~T8)은 계획서 7장을 따른다.

## 14. 설계 결정과 미결 사항

| 결정 | 대안 | 선택 이유 |
| --- | --- | --- |
| VM + Docker Compose | 쿠버네티스 | 한도 안에서 이중화에 자원을 집중 |
| 격리망 1개 + ufw | 격리망 2개, VPC | 활성 오퍼링과 남은 시간이 제한적. 계층 분리는 약해짐 |
| keepalived VIP | 가상 라우터 LB | 수업에서 검증, 페일오버 측정 가능 |
| SeaweedFS | 로컬 디스크, MinIO | 복제 지원, Apache-2.0 |
| 비동기 DB 복제 | 동기 복제 | Standby 장애 때 쓰기가 멈추지 않음. 최근 기록 유실 가능 |
| 매 요청 인증 + 파일 캐시 | 응답 전체 캐시 | 폐기가 즉시 반영됨. API 요청은 줄지 않음 |

| 미결 | 확인 시점 | 대안 |
| --- | --- | --- |
| 계정 한도와 실습 클러스터 | 구현 전 | 정리 또는 증설 |
| VIP 포트포워딩 | G1 | 가상 라우터 LB |
| 포워딩 후 출발지 IP 보존 | G1 | 라우터 방화벽에서 제한 |
| 안티 어피니티 | W2 | 한계로 기록 |
| 업로드 3초 목표 | T2 | 미달 사유와 개선 결과 기록 |

**근거 자료**: 실습 W1·W2·W3·W7·W9, SOLID Cloud 매뉴얼 02, 로컬 CloudStack provider 0.5.0 스키마, SeaweedFS 위키 Replication·Failover Master Server (2026-11-30 조회).
