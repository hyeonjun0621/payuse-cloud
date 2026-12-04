# 진행 상태

갱신: 2026-12-02

## 결정값

| 항목 | 값 |
|---|---|
| 과금 | 저장 + 다운로드 |
| 마감 | 2026-12-13 (사용자 답변 2026-12-02) |
| 하루 작업 시간 | 4~5시간 |
| 설계 문제 | A1~A10, B1~B10 추천안 모두 적용, A11은 예약 없이 허용 (2026-11-30) |
| 서비스 이름 | 페이유즈 클라우드 (PayUse Cloud). 웹 검색 2회에서 같은 이름을 찾지 못함. 상표 DB 조회는 하지 않음 |
| 남은 한도 | 사용자 확인(2026-12-01): G1 필요량(VM 5, vCPU 7, 14 GiB, 볼륨 5, 100 GiB, 네트워크 1, 공용 IP 2)에 충분. 정확한 값은 전달받지 않음. S1 개선(VM 6, vCPU 8, 16 GiB, 볼륨 6, 120 GiB)은 한도 안에 들어감(vCPU, 메모리, 디스크는 꽉 참). 콘솔 확인(2026-12-03, evidence/S1/quota-compute.png, quota-storage.png): 한도 VM 8, vCPU 8, 메모리 16 GiB, 볼륨 8, Primary storage 120 GiB. 지금 사용 VM 5, vCPU 7, 14 GiB, 볼륨 5, 100 GiB |

## 단계

| 단계 | 상태 | 근거 |
|---|---|---|
| 0. 준비 (W1) | 진행 중 | 아래 표 |
| 1. Terraform, VIP (W2, W3, G1) | **G1 통과** (2026-12-01) | evidence/G1 |
| 2. 파일 API (W6) | **로컬 시험 통과** (계량 포함 61개, 건너뜀 없음) | evidence/W8/local-test.txt, `bash tests/local/run.sh` |
| 3. 이중화, 배포 (W4, W5, W7, W10, G2, G3) | **G2, G3 통과** | evidence/G2, G3, W4-W7 |
| 4. 계량, 모니터링, 정책 (W8, W9, W13, G4) | **로컬 시험 통과** (계량, 알림 규칙, 알림 1건, 정책 11개). **G4 통과** (2026-12-02) | evidence/G4, W8, W13, docs/security-scan.md |
| 5. 측정 (W11, W12, W17, G5) | **완료** (2026-12-04). T1~T8 완료, G5(측정 원본 저장) 충족. T6: 24시간 432,001회 중 실패 2회, 성공률 99.9998%(예정 432,000회 기준)로 99.9% 달성. 첫 시도(12/3 03:32 시작)는 ops 자동 업데이트가 측정 작업을 재시작해 앞 12시간 기록이 지워졌고(ai-log 53), 결과는 재시작된 12/3 15:57~12/4 15:57의 온전한 24시간. ops의 apt-daily 타이머를 임시 중지했다가 collect 뒤 다시 켬(2026-12-04 20:2x 사용자 출력 `2 timers listed`) | docs/measurements.md, docs/bottleneck.md, evidence/T6/20261203-033207-slo |
| 6. 시나리오 (W14, W15, G6) | **완료, G6 충족** (2026-12-05). **S1 클라우드 실행 완료** (2026-12-04, 4회: 개선 전·후 × 본 실행·web-2). 업로드 회복 2,291초 → 194초, web-2 교체 계량 빠짐 10건 → 0건, 다운로드 중단 0초(scenarios/S1/timeline.md). **S4 클라우드 실행 완료** (2026-12-05, 개선 전 v0.1.9, 개선 후 v0.1.10 `s4_hardening=true`). 대량 다운로드 5.24 GB → 1.00 GB(팀 상한 1 GB, 이후 429), 청구 262 → 50(예시 단가), 4444 시도는 web-1 통과·알림 없음 → web-1에서 차단·UfwOutBlocks 85초, 링크 만료 없음 → 7일, 키 탐지 2.0초 → 1.9초. 개선 후 LinkAbuse는 상한에 먼저 막혀 울리지 않음. 출발지 차단은 스크립트 규칙 오류(ai-log 57)를 고쳐 따로 확인(evidence/S4/20261205-043628-after-source). 첫 개선 후 실행은 토큰 만료로 중단·재실행(ai-log 58). scenarios/S4/timeline.md, README 5장. 포스트모템 작성(2026-12-05, scenarios/S1/postmortem.md, scenarios/S4/postmortem.md). **G6(시나리오 전후 수치 확보) 충족**: S1·S4 모두 개선 전·후 원본(evidence/S1, evidence/S4), 타임라인, 전후 수치, 포스트모템이 있음. 설계 확정 (2026-12-03, 추천안대로). 개선 코드와 실행 스크립트 작성, 로컬 시험 통과(템플릿, 배포 통합 RELAY=1, 알림 규칙, 단위, Trivy 설정, 시크릿). 클라우드 실행은 T6 뒤. 결정(2026-12-03, 추천안): S4 대량 다운로드 상한 1,200회·12 GB·10분, 계량 수신은 앱 수신기(relay.py). 계정 한도 확인함(2026-12-03): data-3까지 딱 맞음 | scenarios/S1, scenarios/S4, evidence/S4/leak-test-local |
| 7. 리포트, 제출 (W16, G7) | 시작 전 | - |

