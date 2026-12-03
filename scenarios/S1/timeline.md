# S1 타임라인 (양식)

- 시각은 **KST**. 출처는 `marks.csv`(ops 시계, 밀리초), Prometheus 알림 시각, 서버 로그(`logs.txt`), 사용자 메모 중 하나를 반드시 적는다.
- 서버 시간 확인 결과(`precheck.txt`의 최대 오차): ____ ms
- 사용자가 직접 본 것과 한 일은 "사용자"로, 스크립트가 한 일은 "스크립트"로 적는다. 기억으로 채우지 않는다.

## 개선 전 (태그: ______, 기록 폴더: evidence/S1/______)

| 시각 (KST) | 경과 | 본 것 | 한 일 | 누가 | 출처 |
|---|---|---|---|---|---|
| | -01:00 | 정상 상태 | 부하 시작 (5 RPS) | 스크립트 | marks.csv `load_start` |
| | 00:00 | | web-1, data-1 강제 정지 | 사용자 | marks.csv `stop_pressed` |
| | | 콘솔 Stopped | | 사용자 | marks.csv `stopped_seen` |
| | | 첫 share 실패 / 회복 | | - | probe.csv |
| | | 알림 firing: ____ | | - | Prometheus |
| | | | data-2 승격 | 사용자 확인, 스크립트 | marks.csv `promote_start`, `promoted` |
| | | 링크 만들기 회복 | | - | marks.csv `db_write_ok` |
| | | 업로드 회복 또는 15분 초과 | | - | marks.csv `upload_ok` / `upload_timeout` |
| | | | web-1 Start | 사용자 | marks.csv `web1_start` |
| | | | data-1 Start, 재합류 | 사용자, 스크립트 | marks.csv `rejoined` |
| | | 계량 비교 결과 | | 스크립트 | meter.txt |

## web-2 재생성 (계량 유실)

| 시각 (KST) | 본 것 | 한 일 | 누가 | 출처 |
|---|---|---|---|---|
| | | web-2 강제 정지 | 사용자 | |
| | | terraform apply -replace (web-2) | 사용자 | apply 출력 |
| | web-2 ready | | - | health.txt |
| | 빠진 건수 ____, 바이트 ____ | | 스크립트 | meter.txt |

## 개선 후 (태그: ______, 기록 폴더: evidence/S1/______)

위와 같은 표를 다시 채운다.
