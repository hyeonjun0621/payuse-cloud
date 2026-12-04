# S1 장애: web-1과 data-1 동시 정지

상태: **설계 확정** (2026-12-03, 사용자가 추천안대로 확정. 5.2의 구현 방식 변경은 6장 참고). 클라우드 실행은 T6 뒤. 근거: 안내서 3장 S1 카드, docs/DESIGN.md 12.1, 2.4, 7.3, PROMPT.md 프롬프트 6.
표의 "참고"는 단독 정지 측정(T4) 값이며 S1의 결과가 아니다.

## 1. 상황

새벽, 5 RPS 정도의 평소 요청이 들어오는 중에 VIP를 가진 web-1과 DB Primary인 data-1이 동시에 멈춘다(콘솔 강제 정지).
운영자는 알림을 보고 원인을 확인하고, data-2를 수동으로 승격하고, 멈춘 VM을 되살린다.

## 2. 대응 목표

| 지표 | 목표 | 정의 | 참고 (T4 단독 정지) |
|---|---|---|---|
| 다운로드 중단 | **10초 이하** | 횟수 제한 없는 공유 링크(`share`)의 첫 실패부터 25회 연속 성공이 시작된 시각까지 | web-1: 0.2초, data-1: 중단 없음 |
| 업로드 복구 | **15분 이내** | 정지(`stop_pressed`)부터 업로드(`upload`) 25회 연속 성공 시작까지 | data-1 정지 때 820.6초 |
| DB 쓰기 복구 | 기록만 (목표 없음) | 정지부터 횟수 제한 링크 만들기(`link`) 회복까지. 승격 명령 시각을 따로 적는다 | 37.4초 |
| 계량 빠짐 | **0건** | 부하 도구가 받은 다운로드 바이트 합과 `usage_download`에 들어간 같은 링크의 바이트 합의 차 | - |
| 목록 | 기록만 | `list` 실패 구간 | - |

- "중단 없음"(REPORT)은 VIP 이동 시간과 맞지 않아 10초로 정했다(DESIGN 12.1).
- 업로드는 data 1대가 멈추면 실패하는 것이 예상 동작이다(DESIGN 4장 SeaweedFS 장애 특성). 개선 전에는 목표를 못 지킬 수 있으며, 그렇게 되면 미달로 적는다.

## 3. 실행 전 확인 (`precheck.sh`, 읽기 전용)

1. **서버 시간**: 6대(개선 후) 또는 5대의 `NTPSynchronized=yes`, chrony 오차, PC와 ops의 시계 차이. 1초를 넘으면 멈춘다.
2. **백업**: ops의 가장 최근 base 백업 시각, WAL 수신(`pg_receivewal`)이 streaming인지, 마지막 WAL 파일 시각.
3. **복제**: Primary 1대, Standby와 WAL 수신기 2개 streaming, 슬롯 정상(`tests/cloud/health.sh`와 같은 기준).
4. **파일**: 모든 volume이 2벌. volume 서버 수.
5. **복구 절차**: [docs/runbooks/G5.md](../../docs/runbooks/G5.md)의 승격·재합류 절차와 [pitr.md](../../docs/runbooks/pitr.md)가 지금 버전과 맞는지 사람이 읽고 체크한다.
6. **T6이 끝났는지**: `payuse-t6` 작업이 돌고 있으면 멈춘다.

## 4. 실행 절차 (개선 전, 개선 후 같음)

부하는 T6과 같은 도구(`tests/measure/ops/probe.py`)를 ops에서 돌린다. 요청 종류는 `ready list share link upload`, 합계 5 RPS(종류마다 초당 1회), 응답 제한 5초.

### 4.1 본 실행: 동시 정지와 web-1 재시작