### W1 세부

| 항목 | 상태 | 근거 |
|---|---|---|
| 문서 변환 | 완료 | docs/PLAN.md, docs/DESIGN.md, docs/diagrams |
| 모순 검토 | 완료. A1~A11, B1~B10 문서 반영 | docs/ISSUES.md |
| 저장소 구조, CLAUDE.md, .gitignore | 완료 | 파일 |
| 한도 캡처 | 제출함(2026-12-03) | evidence/S1/quota-compute.png, quota-storage.png |
| gitleaks | 완료 | 8.30.1 Docker 실행, 21개 파일과 커밋 이력 탐지 0건, 더미 시험 1건 탐지 |
| 첫 커밋 | 완료 | GitHub noreply 주소 사용 (이 저장소에만 설정), push 안 함 |

### W2, W3 세부

| 항목 | 상태 | 근거 |
|---|---|---|
| fmt, init, validate | 통과 | provider 0.5.0 |
| 템플릿, ufw, setup.sh, VIP 전환 | Docker에서 통과 | `bash tests/templates/run.sh` |
| 측정 도구 | 통과 | `python tests/g1/test_tools.py` |
| plan 검사 | 통과 (13 create, VM 5, 100 GB, OK) | evidence/G1/plan_check.txt |
| apply 1차 (2026-12-01 12:47) | **실패.** 네트워크와 egress 방화벽만 생성 확인. 안티 어피니티 그룹은 만든 뒤 조회(listAffinityGroups)가 계정에 허용되지 않아 중단. VM은 만들어지지 않음 | 사용자가 준 출력 |
| 안티 어피니티 | 이 계정에서 provider로 관리할 수 없음. 그룹이 남았는지 **미확인** | 같음 |
| apply 2차 (2026-12-01) | 13:07 시작. 안티 어피니티를 끄고 실행. `Apply complete! 9 added, 0 changed, 0 destroyed`, 55.8초, state 자원 11개. 콘솔에 남은 그룹이 있는지는 받지 못함 | 사용자가 준 출력 |
| 재생성 (2026-12-01) | 허용 출발지를 10.0.0.10/32로 바꾸고 web-1, web-2, ops, 포트포워딩, VIP를 다시 만듦. 1차 431 오류(F4), 포트포워딩을 함께 재생성해 `5 added, 1 changed, 5 destroyed`, 38.4초 | evidence/G1/plan_replace.txt, 사용자가 준 출력 |
| SSH 2201 접속 | **통과** (10.0.0.10/32로 바꾼 뒤). ops cloud-init done, ready | 사용자가 준 출력 |
| 443 접속 | **통과.** 안(ops→VIP)과 밖(VPN→공용 IP) 모두 node=web-1. 부팅 직후의 124는 설치 중으로 보이나 원인은 확인하지 않음 | 사용자가 준 출력 |
| VIP 위치 | 통과. web-1에만 있음. 두 web의 nginx, keepalived active | 같음 |
| SSH 비밀번호 로그인 | 거부됨 (ops) | 같음 |
| 5대 접속, cloud-init (W2) | 통과. 5대 모두 done, ready. 콘솔의 Running 표시는 받지 않음 | 사용자가 준 출력 |
| VIP 전환 측정 (2026-12-01) | 2차 측정: web-1 → web-2 중단 0.630초(실패 3건), web-2 → web-1 실패 0건. 968건에서 중단, 중간에 멈춤. 1차 측정(전환 중단 0.638초)의 CSV는 2차가 덮어써 남아 있지 않음 | evidence/G1/probe.csv, probe-summary.txt |
| 전환과 무관한 실패 | PC에서 잰 2차에 5구간 6건(약 0.6%). ops에서 잰 300회는 실패 0. VPN·PC 구간이 의심되지만 횟수가 적어 **확정하지 않음** | evidence/G1/probe-summary.txt, inside-probe.txt |
| 출발지 IP | 10.0.0.x 보존 (443, 2201). ufw의 게이트웨이 허용을 코드에서 제거. **VM에는 다음 재생성 때 적용** | 사용자가 준 출력 |
| 포트 검사 | 통과. 밖에서 443, 2201만 열림. ops 60, web-2 48, data-1 60개 모두 mismatch=0 | 같음 |
| 정지 확인 | web-1 로그가 14:10:14에 끊기고 14:11:18에 부팅. web-2는 14:10:13 MASTER, 14:11:31 BACKUP. 응답 서버가 바뀐 시각과 일치 | evidence/G1/web1-boot.txt, web2-keepalived.txt (UTC) |
| G1 (W3) | **통과.** web-1 정상 정지 중 같은 외부 주소로 web-2가 응답. VIP 방식 유지, LB로 바꾸지 않음. 강제 종료는 S1에서 시험 | 위 항목, probe.csv |

