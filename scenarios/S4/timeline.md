# S4 타임라인

`python scenarios/S4/make_timeline.py`가 evidence/S4의 원본에서 만든다. **손으로 고치지 않는다.**
Prometheus 알림 첫 기록은 1분 간격 기록이라 실제 firing보다 최대 1분 늦을 수 있다. 캡처는 각 폴더의 png로 본다.

## 개선 전

태그 v0.1.9, 기록 [evidence/S4/20261205-011520-before](../../evidence/S4/20261205-011520-before). 서버 시계와 PC의 차이 최대 1046 ms.

| 시각 (KST) | 일 | 출처 |
|---|---|---|
| 01:16:12 | 더미 키를 별도 저장소에 커밋 (사고 시작) | leak/marks.csv `key_commit` |
| 01:16:14 | gitleaks 발견 | leak/marks.csv `key_detected` |
| 01:16:17 | 키 폐기 | marks.csv `key_revoked` |
| 01:16:18 | 폐기한 키로 요청 → 401 | marks.csv `key_blocked` |
| 01:16:19 | 공유 링크 대량 다운로드 시작 (사고 시작) | marks.csv `abuse_start` |
| 01:18:26 | Prometheus LinkAbuse 첫 기록 (1분 단위) | logs.txt (Prometheus ALERTS) `alert:LinkAbuse` |
| 01:18:31 | LinkAbuse firing 확인 (스크립트) | marks.csv `link_detected` |
| 01:18:32 | 링크 폐기 | marks.csv `link_revoked` |
| 01:18:33 | 폐기한 링크 → 410 | marks.csv `link_blocked` |
| 01:22:11 | 출발지 차단 규칙 추가 | marks.csv `source_blocked` |
| 01:22:14 | 출발지 차단 규칙 제거 | marks.csv `source_unblocked` |
| 01:22:16 | ops에서 VIP 다시 연결됨 | marks.csv `service_reachable_again` |
| 01:22:18 | 대량 다운로드 도구 종료 | marks.csv `abuse_stop` |
| 01:22:19 | web-1 → ops:4444 연결 시도 1회 (사고 시작) | marks.csv `probe_4444` |
| 01:24:25 | 120초 뒤 ufw 알림 없음 | marks.csv `probe_4444_not_alerted` |

- 키: 커밋 → 발견 2.0초, 발견 → 401 확인 3.8초 (leak 시각은 PC 시계)
- 대량 다운로드: 요청 200 524회, 410 676회, 받은 바이트 5,240,000,000, 마지막 200은 첫 요청 130.7초 뒤, 첫 거절은 131.0초 뒤 (abuse.csv)
- 링크: 시작 → LinkAbuse 확인 132초, 시작 → 410 134초
- web-1 nginx 공유 경로 응답 코드별 건수 (구간): {200: 262, 410: 339}
- web-2 nginx 공유 경로 응답 코드별 건수 (구간): {200: 262, 410: 338}
- ufw ops: 들어오는 연결 BLOCK 3줄 (logs.txt, 4444 SYN 재전송 포함)
- ufw web-1: 나가는 연결 ALLOW 3줄 (logs.txt, 4444 SYN 재전송 포함)
- 4444 시도 결과: `exit=124` (124는 3초 제한에 걸림)
- 만든 링크의 만료: 없음 (link.json, UTC)
- 계량·청구: 이번 달 다운로드 5,240,000,000바이트, 팀 상한 None, 청구 262.0013 (예시 단가) (usage.json)

참고: 출발지 차단이 막히지 않은 것은 시험 스크립트의 규칙이 ufw에 들어가지 않았기 때문이다(이미 있는 'ops → any 443 허용'과 조건이 같아 `Skipping inserting existing rule`, ai-log 57). 서비스의 결함이 아니다.

## 개선 후

태그 v0.1.10, 기록 [evidence/S4/20261205-040716-after](../../evidence/S4/20261205-040716-after). 서버 시계와 PC의 차이 최대 1376 ms.