| 순서 | 할 일 | 누가 | 기록 (`marks.csv`) |
|---|---|---|---|
| 1 | 부하 시작, 정상 상태 60초 | 스크립트 | `load_start` |
| 2 | 콘솔에서 web-1과 data-1을 **강제 정지**(Force stop). 두 번째 확인 단추를 누른 순간 Enter | 사용자 | `stop_pressed` |
| 3 | 두 VM이 Stopped로 보이면 Enter | 사용자 | `stopped_seen` |
| 4 | 알림(Availability, PrimaryCount, VolumeServers 등) firing 시각을 Prometheus에서 기록 | 스크립트 | `alert_*` |
| 5 | data-1이 Stopped인지 다시 확인하고 `PROMOTE` 입력 → data-2 승격 | 사용자 확인, 스크립트 실행 | `promote_start`, `promoted` |
| 6 | 링크 만들기(DB 쓰기) 회복 대기, ops에서 새 base 백업 | 스크립트 | `db_write_ok` |
| 7 | 업로드 회복을 최대 15분 기다림. 못 지키면 미달로 적고 계속 | 스크립트 | `upload_ok` 또는 `upload_timeout` |
| 8 | web-1 **Start**(재생성 아님). Running이 보이면 Enter | 사용자 | `web1_start`, `web1_running` |
| 9 | data-1 Start → fence 확인 → 새 Standby로 재합류 (T4와 같은 절차) | 사용자 Start, 스크립트 재합류 | `data1_running`, `rejoined` |
| 10 | 부하 정지, 계량 수집 대기(2분), 계량 빠짐 계산 | 스크립트 | `load_stop`, `meter_checked` |
| 11 | 로그 수집(`collect_logs.sh`), health | 스크립트 | - |

- web-1을 다시 켜면 디스크에 남은 접근 로그를 계량 수집기가 다시 읽으므로 빠짐이 0일 것으로 예상한다.
- 승격 뒤 data-2가 Primary가 된다. 다음 실행 전에 data-1을 Primary로 되돌리려면 재배포가 필요하다(6장 결정 1).

### 4.2 계량 유실 실행: web-2 재생성

web-1은 재생성하지 않는다(프롬프트 6). web-2로 따로 잰다.

| 순서 | 할 일 | 누가 |
|---|---|---|
| 1 | 같은 부하 5 RPS, 3분 | 스크립트 |
| 2 | 콘솔에서 web-2 강제 정지 | 사용자 |
| 3 | `terraform apply -replace='module.compute.cloudstack_instance.node["web-2"]'` 로 web-2만 재생성 (plan을 먼저 보여 줌) | 사용자 |
| 4 | web-2 준비 후 부하 정지, 계량 빠짐 계산 | 스크립트 |

- 예상: web-2 디스크에 있던 로그 중 **아직 수집되지 않은 마지막 최대 60초**(수집 주기)가 사라진다. 빠진 건수와 바이트를 잰다.
- 정지 전에 HAProxy가 web-2의 nginx로 보낸 요청만 해당된다(roundrobin이므로 약 절반).

## 5. 개선 설계 (구현됨, 2026-12-04 클라우드 적용·재실행)

결과 (원본에서 만든 표는 [timeline.md](timeline.md)):

| 항목 | 목표 | 개선 전 (v0.1.8) | 개선 후 (v0.1.9, data-3 + 계량 중계) |
|---|---|---|---|
| 공유 다운로드 중단 | 10초 이하 | 0초 (달성) | 0초 (달성) |
| 업로드 회복 | 15분 이내 | 2,291초 (**미달**). data-1을 다시 켤 때 회복 | 194초 (달성). 승격 순간 회복 |
| 계량 빠짐 (본 실행, web-1 정지) | 0건 | 0건 | 0건 |
| 계량 빠짐 (web-2 디스크 교체) | 0건 | 10건, 10,000바이트 (**미달**) | 0건 (달성) |

쓰기(링크 만들기) 중단(개선 전 547초, 개선 후 194초)은 두 번 모두 사람이 승격을 결정할 때까지의 시간이다. 자동 DB 페일오버는 범위 밖이라 개선 대상이 아니다.

### 5.1 `data_count` 2 → 3