결정(2026-11-30): 서비스용 공용 IP 별도 사용(총 2개), SSH 공개키만 허용, ufw는 G1 전까지 VPN 대역과 게이트웨이 함께 허용, 안티 어피니티 기본 켬, web-1 재생성은 선택 절차.

### G2, G3 세부

| 항목 | 결과 | 근거 |
|---|---|---|
| G1 자원 삭제 (2026-12-01) | 11 destroyed, 35.5초, state 비어 있음 | 사용자가 준 출력 |
| 배포 v0.1.0 (2026-12-01 23:01) | 11 added, 67.9초. plan_check OK. 설치에 걸린 시간은 재지 않음 | 같음 |
| 5대 설치, 컨테이너, VIP, 복제 | HEALTH OK. Primary data-1, Standby와 WAL 수신 streaming, 스키마 0002, 외부 readyz 성공 | evidence/G2/health.txt |
| 업로드·다운로드·링크 폐기, 2중 저장 | 통과. smoke 21개, volume 1·5 모두 2벌 | evidence/G2/smoke.txt, health-with-files.txt |
| 한쪽 정지, 재부팅, 포트 검사, 백업 | 통과. volume 1대 정지 중 읽기 성공·업로드 503(예상), data-2 재부팅 뒤 HEALTH OK, 외부 443·2201만 열림, 5대 mismatch=0, basebackup 4.3 MB와 타이머 active | evidence/G2 |
| 자원 여유 | ops 사용 가능 1,181 MB, data 1,398~1,455 MB, web 약 3,290 MB, 디스크 16~36% (부하 없음) | evidence/G2/versions.txt |
| WAL 수신 확정 지연 | 25초 → 3분 13초 → 9분 31초로 늘어남. ops가 16 MB 조각이 찰 때까지 확정하지 않음. `--synchronous`를 추가, 클라우드 확인 전 | evidence/G2/health*.txt |
| **G2** | **통과** (2026-12-01): DB 복제와 파일 2중 복제 확인 | 위 항목 |
| G3 1차 (v0.1.1, 2026-12-01 23:39~) | **실패.** 삭제 51.4초, 배포 58.2초. 설치 시간이 web-1 9:34, data-1 11:23, ops 16:41, data-2 21:22로 길고, web-2는 이미지 빌드의 apt-get update에서 25분 넘게 멈춤. data-2가 준비되기 전 업로드 503. 준비된 뒤 smoke 21개 통과 | evidence/G3, 사용자가 준 출력 |
| G3 실행 준비 (2026-12-02) | v0.1.2 태그가 수정분 없이 v0.1.1과 같은 커밋(4f78721)이었음. 삭제 전에 발견해 취소하고 v0.1.3(a113ffa)으로 실행 | git, 사용자가 준 출력 |
| **G3** (v0.1.3, 02:20) | **통과.** 삭제 11개 49초, 배포 11개 78초, 배포 시작부터 HEALTH OK까지 745초, smoke 통과까지 **752초(12분 32초)**. smoke 21개 통과, volume 1 2벌, 재시도 0회, SSH로 고친 것 없음 | evidence/G3/20261202-022022 |
| 설치 시간 (부팅 → ready) | web-1 11:03, ops 8:05, data-1 8:00, web-2 3:32, data-2 3:10. 같은 역할끼리도 차이가 큼. 원인 **미확인** | install.txt |
| WAL 수신 확정 지연 | `--synchronous` 적용 뒤 두 번 모두 0.008초 이하 (G2 때 최대 9분 31초). 부하 없음 | health*.txt |

### G4 세부 (2026-12-02, v0.1.3)

