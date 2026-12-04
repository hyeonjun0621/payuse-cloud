# S1 타임라인

`python scenarios/S1/make_timeline.py`가 evidence/S1의 원본에서 만든다. **손으로 고치지 않는다.**
알림이 울린 시각은 Prometheus 기록에 남기지 않아 표에 없다. 캡처(2-alerts-firing.png)로 본다.

## 개선 전 본 실행

태그 v0.1.8, 기록 [evidence/S1/20261204-204909-before](../../evidence/S1/20261204-204909-before), 노드 web-1 web-2 data-1 data-2 ops. 서버 시계와 PC의 차이 최대 1061 ms. 경과는 정지 순간(00:00) 기준.

| 시각 (KST) | 경과 | 일 | 출처 |
|---|---|---|---|
| 20:50:02 | -01:57 | 부하 시작 (5 RPS) | marks.csv `load_start` |
| 20:52:00 | 00:00 | web-1, data-1 강제 정지 (사용자) | marks.csv `stop_pressed` |
| 20:53:11 | 01:10 | 콘솔에서 Stopped 확인 (사용자) | marks.csv `stopped_seen` |
| 20:53:12 | 01:12 | 읽기(share, list) 정상 확인 | marks.csv `read_checked` |
| 21:01:02 | 09:02 | data-2 승격 시작 (사용자 확인) | marks.csv `promote_start` |
| 21:01:04 | 09:04 | 승격 완료 | marks.csv `promoted` |
| 21:01:34 | 09:33 | 링크 만들기(DB 쓰기) 연속 성공 | marks.csv `db_write_ok` |
| 21:07:33 | 15:33 | 업로드 15분 안에 회복 안 됨 | marks.csv `upload_timeout` |
| 21:29:08 | 37:08 | web-1 Start (사용자) | marks.csv `web1_start` |
| 21:29:31 | 37:31 | web-1 Running (사용자) | marks.csv `web1_running` |
| 21:29:42 | 37:41 | data-1 Start (사용자) | marks.csv `data1_start` |
| 21:29:48 | 37:47 | data-1 Running (사용자) | marks.csv `data1_running` |
| 21:38:03 | 46:03 | data-1 새 Standby로 재합류 | marks.csv `rejoined` |
| 21:38:07 | 46:07 | 모든 요청 종류 연속 성공 | marks.csv `recovered` |
| 21:38:50 | 46:50 | 부하 정지 | marks.csv `load_stop` |
| 21:43:54 | 51:54 | 계량 비교 | marks.csv `meter_checked` |

요청 14585회, 실패 2839회.

| 요청 종류 | 요청 | 실패 | 중단 구간 (첫 실패 → 연속 성공 시작, 길이) |
|---|---|---|---|
| link | 2917 | 547 | 20:51:59 → 21:01:06, 547초 |
| list | 2917 | 1 | 20:51:59 → 20:52:00, 1초 |
| ready | 2917 | 0 | 없음 |
| share | 2917 | 0 | 없음 |
| upload | 2917 | 2291 | 20:51:59 → 21:30:10, 2291초 |

실패 내용: upload 0 TimeoutError 1739회, upload 503 - 552회, link 503 - 547회, list 0 TimeoutError 1회

계량: 부하 도구가 받은 공유 다운로드 2,917,000바이트, 서비스 계량 2,917,000바이트, 빠짐 **0바이트(0.0건)** (meter.txt).

참고: 계량 확인 도구가 /api/usage를 API 키로 불러 403으로 멈춤. 고친 뒤 resume_tail.sh로 마무리(ai-log 54).

## 개선 후 본 실행

태그 v0.1.9, 기록 [evidence/S1/20261204-232455-after](../../evidence/S1/20261204-232455-after), 노드 web-1 web-2 data-1 data-2 data-3 ops. 서버 시계와 PC의 차이 최대 890 ms. 경과는 정지 순간(00:00) 기준.

| 시각 (KST) | 경과 | 일 | 출처 |
|---|---|---|---|
| 23:25:44 | -02:03 | 부하 시작 (5 RPS) | marks.csv `load_start` |
| 23:27:48 | 00:00 | web-1, data-1 강제 정지 (사용자) | marks.csv `stop_pressed` |
| 23:28:17 | 00:28 | 콘솔에서 Stopped 확인 (사용자) | marks.csv `stopped_seen` |
| 23:28:18 | 00:30 | 읽기(share, list) 정상 확인 | marks.csv `read_checked` |
| 23:30:57 | 03:09 | data-2 승격 시작 (사용자 확인) | marks.csv `promote_start` |
| 23:31:00 | 03:11 | 승격 완료 | marks.csv `promoted` |
| 23:31:29 | 03:41 | 링크 만들기(DB 쓰기) 연속 성공 | marks.csv `db_write_ok` |
| 23:31:40 | 03:52 | 업로드 연속 성공 | marks.csv `upload_ok` |
| 23:34:57 | 07:08 | web-1 Start (사용자) | marks.csv `web1_start` |
| 23:35:04 | 07:16 | web-1 Running (사용자) | marks.csv `web1_running` |
| 23:35:12 | 07:23 | data-1 Start (사용자) | marks.csv `data1_start` |
| 23:35:19 | 07:31 | data-1 Running (사용자) | marks.csv `data1_running` |
| 23:39:08 | 11:19 | data-1 새 Standby로 재합류 | marks.csv `rejoined` |
| 23:39:11 | 11:23 | 모든 요청 종류 연속 성공 | marks.csv `recovered` |
| 23:39:43 | 11:55 | 부하 정지 | marks.csv `load_stop` |
| 23:42:15 | 14:27 | 계량 비교 | marks.csv `meter_checked` |