| 항목 | 값 |
|---|---|
| Terraform | `data_count = 3` (변수는 이미 2·3만 허용). data-3 IP 192.168.10.23은 이미 모든 VM의 설정에 들어 있어 **기존 VM의 user_data는 바뀌지 않는다** (terraform/main.tf 8, 29행) |
| 자원 | data-3 small(1 vCPU, 2 GiB, 20 GiB) → 합계 **8 vCPU, 16 GiB, 120 GiB**. 계정 한도(VM 8, vCPU 8, 16 GiB, 볼륨 8, 120 GiB)에 딱 맞는다(2026-12-03 확인, evidence/S1/quota-*.png). 여유가 없으므로 VM을 더 만들지 않는다 |
| data-3 역할 | SeaweedFS volume 서버만. DB와 master는 그대로(master는 data-1, data-2, ops 3개, 1대가 멈춰도 과반 유지) |
| 기대 | data-1이 멈춰도 volume 서버 2대(data-2, data-3)가 남아 복제값 001로 **새 volume을 만들 수 있다**. 이미 data-1에 복제본이 있는 volume의 쓰기는 여전히 실패할 수 있다(DESIGN 12.1) |
| 확인 | 재실행 때 새 업로드가 실제로 되는지, 새 volume이 data-2·data-3에 만들어졌는지 `dir/status`로 본다. 안 되면 그대로 적고 원인을 찾는다 |
| 고친 곳 | `tests/cloud/health.sh`(data-3이 있으면 검사), `s1.sh`(data-3이 있으면 VM 목록에 추가). 정책(Conftest)에는 대수 상한이 없어 고칠 것이 없다 |
| 한계 | Prometheus의 node exporter 수집 대상에는 data-3이 없다(기존 VM의 설정을 바꾸지 않기 위해). data-3의 상태는 volume 서버 수 지표와 health로 본다 |

### 5.2 계량 로그 실시간 이중 전송

확정안은 A였다. 구현하면서 ops 쪽 수신을 rsyslog 대신 **앱 이미지 안의 작은 수신기(`app/payuse/relay.py`)** 로 바꿨다(6장 1번).

| 방법 | 내용 | 장점 | 단점 |
|---|---|---|---|
| **A (추천)** nginx syslog → ops rsyslog → ops 계량 수집기 | nginx에 `access_log syslog:server=OPS:5140` 한 줄 추가(같은 JSON, 같은 request_id). ops의 rsyslog가 web별 파일에 메시지 본문만 쓴다. ops에서 기존 계량 수집기를 한 개 더 돌려 그 파일을 읽는다 | 새 도구가 없다(nginx 기본 기능, Ubuntu 기본 rsyslog, 기존 수집기 재사용). request_id 기본키로 중복이 막힌다 | UDP라 네트워크가 바쁘면 일부가 빠질 수 있다. 이 경우 web 쪽 파일이 남아 있으면 그쪽에서 채워진다 |
| B | Fluent Bit 같은 전송 도구로 TCP 전송 | 전송 보장이 더 강하다 | 새 도구와 버전 고정, THIRD_PARTY 추가, 메모리 사용 |

- 방화벽: ops에 UDP 5140을 web 2대에서만 허용(지금 규칙 형식은 TCP만 지원하므로 `firewall.sh`에 프로토콜 칸을 추가). DESIGN 3.2의 "[B6] 계량 로그 수신 방법과 포트는 S1 개선 때 설계"를 채운다.
구현 (Terraform 변수 `meter_to_ops = true`):

| 곳 | 내용 |
|---|---|
| web nginx | `/etc/payuse/nginx-ship/ship.conf`에 `access_log syslog:server=ops:5140,tag=payuse,nohostname payuse;` (변수가 false면 주석뿐) |
| ops `relay` 컨테이너 | UDP 5140으로 받아 web 주소별 `/ship/<IP>/access.log`에 JSON 줄만 쓴다. 허용한 web 주소만 받고 100 MB마다 nginx와 같은 이름으로 순환 |
| ops `meter-web-1`, `meter-web-2` | 기존 계량 수집기(`payuse.meter`)를 그대로 쓰고 이름만 `ops-web-1`, `ops-web-2` |
| data pg | `METER_RELAY=1`이면 앱 계정이 ops에서도 접속 가능 (pg_hba) |
| ufw | ops에 UDP 5140을 web 2대에서만 허용. 규칙 형식에 `포트/udp` 추가 |