| 항목 | 결과 | 근거 |
|---|---|---|
| 실행 | 첫 실행(04:05)은 청구·대상·규칙까지 결과를 남기고, 알림 시험의 결과가 없음. 두 번째 실행(04:28)이 끝까지 진행. 다시 실행한 이유는 전달받지 않음 | evidence/G4/20261202-040545, 20261202-042811 |
| 청구 | 10 MB 5번 다운로드가 0.050000 GB로 나옴. 두 번 모두 OK, 대기 36초와 56초. 단가는 예시값 | billing.txt |
| 대시보드, 수집 | 화면 확인, 대상 10개 모두 up, 알림 12개 모두 inactive | 1-dashboard.png, 2-targets.png, 3-alerts.png |
| 알림 | data-2 volume 정지 명령 시작부터 firing까지 47초(확인 간격 10초). 다시 켠 뒤 14초 안에 해제, 쓰기 201 | alert.txt, 4-firing.png, write.txt |
| 정책 | 실제 plan에서 5개 통과, 실패 0. `No changes` (배포 상태와 코드가 같음) | policy-real-plan.txt |
| 가용성 | 02:30:31부터 1,398회 중 실패 3. 모두 감시 시작 직후 10초(02:30:31~41). DB 설치 완료(02:30:27) 직후라 시작 순서로 보이나 웹 로그는 확인하지 않음 | availability-fails.txt |
| p95 패널 | 47.5 ms는 첫 구간(50 ms)에서 보간한 값으로 보임. 성능 결과로 쓰지 않음. 요청이 끊긴 뒤에도 마지막 값이 남아 보일 수 있어 stat 4개를 현재 값 조회로 바꿈(**배포 전**) | 4-firing.png, deploy/monitor/grafana |
| **G4** | **통과** | 위 항목 |

### G5 준비 (2026-12-02)

| 항목 | 결과 | 근거 |
|---|---|---|
| T1~T8 스크립트 | 작성. T1·T2·T3(부하)·T6·T7과 표 만들기는 SSH·systemd를 흉내 낸 로컬 Docker에서 통과 | evidence/W11-W17/measure-test.txt |
| T4, T5 | T4 data-2 순서(VM은 멈추지 않음), 중단 시간 계산, 표 삭제·복원 SQL은 로컬에서 통과. **실제 VM 정지, 승격·재합류, T5 전체 순서는 실행하지 않음** | 같음 |
| 기존 시험 | 앱, 배포 통합(95개), 템플릿 다시 통과 | evidence/W11-W17 |
| 시작 전 확인 | v0.1.4 클라우드에서 4번 통과(내 서버, 디스크, 4.5 GB, 복제, 알림) | evidence/superseded/v0.1.4 |
| v0.1.4 1차 측정 | T8·T7·T1 1회 후 T1 2번째 준비에서 401로 중단. web 사이 시계 차이로 JWT `iat` 거절(앱 버그). v0.1.5에서 고치고 처음부터 다시 잼 | ISSUES L11, evidence/superseded/v0.1.4 |
| v0.1.6 기준 측정 | T8·T7·T1(4회)·PC 비교·T2·T3 완료. T2 미달(503 25건, p95 6.52초). 원인과 병목은 docs/bottleneck.md | docs/measurements.md |
| 개선 | assign 재시도(ISSUES L13). v0.1.7 T2: 실패 25→0건, p95 6.52→6.93초(미달 유지) | docs/bottleneck.md, evidence/T2 |
| 배포 변경 | nginx `CACHE_OFF`(기본 0), 대시보드 현재 값, 안티 어피니티 기본 끔. 새 태그 배포 전 | ISSUES L3, L10 |

### W6 세부

| 설계서 13장 시험 | 결과 |
|---|---|
| 기능(체크섬), 권한, 캐시 보안, 오류 변환, 이어받기, 횟수 제한, 용량 경쟁 | 통과 |
| Primary 중단 (응답 없음, 강제 종료, 승격) | 통과 |
| 상한 팀: 허용, 속도 제한, 거부 | 통과 |
| 상한 팀: 승격 후 전송량 반영 | **건너뜀** (계량 수집기 W8) |
| 계량, 청구 예시 | 하지 않음 (W8) |
| 재현, 접근 | 하지 않음 (클라우드 필요) |
| HAProxy를 거친 동작 | 하지 않음 (W7) |

모두 PC의 Docker 결과이며 성능 수치는 클라우드 측정값이 아니다.

## 내가 결정할 것

없음. S1 개선까지의 한도는 2026-12-03 확인함

## 다음 할 일

1. 완료(2026-12-01): 공개 저장소 https://github.com/hyeonjun0621/payuse-cloud, 태그 v0.1.0(089caff). 로그인 없이 태그를 받을 수 있고 GitHub Actions `check`가 main과 태그에서 성공
2. 완료(2026-12-02): G4. 프롬프트 5 도구 작성 완료. 다음은 v0.1.4 배포와 docs/runbooks/G5.md 실행
3. 완료(2026-12-02): 이미지 검사 결과를 docs/security-scan.md에 옮김. 수정판이 있는 공식 이미지 항목은 사용자 결정 필요