요청 4190회, 실패 390회.

| 요청 종류 | 요청 | 실패 | 중단 구간 (첫 실패 → 연속 성공 시작, 길이) |
|---|---|---|---|
| link | 838 | 194 | 23:27:49 → 23:31:03, 194초 |
| list | 838 | 0 | 없음 |
| ready | 838 | 0 | 없음 |
| share | 838 | 0 | 없음 |
| upload | 838 | 196 | 23:27:49 → 23:31:03, 194초; 23:35:24 → 23:35:26, 2초 |

실패 내용: link 503 - 194회, upload 503 - 194회, upload 0 TimeoutError 2회

계량: 부하 도구가 받은 공유 다운로드 838,000바이트, 서비스 계량 838,000바이트, 빠짐 **0바이트(0.0건)** (meter.txt).

## 개선 전 web-2 재생성

태그 v0.1.8, 기록 [evidence/S1/20261204-221424-before-web2](../../evidence/S1/20261204-221424-before-web2), 노드 web-1 web-2 data-1 data-2 ops. 서버 시계와 PC의 차이 최대 1045 ms. 경과는 정지 순간(00:00) 기준.

| 시각 (KST) | 경과 | 일 | 출처 |
|---|---|---|---|
| 22:15:13 | -25:49 | 부하 시작 (5 RPS) | marks.csv `load_start` |
| 22:41:03 | 00:00 | web-2 강제 정지 (사용자) | marks.csv `web2_stop` |
| 22:48:27 | 07:23 | terraform으로 web-2 재생성 끝 (사용자 Enter) | marks.csv `web2_replaced` |
| 22:51:01 | 09:57 | 새 web-2 준비 | marks.csv `web2_ready` |
| 22:51:43 | 10:40 | 부하 정지 | marks.csv `load_stop` |
| 22:54:16 | 13:13 | 계량 비교 | marks.csv `meter_checked` |

요청 10898회, 실패 0회.

| 요청 종류 | 요청 | 실패 | 중단 구간 (첫 실패 → 연속 성공 시작, 길이) |
|---|---|---|---|
| link | 2179 | 0 | 없음 |
| list | 2180 | 0 | 없음 |
| ready | 2180 | 0 | 없음 |
| share | 2180 | 0 | 없음 |
| upload | 2179 | 0 | 없음 |

실패 내용: 없음

계량: 부하 도구가 받은 공유 다운로드 2,180,000바이트, 서비스 계량 2,170,000바이트, 빠짐 **10,000바이트(10.0건)** (meter.txt).

## 개선 후 web-2 재생성

태그 v0.1.9, 기록 [evidence/S1/20261204-234959-after-web2](../../evidence/S1/20261204-234959-after-web2), 노드 web-1 web-2 data-1 data-2 ops. 서버 시계와 PC의 차이 최대 892 ms. 경과는 정지 순간(00:00) 기준.

| 시각 (KST) | 경과 | 일 | 출처 |
|---|---|---|---|
| 23:51:07 | -18:01 | 부하 시작 (5 RPS) | marks.csv `load_start` |
| 00:09:09 | 00:00 | web-2 강제 정지 (사용자) | marks.csv `web2_stop` |
| 00:56:03 | 46:54 | terraform으로 web-2 재생성 끝 (사용자 Enter) | marks.csv `web2_replaced` |
| 00:56:07 | 46:58 | 새 web-2 준비 | marks.csv `web2_ready` |
| 00:56:40 | 47:30 | 부하 정지 | marks.csv `load_stop` |
| 01:03:38 | 54:28 | 계량 비교 | marks.csv `meter_checked` |

요청 15000회, 실패 0회.

| 요청 종류 | 요청 | 실패 | 중단 구간 (첫 실패 → 연속 성공 시작, 길이) |
|---|---|---|---|
| link | 3000 | 0 | 없음 |
| list | 3000 | 0 | 없음 |
| ready | 3000 | 0 | 없음 |
| share | 3000 | 0 | 없음 |
| upload | 3000 | 0 | 없음 |

실패 내용: 없음

계량: 부하 도구가 받은 공유 다운로드 3,000,000바이트, 서비스 계량 3,000,000바이트, 빠짐 **0바이트(0.0건)** (meter.txt).

참고: web-2 정지 뒤 다시 만들기까지 47분이 걸려 시험 계정 토큰(1시간)이 만료되고 계량 확인이 401로 멈춤. Primary DB에서 /api/usage와 같은 계산식으로 계량값을 읽어 비교(meter-from-db.txt, ai-log 55). 부하 도구는 50분 상한으로 00:41에 끝남.
