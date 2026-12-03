# S4 타임라인 (양식)

- 시각은 **KST**. 출처(`marks.csv`, gitleaks 출력 시각, Prometheus 알림, `logs.txt`, 사용자 메모)를 반드시 적는다. 기억으로 채우지 않는다.
- 서버 시간 확인 결과(`precheck.txt`의 최대 오차): ____ ms

## 개선 전 (태그: ______, 기록 폴더: evidence/S4/______)

| 시각 (KST) | 사건 | 본 것 | 한 일 | 누가 | 출처 |
|---|---|---|---|---|---|
| | 키 | | 더미 키 생성 (`key.create`) | 스크립트 | audit_log |
| | 키 | | 별도 저장소에 커밋 (사고 시작) | 스크립트 | marks.csv `key_commit` |
| | 키 | gitleaks 발견 ____건 | | 스크립트 | marks.csv `key_detected`, gitleaks.json |
| | 키 | 401 확인 | 키 폐기 | 스크립트 | marks.csv `key_revoked`, `key_blocked` |
| | 링크 | | 대량 다운로드 시작 (사고 시작) | 스크립트 | marks.csv `abuse_start` |
| | 링크 | LinkAbuse firing | | - | Prometheus |
| | 링크 | 410 확인 | 링크 폐기 | 사용자 확인, 스크립트 | marks.csv `link_revoked`, `link_blocked` |
| | 링크 | ops에서 443 실패 | 출발지 차단 규칙 추가 | 사용자 확인, 스크립트 | marks.csv `source_blocked` |
| | 링크 | | 출발지 차단 규칙 제거 | 스크립트 | marks.csv `source_unblocked` |
| | 통신 | | web-1 → ops:4444 시도 1회 (사고 시작) | 스크립트 | marks.csv `probe_4444` |
| | 통신 | `[UFW BLOCK]` ____건, 알림 [뜸/안 뜸] | | - | logs.txt, Prometheus |
| | 정리 | 전송 ____ GB, 청구 ____ | | 스크립트 | usage.json, bill.json |

## 개선 후 (태그: ______, 기록 폴더: evidence/S4/______)

위와 같은 표를 다시 채운다.