로컬 확인 (2026-12-03, 통과): 중계 단위 시험 4개. 배포 통합 시험(`RELAY=1 bash tests/deploy/run.sh`)에서 web 두 대의 수집기를 멈추고 로그를 비운 뒤에도 다운로드 6건이 ops를 거쳐 31초 안에 계량됐고 중복 과금은 0건, 전체 시험 통과(evidence/S1/local-relay-deploy-test.txt). 첫 시도에서 중계 폴더 권한 문제를 발견해 고쳤고(ai-log 52), 두 번째 시도는 PC 메모리 부족으로 업로드가 시간 초과되어 다시 실행했다.

- 기대: web-2를 재생성해도 ops에 같은 줄이 있으므로 빠짐이 0에 가까워진다. 4.2를 다시 해서 비교한다.

## 6. 결정 (2026-12-03, 추천안대로 확정)

| 항목 | 결정 |
|---|---|
| 현재 Primary가 data-2인 문제 | T6이 끝나면 **개선 전 태그로 전체를 다시 배포**해 data-1을 Primary로 되돌리고 시작한다. (2026-12-04 추천안 적용) g3.sh는 태그가 현재 커밋과 같아야 하므로 v0.1.7로는 배포할 수 없다. 개선 코드가 들어 있지만 변수가 모두 기본값(data_count 2, meter_to_ops·s4_hardening false)인 새 태그 v0.1.8을 개선 전 상태로 쓴다. 이때 앱 이미지의 /ship 폴더, nginx의 빈 include, ufw 나가는 규칙(기록만 하는 log 모드), needrestart 설정이 v0.1.7과 다르지만 요청 처리와 장애 동작은 바뀌지 않는다. `s1.sh`는 data-1이 Primary가 아니면 멈춘다 |
| 계량 이중 전송 | A (nginx syslog → ops → 기존 수집기) |
| 계정 한도 | 확인함(2026-12-03): data-3까지 들어간다. web-2 교체는 지운 뒤 만들므로(create_before_destroy 없음) 한도를 넘지 않는다 |

구현 중 바꾼 것 (2026-12-03 사용자 지시로 추천 방식 유지):

1. ops의 수신을 rsyslog 설정 대신 앱 이미지의 수신기(`relay.py`, 약 80줄)로 바꿨다. 이유: rsyslog는 VM의 설정이라 로컬 Docker 통합 시험으로 확인할 수 없고, 메시지 머리말 처리도 버전에 따라 다르다. 수신기는 컨테이너라 배포 통합 시험에서 끝까지 확인했다. 새 외부 도구는 없다.

## 7. 캡처 목록 (사용자가 찍음, 공개 전 IP 가림)

| 파일 | 내용 | 시점 |
|---|---|---|
| `1-console-stopped.png` | 콘솔에서 web-1, data-1이 Stopped | 4.1 순서 3 |
| `2-alerts-firing.png` | Grafana/Prometheus 알림 firing 목록 | 순서 4 |
| `3-dashboard.png` | 대시보드의 가용성·업로드 실패·volume 서버 수 그래프 | 순서 7 이후 |
| `4-console-running.png` | 두 VM Running | 순서 9 |
| `5-web2-replace-plan.png` | web-2 재생성 plan 요약 | 4.2 순서 3 |
| 같은 이름 `-after` | 개선 후 재실행의 같은 화면 | 재실행 |

## 8. 파일

| 파일 | 용도 |
|---|---|
| `precheck.sh` | 3장 확인(읽기 전용) |
| `collect_logs.sh` | 실행 구간의 로그와 상태 수집(읽기 전용) |
| `timeline.md` | 분 단위 타임라인 양식 |
| `postmortem.md` | 포스트모템 양식 |
| `s1.sh` | 4장 실행 스크립트 (`run`, `web2` × `before`, `after`) |
| `tests/measure/ops/meter_check.py` | 부하 도구가 받은 바이트와 계량된 바이트 비교 |