| 시각 (KST) | 일 | 출처 |
|---|---|---|
| 04:08:13 | 시험 팀 다운로드 상한 1 GB (대응 절차) | marks.csv `team_limit_set` |
| 04:08:16 | 더미 키를 별도 저장소에 커밋 (사고 시작) | leak/marks.csv `key_commit` |
| 04:08:18 | gitleaks 발견 | leak/marks.csv `key_detected` |
| 04:08:21 | 키 폐기 | marks.csv `key_revoked` |
| 04:08:22 | 폐기한 키로 요청 → 401 | marks.csv `key_blocked` |
| 04:08:24 | 공유 링크 대량 다운로드 시작 (사고 시작) | marks.csv `abuse_start` |
| 04:19:09 | LinkAbuse 10분 동안 firing 없음 | marks.csv `link_not_detected` |
| 04:23:59 | 링크 폐기 | marks.csv `link_revoked` |
| 04:24:01 | 폐기한 링크 → 410 | marks.csv `link_blocked` |
| 04:24:20 | 출발지 차단 규칙 추가 | marks.csv `source_blocked` |
| 04:24:27 | 출발지 차단 규칙 제거 | marks.csv `source_unblocked` |
| 04:24:28 | ops에서 VIP 다시 연결됨 | marks.csv `service_reachable_again` |
| 04:24:30 | 대량 다운로드 도구 종료 | marks.csv `abuse_stop` |
| 04:24:32 | web-1 → ops:4444 연결 시도 1회 (사고 시작) | marks.csv `probe_4444` |
| 04:25:57 | Prometheus UfwOutBlocks 첫 기록 (1분 단위) | logs.txt (Prometheus ALERTS) `alert:UfwOutBlocks` |
| 04:26:37 | 120초 뒤 ufw 알림 firing 확인 | marks.csv `probe_4444_alerted` |

- 키: 커밋 → 발견 1.9초, 발견 → 401 확인 4.2초 (leak 시각은 PC 시계)
- 대량 다운로드: 요청 200 100회, 429 1100회, 받은 바이트 1,000,000,000, 마지막 200은 첫 요청 24.7초 뒤, 첫 거절은 25.0초 뒤 (abuse.csv)
- web-1 nginx 공유 경로 응답 코드별 건수 (구간): {200: 49, 429: 551}
- web-2 nginx 공유 경로 응답 코드별 건수 (구간): {200: 51, 410: 1, 429: 549}
- ufw web-1: 나가는 연결 BLOCK 3줄 (logs.txt, 4444 SYN 재전송 포함)
- 4444 시도 결과: `exit=124` (124는 3초 제한에 걸림)
- 만든 링크의 만료: 2026-12-11T19:08:23.582519+00:00 (link.json, UTC)
- 계량·청구: 이번 달 다운로드 1,000,000,000바이트, 팀 상한 1000000000, 청구 50.0013 (예시 단가) (usage.json)
- 출발지 차단 규칙: 넣은 결과 기록 없음. ops에서 연결: 192.168.10.10 200 (exit 0), 192.168.10.11 200 (exit 0), 192.168.10.12 200 (exit 0) (source-block.txt)

참고: 같은 날 02:00에 시작한 첫 개선 후 실행(evidence/S4/20261205-020052-after)은 캡처 단계에서 약 2시간 멈춰 시험 계정 토큰(1시간)이 만료돼 중단하고 처음부터 다시 실행했다(ai-log 58). 출발지 차단은 개선 전과 같은 이유로 막히지 않았고, 규칙을 고쳐 아래 재확인 실행으로 따로 확인했다. 429는 팀 다운로드 상한(1 GB) 초과 응답이다(app/payuse/files.py, shares.py).

## 개선 후 출발지 차단 재확인

태그 v0.1.10, 기록 [evidence/S4/20261205-043628-after-source](../../evidence/S4/20261205-043628-after-source). 서버 시계와 PC의 차이 최대 952 ms.

| 시각 (KST) | 일 | 출처 |
|---|---|---|
| 04:36:54 | 출발지 차단 규칙 추가 | marks.csv `source_blocked` |
| 04:37:19 | ops에서 443 연결 실패 확인 | marks.csv `source_block_verified` |
| 04:37:25 | 출발지 차단 규칙 제거 | marks.csv `source_unblocked` |
| 04:37:26 | ops에서 VIP 다시 연결됨 | marks.csv `service_reachable_again` |

- 출발지 차단 규칙: web-1 → 192.168.10.10 Rule inserted; web-1 → 192.168.10.11 Rule inserted; web-2 → 192.168.10.10 Rule inserted; web-2 → 192.168.10.12 Rule inserted. ops에서 연결: 192.168.10.10 000 (exit 28), 192.168.10.11 000 (exit 28), 192.168.10.12 000 (exit 28) (source-block.txt)
