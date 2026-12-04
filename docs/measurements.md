# 측정 결과

`python tests/measure/report.py`가 evidence의 원본에서 만든다. **손으로 고치지 않는다.** 시각은 한국 시간이다.

## T1. 목록 API 부하

목표: 150 RPS에서 p95 300 ms 이하. p95는 실패한 요청의 시간도 포함한다. CPU는 그 단계의 최대(1분 평균).

| 조건 | web | 회차 | 목표 RPS | 요청 | 실제 RPS | 실패 | 못 보냄 | p50 ms | p95 ms | p99 ms | 150 RPS 판정 | web-1 | web-2 | data-1 | data-2 | ops | 원본 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| baseline | 2 | 1 | 50 | 3001 | 50.0 | 0 | 0 | 12.4 | 14.2 | 15.3 | - | 12% | 9% | 12% | 6% | 14% | [20261202-205303-baseline-web2-run1](../evidence/T1/20261202-205303-baseline-web2-run1) |
| baseline | 2 | 1 | 100 | 6001 | 100.0 | 0 | 0 | 11.1 | 13.6 | 44.2 | - | 19% | 15% | 16% | 6% | 17% | [20261202-205303-baseline-web2-run1](../evidence/T1/20261202-205303-baseline-web2-run1) |
| baseline | 2 | 1 | 150 | 9001 | 150.0 | 0 | 0 | 9.0 | 11.0 | 14.8 | 달성 | 23% | 18% | 16% | 6% | 18% | [20261202-205303-baseline-web2-run1](../evidence/T1/20261202-205303-baseline-web2-run1) |
| baseline | 2 | 1 | 200 | 12001 | 200.1 | 0 | 0 | 8.5 | 10.2 | 14.6 | - | 26% | 20% | 23% | 6% | 18% | [20261202-205303-baseline-web2-run1](../evidence/T1/20261202-205303-baseline-web2-run1) |
| baseline | 2 | 1 | 250 | 15001 | 250.1 | 0 | 0 | 6.7 | 8.9 | 12.5 | - | 26% | 20% | 15% | 6% | 15% | [20261202-205303-baseline-web2-run1](../evidence/T1/20261202-205303-baseline-web2-run1) |
| baseline | 2 | 1 | 300 | 18001 | 300.1 | 0 | 0 | 6.7 | 9.3 | 12.3 | - | 28% | 25% | 21% | 6% | 13% | [20261202-205303-baseline-web2-run1](../evidence/T1/20261202-205303-baseline-web2-run1) |
| baseline | 2 | 2 | 50 | 3001 | 50.0 | 0 | 0 | 12.3 | 14.1 | 16.6 | - | 11% | 9% | 13% | 9% | 14% | [20261202-210320-baseline-web2-run2](../evidence/T1/20261202-210320-baseline-web2-run2) |
| baseline | 2 | 2 | 100 | 6001 | 100.0 | 0 | 0 | 11.3 | 13.5 | 15.6 | - | 18% | 15% | 17% | 9% | 16% | [20261202-210320-baseline-web2-run2](../evidence/T1/20261202-210320-baseline-web2-run2) |
| baseline | 2 | 2 | 150 | 9001 | 150.1 | 0 | 0 | 9.5 | 11.5 | 14.8 | 달성 | 22% | 20% | 20% | 6% | 16% | [20261202-210320-baseline-web2-run2](../evidence/T1/20261202-210320-baseline-web2-run2) |
| baseline | 2 | 2 | 200 | 12001 | 200.1 | 0 | 0 | 8.3 | 10.2 | 14.3 | - | 25% | 19% | 19% | 6% | 16% | [20261202-210320-baseline-web2-run2](../evidence/T1/20261202-210320-baseline-web2-run2) |
| baseline | 2 | 2 | 250 | 15001 | 250.2 | 0 | 0 | 7.2 | 9.3 | 14.4 | - | 28% | 23% | 20% | 6% | 15% | [20261202-210320-baseline-web2-run2](../evidence/T1/20261202-210320-baseline-web2-run2) |
| baseline | 2 | 2 | 300 | 18001 | 300.1 | 0 | 0 | 7.1 | 10.0 | 13.9 | - | 32% | 26% | 21% | 6% | 19% | [20261202-210320-baseline-web2-run2](../evidence/T1/20261202-210320-baseline-web2-run2) |
| baseline | 1 | 1 | 50 | 3001 | 50.0 | 0 | 0 | 11.5 | 13.2 | 14.6 | - | 17% | 2% | 12% | 6% | 12% | [20261202-211356-baseline-web1-run1](../evidence/T1/20261202-211356-baseline-web1-run1) |
| baseline | 1 | 1 | 100 | 6001 | 100.0 | 0 | 0 | 8.2 | 9.8 | 13.4 | - | 21% | 1% | 14% | 5% | 14% | [20261202-211356-baseline-web1-run1](../evidence/T1/20261202-211356-baseline-web1-run1) |
| baseline | 1 | 1 | 150 | 9001 | 150.0 | 0 | 0 | 7.8 | 10.0 | 13.5 | 달성 | 28% | 2% | 17% | 6% | 16% | [20261202-211356-baseline-web1-run1](../evidence/T1/20261202-211356-baseline-web1-run1) |
| baseline | 1 | 1 | 200 | 12001 | 200.1 | 0 | 0 | 8.2 | 10.6 | 16.8 | - | 36% | 2% | 18% | 5% | 16% | [20261202-211356-baseline-web1-run1](../evidence/T1/20261202-211356-baseline-web1-run1) |
| baseline | 1 | 1 | 250 | 15001 | 250.1 | 0 | 0 | 7.1 | 11.4 | 21.8 | - | 40% | 2% | 17% | 6% | 16% | [20261202-211356-baseline-web1-run1](../evidence/T1/20261202-211356-baseline-web1-run1) |
| baseline | 1 | 1 | 300 | 18001 | 300.1 | 0 | 0 | 5.9 | 11.9 | 24.2 | - | 39% | 1% | 19% | 5% | 16% | [20261202-211356-baseline-web1-run1](../evidence/T1/20261202-211356-baseline-web1-run1) |
| baseline | 1 | 2 | 50 | 3001 | 50.0 | 0 | 0 | 10.9 | 12.4 | 15.1 | - | 17% | 2% | 11% | 6% | 14% | [20261202-212359-baseline-web1-run2](../evidence/T1/20261202-212359-baseline-web1-run2) |
| baseline | 1 | 2 | 100 | 6001 | 100.0 | 0 | 0 | 8.0 | 10.3 | 12.8 | - | 19% | 2% | 15% | 6% | 15% | [20261202-212359-baseline-web1-run2](../evidence/T1/20261202-212359-baseline-web1-run2) |
| baseline | 1 | 2 | 150 | 9001 | 150.0 | 0 | 0 | 7.3 | 10.1 | 12.3 | 달성 | 26% | 2% | 16% | 5% | 15% | [20261202-212359-baseline-web1-run2](../evidence/T1/20261202-212359-baseline-web1-run2) |
| baseline | 1 | 2 | 200 | 12001 | 200.1 | 0 | 0 | 7.4 | 10.1 | 15.9 | - | 30% | 2% | 16% | 5% | 14% | [20261202-212359-baseline-web1-run2](../evidence/T1/20261202-212359-baseline-web1-run2) |
| baseline | 1 | 2 | 250 | 15001 | 250.1 | 0 | 0 | 7.2 | 9.4 | 16.7 | - | 40% | 2% | 13% | 4% | 14% | [20261202-212359-baseline-web1-run2](../evidence/T1/20261202-212359-baseline-web1-run2) |
| baseline | 1 | 2 | 300 | 18001 | 300.1 | 0 | 0 | 6.2 | 11.3 | 17.4 | - | 37% | 2% | 17% | 5% | 16% | [20261202-212359-baseline-web1-run2](../evidence/T1/20261202-212359-baseline-web1-run2) |

컨테이너별 평균 CPU(코어 수, 시험 전체 평균, 위 6개):

| 조건 | web | 회차 | VM | 프로세스 | 코어 | 원본 |
|---|---|---|---|---|---|---|
| baseline | 2 | 1 | web-1 | payuse-web-api-1 | 0.20 | [20261202-205303-baseline-web2-run1](../evidence/T1/20261202-205303-baseline-web2-run1) |
| baseline | 2 | 1 | web-2 | payuse-web-api-1 | 0.19 | [20261202-205303-baseline-web2-run1](../evidence/T1/20261202-205303-baseline-web2-run1) |
| baseline | 2 | 1 | data-1 | payuse-data-pg-1 | 0.10 | [20261202-205303-baseline-web2-run1](../evidence/T1/20261202-205303-baseline-web2-run1) |
| baseline | 2 | 1 | data-2 | payuse-data-pg-1 | 0.04 | [20261202-205303-baseline-web2-run1](../evidence/T1/20261202-205303-baseline-web2-run1) |
| baseline | 2 | 1 | web-1 | haproxy | 0.04 | [20261202-205303-baseline-web2-run1](../evidence/T1/20261202-205303-baseline-web2-run1) |
| baseline | 2 | 1 | web-2 | payuse-web-nginx-1 | 0.02 | [20261202-205303-baseline-web2-run1](../evidence/T1/20261202-205303-baseline-web2-run1) |
| baseline | 2 | 2 | web-1 | payuse-web-api-1 | 0.20 | [20261202-210320-baseline-web2-run2](../evidence/T1/20261202-210320-baseline-web2-run2) |
| baseline | 2 | 2 | web-2 | payuse-web-api-1 | 0.20 | [20261202-210320-baseline-web2-run2](../evidence/T1/20261202-210320-baseline-web2-run2) |
| baseline | 2 | 2 | data-1 | payuse-data-pg-1 | 0.10 | [20261202-210320-baseline-web2-run2](../evidence/T1/20261202-210320-baseline-web2-run2) |
| baseline | 2 | 2 | data-2 | payuse-data-pg-1 | 0.04 | [20261202-210320-baseline-web2-run2](../evidence/T1/20261202-210320-baseline-web2-run2) |
| baseline | 2 | 2 | web-1 | haproxy | 0.04 | [20261202-210320-baseline-web2-run2](../evidence/T1/20261202-210320-baseline-web2-run2) |
| baseline | 2 | 2 | web-2 | payuse-web-nginx-1 | 0.02 | [20261202-210320-baseline-web2-run2](../evidence/T1/20261202-210320-baseline-web2-run2) |
| baseline | 1 | 1 | web-1 | payuse-web-api-1 | 0.31 | [20261202-211356-baseline-web1-run1](../evidence/T1/20261202-211356-baseline-web1-run1) |
| baseline | 1 | 1 | data-1 | payuse-data-pg-1 | 0.09 | [20261202-211356-baseline-web1-run1](../evidence/T1/20261202-211356-baseline-web1-run1) |
| baseline | 1 | 1 | data-2 | payuse-data-pg-1 | 0.03 | [20261202-211356-baseline-web1-run1](../evidence/T1/20261202-211356-baseline-web1-run1) |
| baseline | 1 | 1 | web-1 | haproxy | 0.03 | [20261202-211356-baseline-web1-run1](../evidence/T1/20261202-211356-baseline-web1-run1) |
| baseline | 1 | 1 | web-1 | payuse-web-nginx-1 | 0.02 | [20261202-211356-baseline-web1-run1](../evidence/T1/20261202-211356-baseline-web1-run1) |
| baseline | 1 | 1 | web-2 | payuse-web-meter-1 | 0.01 | [20261202-211356-baseline-web1-run1](../evidence/T1/20261202-211356-baseline-web1-run1) |
| baseline | 1 | 2 | web-1 | payuse-web-api-1 | 0.30 | [20261202-212359-baseline-web1-run2](../evidence/T1/20261202-212359-baseline-web1-run2) |
| baseline | 1 | 2 | data-1 | payuse-data-pg-1 | 0.08 | [20261202-212359-baseline-web1-run2](../evidence/T1/20261202-212359-baseline-web1-run2) |
| baseline | 1 | 2 | data-2 | payuse-data-pg-1 | 0.03 | [20261202-212359-baseline-web1-run2](../evidence/T1/20261202-212359-baseline-web1-run2) |
| baseline | 1 | 2 | web-1 | haproxy | 0.03 | [20261202-212359-baseline-web1-run2](../evidence/T1/20261202-212359-baseline-web1-run2) |
| baseline | 1 | 2 | web-1 | payuse-web-nginx-1 | 0.02 | [20261202-212359-baseline-web1-run2](../evidence/T1/20261202-212359-baseline-web1-run2) |
| baseline | 1 | 2 | web-2 | payuse-web-meter-1 | 0.01 | [20261202-212359-baseline-web1-run2](../evidence/T1/20261202-212359-baseline-web1-run2) |

PC(VPN) 비교 (초당 5회, 새 연결, 한 번만 측정):

| 위치 | 요청 | 실패 | p50 ms | p95 ms | 원본 |
|---|---|---|---|---|---|
| ops | 600 | 0 | 18.4 | 21.8 | [20261202-214940-pc-compare](../evidence/T1/20261202-214940-pc-compare) |
| pc | 600 | 0 | 75.3 | 135.3 | [20261202-214940-pc-compare](../evidence/T1/20261202-214940-pc-compare) |

실행 조건:

| 원본 | 시작 | 끝 | 도구 커밋 | 배포 버전 | VIP | Primary | 시계 차이 최대(ms, PC 기준) |
|---|---|---|---|---|---|---|---|
| [20261202-205303-baseline-web2-run1](../evidence/T1/20261202-205303-baseline-web2-run1) | 2026-12-02T20:53:12+09:00 | 2026-12-02T21:01:30+09:00 | 9133680 | v0.1.6 9133680312c1f1e89e53c2fb225bc0031181df3a | web-1 | data-1 | 819 |
| [20261202-210320-baseline-web2-run2](../evidence/T1/20261202-210320-baseline-web2-run2) | 2026-12-02T21:03:32+09:00 | 2026-12-02T21:11:39+09:00 | 9133680 | v0.1.6 9133680312c1f1e89e53c2fb225bc0031181df3a | web-1 | data-1 | 942 |
| [20261202-211356-baseline-web1-run1](../evidence/T1/20261202-211356-baseline-web1-run1) | 2026-12-02T21:14:06+09:00 | 2026-12-02T21:22:09+09:00 | 9133680 | v0.1.6 9133680312c1f1e89e53c2fb225bc0031181df3a | web-1 | data-1 | 928 |
| [20261202-212359-baseline-web1-run2](../evidence/T1/20261202-212359-baseline-web1-run2) | 2026-12-02T21:24:11+09:00 | 2026-12-02T21:32:14+09:00 | 9133680 | v0.1.6 9133680312c1f1e89e53c2fb225bc0031181df3a | web-1 | data-1 | 1011 |
| [20261202-214940-pc-compare](../evidence/T1/20261202-214940-pc-compare) | 2026-12-02T21:49:50+09:00 | 2026-12-02T21:52:05+09:00 | e5ef2b2 | v0.1.6 9133680312c1f1e89e53c2fb225bc0031181df3a | web-1 | data-1 | 854 |

## T2. 10 MB 업로드

목표: 10 MB, 동시 20명, 200회에서 p95 3초 이하. 실패가 있으면 미달로 적는다.

| 조건 | 요청 | 실패 | p50 s | p95 s | 최대 s | 성공 처리량 MB/s | 판정 | CPU web-1 | web-2 | data-1 | data-2 | ops | 디스크 사용 시간 data-1 | data-2 | 원본 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| baseline | 200 | 25 | 3.31 | 6.52 | 7.64 | 50.5 | 미달 | 17% | 14% | 77% | 76% | 34% | 63% | 55% | [20261202-215314-baseline](../evidence/T2/20261202-215314-baseline) |
| after | 200 | 0 | 3.40 | 6.93 | 8.28 | 52.4 | 미달 | 18% | 16% | 83% | 80% | 38% | 70% | 62% | [20261202-232148-after](../evidence/T2/20261202-232148-after) |

컨테이너별 평균 CPU(코어 수, 준비와 삭제를 포함한 전체 평균, 위 6개):

| 조건 | VM | 프로세스 | 코어 | 원본 |
|---|---|---|---|---|
| baseline | web-1 | payuse-web-api-1 | 0.07 | [20261202-215314-baseline](../evidence/T2/20261202-215314-baseline) |
| baseline | data-1 | payuse-data-volume-1 | 0.06 | [20261202-215314-baseline](../evidence/T2/20261202-215314-baseline) |
| baseline | web-2 | payuse-web-api-1 | 0.06 | [20261202-215314-baseline](../evidence/T2/20261202-215314-baseline) |
| baseline | data-2 | payuse-data-volume-1 | 0.06 | [20261202-215314-baseline](../evidence/T2/20261202-215314-baseline) |
| baseline | data-1 | payuse-data-pg-1 | 0.05 | [20261202-215314-baseline](../evidence/T2/20261202-215314-baseline) |
| baseline | data-2 | payuse-data-pg-1 | 0.04 | [20261202-215314-baseline](../evidence/T2/20261202-215314-baseline) |

저장소 공간(volume 폴더, MB)과 회수율((올린 뒤 − 마지막) ÷ 늘어난 양):

| 조건 | VM | 올리기 전 | 올린 뒤 | 완전 삭제 뒤 | 다시 정리 뒤 | 회수율 | 원본 |
|---|---|---|---|---|---|---|---|
| baseline | data-1 | 1.1 | 1,751.2 | 1.2 | 1.2 | 100.0% | [20261202-215314-baseline](../evidence/T2/20261202-215314-baseline) |
| baseline | data-2 | 1.1 | 1,751.2 | 1.2 | 1.2 | 100.0% | [20261202-215314-baseline](../evidence/T2/20261202-215314-baseline) |
| after | data-1 | 1.1 | 2,001.2 | 1.1 | 1.1 | 100.0% | [20261202-232148-after](../evidence/T2/20261202-232148-after) |
| after | data-2 | 1.1 | 2,001.2 | 1.1 | 1.1 | 100.0% | [20261202-232148-after](../evidence/T2/20261202-232148-after) |

실행 조건:

| 원본 | 시작 | 끝 | 도구 커밋 | 배포 버전 | VIP | Primary | 시계 차이 최대(ms, PC 기준) |
|---|---|---|---|---|---|---|---|
| [20261202-215314-baseline](../evidence/T2/20261202-215314-baseline) | 2026-12-02T21:53:24+09:00 | 2026-12-02T21:55:45+09:00 | e5ef2b2 | v0.1.6 9133680312c1f1e89e53c2fb225bc0031181df3a | web-1 | data-1 | 842 |
| [20261202-232148-after](../evidence/T2/20261202-232148-after) | 2026-12-02T23:22:00+09:00 | 2026-12-02T23:24:20+09:00 | f0a69d1 | v0.1.7 f0a69d1b211630ccf6feab946e2db5cb5238fd71 | web-1 | data-1 | 1022 |

## T3. 공유 다운로드 캐시

| 조건 | 캐시 | 회차 | 요청 | 실패 | HIT 비율 | 캐시 상태 | 첫 바이트 p50 ms | p95 | 전체 p50 ms | p95 | 처리량 MB/s | CPU web-1 | web-2 | data-1 | data-2 | ops | 원본 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| baseline | 끔 | 1 | 300 | 0 | 0.0% | BYPASS 300 | 22.7 | 46.0 | 48.6 | 122.4 | 374.1 | 16% | 10% | 12% | 9% | 16% | [20261202-215711-baseline-cache-off-1](../evidence/T3/20261202-215711-baseline-cache-off-1) |
| baseline | 켬 | 1 | 300 | 0 | 99.3% | HIT 298 MISS 2 | 9.7 | 18.0 | 23.5 | 36.6 | 809.3 | 14% | 8% | 12% | 9% | 16% | [20261202-215847-baseline-cache-on-1](../evidence/T3/20261202-215847-baseline-cache-on-1) |
| baseline | 끔 | 2 | 300 | 0 | 0.0% | BYPASS 300 | 21.2 | 49.9 | 50.2 | 139.6 | 381.6 | 14% | 10% | 13% | 11% | 15% | [20261202-220023-baseline-cache-off-2](../evidence/T3/20261202-220023-baseline-cache-off-2) |
| baseline | 켬 | 2 | 300 | 0 | 99.3% | HIT 298 MISS 2 | 9.6 | 15.8 | 23.1 | 35.3 | 818.2 | 12% | 8% | 13% | 9% | 16% | [20261202-220200-baseline-cache-on-2](../evidence/T3/20261202-220200-baseline-cache-on-2) |

실행 조건:

| 원본 | 시작 | 끝 | 도구 커밋 | 배포 버전 | VIP | Primary | 시계 차이 최대(ms, PC 기준) |
|---|---|---|---|---|---|---|---|
| [20261202-215711-baseline-cache-off-1](../evidence/T3/20261202-215711-baseline-cache-off-1) | 2026-12-02T21:57:21+09:00 | 2026-12-02T21:57:36+09:00 | e5ef2b2 | v0.1.6 9133680312c1f1e89e53c2fb225bc0031181df3a | web-1 | data-1 | 801 |
| [20261202-215847-baseline-cache-on-1](../evidence/T3/20261202-215847-baseline-cache-on-1) | 2026-12-02T21:58:56+09:00 | 2026-12-02T21:59:11+09:00 | e5ef2b2 | v0.1.6 9133680312c1f1e89e53c2fb225bc0031181df3a | web-1 | data-1 | 805 |
| [20261202-220023-baseline-cache-off-2](../evidence/T3/20261202-220023-baseline-cache-off-2) | 2026-12-02T22:00:33+09:00 | 2026-12-02T22:00:48+09:00 | e5ef2b2 | v0.1.6 9133680312c1f1e89e53c2fb225bc0031181df3a | web-1 | data-1 | 833 |
| [20261202-220200-baseline-cache-on-2](../evidence/T3/20261202-220200-baseline-cache-on-2) | 2026-12-02T22:02:10+09:00 | 2026-12-02T22:02:25+09:00 | e5ef2b2 | v0.1.6 9133680312c1f1e89e53c2fb225bc0031181df3a | web-1 | data-1 | 899 |

## T4. VM 정지와 중단 시간

중단 시간 = 첫 실패를 보낸 시각부터 연속 성공 25회(5초)가 시작된 요청까지. 시각은 콘솔에서 정지를 누른 때(stop_pressed)를 0으로 한다.
PC와 VM의 시계 차이는 실행 조건 표에 있다. 목표: 로드밸런서·앱(ready, list, share) 10초 이하, DB 쓰기(link) 15분 이하.

| 정지한 VM | 측정 위치 | 요청 종류 | 요청 | 실패 | 중단 | 중단 시간 s | 원본 |
|---|---|---|---|---|---|---|---|
| web-1 | ops | ready | 1762 | 0 | 없음 | - | [20261202-233918-web-1](../evidence/T4/20261202-233918-web-1) |
| web-1 | ops | list | 1761 | 1 | 1번째: -1.5s부터 | 0.2 | [20261202-233918-web-1](../evidence/T4/20261202-233918-web-1) |
| web-1 | ops | list | 1761 | 1 | 2번째: +225.9s부터 | 0.2 | [20261202-233918-web-1](../evidence/T4/20261202-233918-web-1) |
| web-1 | ops | share | 1761 | 1 | 1번째: -1.5s부터 | 0.2 | [20261202-233918-web-1](../evidence/T4/20261202-233918-web-1) |
| web-1 | ops | link | 1761 | 0 | 없음 | - | [20261202-233918-web-1](../evidence/T4/20261202-233918-web-1) |
| web-1 | ops | upload | 1761 | 0 | 없음 | - | [20261202-233918-web-1](../evidence/T4/20261202-233918-web-1) |
| web-1 | PC | ready | 1 | 0 | 없음 | - | [20261202-233918-web-1](../evidence/T4/20261202-233918-web-1) |
| web-1 | ops | ready | 1676 | 0 | 없음 | - | [20261203-000124-web-1](../evidence/T4/20261203-000124-web-1) |
| web-1 | ops | list | 1676 | 0 | 없음 | - | [20261203-000124-web-1](../evidence/T4/20261203-000124-web-1) |
| web-1 | ops | share | 1676 | 0 | 없음 | - | [20261203-000124-web-1](../evidence/T4/20261203-000124-web-1) |
| web-1 | ops | link | 1676 | 0 | 없음 | - | [20261203-000124-web-1](../evidence/T4/20261203-000124-web-1) |
| web-1 | ops | upload | 1675 | 0 | 없음 | - | [20261203-000124-web-1](../evidence/T4/20261203-000124-web-1) |
| web-1 | PC | ready | 1733 | 0 | 없음 | - | [20261203-000124-web-1](../evidence/T4/20261203-000124-web-1) |
| data-2 | ops | ready | 1734 | 0 | 없음 | - | [20261203-001611-data-2](../evidence/T4/20261203-001611-data-2) |
| data-2 | ops | list | 1734 | 0 | 없음 | - | [20261203-001611-data-2](../evidence/T4/20261203-001611-data-2) |
| data-2 | ops | share | 1734 | 0 | 없음 | - | [20261203-001611-data-2](../evidence/T4/20261203-001611-data-2) |
| data-2 | ops | link | 1734 | 0 | 없음 | - | [20261203-001611-data-2](../evidence/T4/20261203-001611-data-2) |
| data-2 | ops | upload | 1734 | 796 | 1번째: -0.2s부터 | 159.4 | [20261203-001611-data-2](../evidence/T4/20261203-001611-data-2) |
| data-1 | ops | ready | 6790 | 0 | 없음 | - | [20261203-002552-data-1](../evidence/T4/20261203-002552-data-1) |
| data-1 | ops | list | 6790 | 0 | 없음 | - | [20261203-002552-data-1](../evidence/T4/20261203-002552-data-1) |
| data-1 | ops | share | 6790 | 0 | 없음 | - | [20261203-002552-data-1](../evidence/T4/20261203-002552-data-1) |
| data-1 | ops | link | 6790 | 185 | 1번째: -0.7s부터 | 37.4 | [20261203-002552-data-1](../evidence/T4/20261203-002552-data-1) |
| data-1 | ops | upload | 6790 | 4103 | 1번째: -0.9s부터 | 820.6 | [20261203-002552-data-1](../evidence/T4/20261203-002552-data-1) |

| 정지한 VM | 진행 | 원본 |
|---|---|---|
| web-1 | stop_pressed +0.0s → stopped_seen +40.3s → start_pressed +198.7s → running_seen +209.7s → recovered +214.1s | [20261202-233918-web-1](../evidence/T4/20261202-233918-web-1) |
| web-1 | stop_pressed +0.0s → stopped_seen +84.6s → start_pressed +204.7s → running_seen +212.4s → recovered +216.1s | [20261203-000124-web-1](../evidence/T4/20261203-000124-web-1) |
| data-2 | stop_pressed +0.0s → stopped_seen +56.6s → start_pressed +130.9s → running_seen +144.3s → recovered +170.5s | [20261203-001611-data-2](../evidence/T4/20261203-001611-data-2) |
| data-1 | stop_pressed +0.0s → stopped_seen +15.7s → promote_start +32.2s → promoted +34.7s → db_write_ok +46.9s → start_pressed +572.4s → running_seen +805.4s → resumed +2212.6s → resumed +2231.9s → rejoined +2311.6s | [20261203-002552-data-1](../evidence/T4/20261203-002552-data-1) |

실행 조건:

| 원본 | 시작 | 끝 | 도구 커밋 | 배포 버전 | VIP | Primary | 시계 차이 최대(ms, PC 기준) |
|---|---|---|---|---|---|---|---|
| [20261202-233918-web-1](../evidence/T4/20261202-233918-web-1) | 2026-12-02T23:39:30+09:00 | 2026-12-02T23:45:36+09:00 | 7bef7ea | v0.1.7 f0a69d1b211630ccf6feab946e2db5cb5238fd71 | web-1 | data-1 | 880 |
| [20261203-000124-web-1](../evidence/T4/20261203-000124-web-1) | 2026-12-03T00:01:38+09:00 | 2026-12-03T00:07:36+09:00 | 9b95c64 | v0.1.7 f0a69d1b211630ccf6feab946e2db5cb5238fd71 | web-1 | data-1 | 984 |
| [20261203-001611-data-2](../evidence/T4/20261203-001611-data-2) | 2026-12-03T00:16:23+09:00 | 2026-12-03T00:22:23+09:00 | 9b95c64 | v0.1.7 f0a69d1b211630ccf6feab946e2db5cb5238fd71 | web-1 | data-1 | 709 |
| [20261203-002552-data-1](../evidence/T4/20261203-002552-data-1) | 2026-12-03T00:25:52+09:00 | 2026-12-03T01:08:08+09:00 | d3e01b4 | v0.1.7 f0a69d1b211630ccf6feab946e2db5cb5238fd71 | web-1 | data-1 | 495 |

## T5. 시점 복구

목표: RPO 300초, RTO 900초 이하. 준비된 스크립트로 실행한 값이라 사람이 원인을 찾는 시간은 들어 있지 않다.

| 원본 | 훼손 시각 | 되살린 행 | RPO 초 | RTO 초 |
|---|---|---|---|---|
| [20261203-032404-pitr](../evidence/T5/20261203-032404-pitr) | 2026-12-02T18:25:45.372236+00:00 | 1036 | 0.26 (달성) | 16.736 (달성) |

실행 조건:

| 원본 | 시작 | 끝 | 도구 커밋 | 배포 버전 | VIP | Primary | 시계 차이 최대(ms, PC 기준) |
|---|---|---|---|---|---|---|---|
| [20261203-032404-pitr](../evidence/T5/20261203-032404-pitr) | 2026-12-03T03:24:14+09:00 | 2026-12-03T03:26:56+09:00 | 160816f | v0.1.7 f0a69d1b211630ccf6feab946e2db5cb5238fd71 | web-1 | data-2 | 790 |

## T6. 24시간 SLO

기록이 없는 요청도 실패로 센다. 24시간 결과이며 월 가용성이 아니다.

| 원본 | 예정 | 실제 | 기록 없음 | 실패 | 성공률(예정 기준) | 기간 | 99.9% 판정 |
|---|---|---|---|---|---|---|---|
| [20261203-033207-slo](../evidence/T6/20261203-033207-slo) | 432000 | 432001 | -1 | 2 | 99.9998% | 24.00시간 | 달성 |

| 종류 | 요청 | 실패 | p50 ms | p95 ms |
|---|---|---|---|---|
| list | 207361 | 1 | 24.9 | 30.2 |
| share | 207360 | 0 | 13.9 | 18.1 |
| upload | 17280 | 1 | 47.6 | 57.0 |

실패 이유: 503 1, 502 1

참고: 첫 시도는 2026-12-03 03:32에 시작했으나 15:50~15:57 ops의 자동 업데이트(needrestart)가 측정 작업을 재시작해 앞 약 12시간 기록이 지워졌다(ai-log 53). 서비스 장애는 아니다. 위 표는 재시작된 측정(2026-12-03 15:57:22 ~ 12-04 15:57:22)의 온전한 24시간이다. 실행 조건 표의 시작 시각은 첫 시도 기준이다. 남은 시간 동안 ops의 apt-daily 타이머를 임시로 멈췄다(사용자 실행). 실패 2건은 12-03 16:07(upload 503)과 16:16(list 502)이며 원인은 확인하지 않았다. "실제"가 예정보다 1 많은 것은 probe의 끝 시각 비교(begin + seq/rps - begin >= seconds)에서 소수점 오차로 마지막 요청(seq 432000)을 하나 더 보냈기 때문이다(seq 0~432000, 중복 없음). 성공률 계산에는 예정 432,000회를 분모로 쓴다.

실행 조건:

| 원본 | 시작 | 끝 | 도구 커밋 | 배포 버전 | VIP | Primary | 시계 차이 최대(ms, PC 기준) |
|---|---|---|---|---|---|---|---|
| [20261203-033207-slo](../evidence/T6/20261203-033207-slo) | 2026-12-03T03:32:16+09:00 | 2026-12-04T20:15:33+09:00 | 4a045be | v0.1.7 f0a69d1b211630ccf6feab946e2db5cb5238fd71 | web-1 | data-2 | 343 |

## T7. 청구 정확도

목표: 오차 1% 이하(끝까지 받은 다운로드). 본문 바이트만 비교한다. 중간에 끊으면 서버가 이미 보낸 양과 받은 양이 다르다.

| 경우 | 받은 바이트 | 청구 바이트 | 청구 GB | 오차 | 판정 | 원본 |
|---|---|---|---|---|---|---|
| 끝까지 받음 | 244,222,000 | 244,222,000 | 0.244222 | 0.0% | 달성 | [20261202-204652-bytes](../evidence/T7/20261202-204652-bytes) |
| 중간에 끊음(참고) | 10,485,760 | 69,297,020 | 0.069297 | 560.867882% | - | [20261202-204652-bytes](../evidence/T7/20261202-204652-bytes) |

실행 조건:

| 원본 | 시작 | 끝 | 도구 커밋 | 배포 버전 | VIP | Primary | 시계 차이 최대(ms, PC 기준) |
|---|---|---|---|---|---|---|---|
| [20261202-204652-bytes](../evidence/T7/20261202-204652-bytes) | 2026-12-02T20:47:01+09:00 | 2026-12-02T20:52:00+09:00 | 9133680 | v0.1.6 9133680312c1f1e89e53c2fb225bc0031181df3a | web-1 | data-1 | 760 |

## T8. 자원 사용량

| 구간 | 조건 | VM | CPU 평균/최대 | steal 평균/최대 | 메모리 평균/최대 | 디스크 평균/최대 | 받음 최대 MB/s | 보냄 최대 MB/s | 디스크 쓰기 최대 MB/s | 원본 |
|---|---|---|---|---|---|---|---|---|---|---|
| 평시 |  | web-1 | 3 / 4% | 0 / 0% | 15 / 15% | 16 / 16% | 0.0 | 0.0 | 0.1 | [20261202-203532-idle](../evidence/T8/20261202-203532-idle) |
| 평시 |  | web-2 | 3 / 4% | 0 / 0% | 15 / 16% | 16 / 16% | 0.0 | 0.0 | 0.1 | [20261202-203532-idle](../evidence/T8/20261202-203532-idle) |
| 평시 |  | data-1 | 7 / 14% | 0 / 0% | 28 / 29% | 23 / 23% | 0.0 | 0.0 | 0.1 | [20261202-203532-idle](../evidence/T8/20261202-203532-idle) |
| 평시 |  | data-2 | 6 / 9% | 0 / 0% | 27 / 27% | 22 / 22% | 0.0 | 0.0 | 0.1 | [20261202-203532-idle](../evidence/T8/20261202-203532-idle) |
| 평시 |  | ops | 5 / 14% | 0 / 0% | 40 / 41% | 35 / 35% | 0.0 | 0.0 | 0.1 | [20261202-203532-idle](../evidence/T8/20261202-203532-idle) |
| T1 | baseline | web-1 | 15 / 28% | 0 / 0% | 15 / 16% | 16 / 16% | 3.1 | 3.2 | 0.6 | [20261202-205303-baseline-web2-run1](../evidence/T1/20261202-205303-baseline-web2-run1) |
| T1 | baseline | web-2 | 12 / 25% | 0 / 0% | 15 / 16% | 16 / 16% | 1.5 | 1.6 | 0.1 | [20261202-205303-baseline-web2-run1](../evidence/T1/20261202-205303-baseline-web2-run1) |
| T1 | baseline | data-1 | 13 / 23% | 0 / 0% | 29 / 31% | 23 / 23% | 0.2 | 2.9 | 0.1 | [20261202-205303-baseline-web2-run1](../evidence/T1/20261202-205303-baseline-web2-run1) |
| T1 | baseline | data-2 | 6 / 12% | 0 / 0% | 27 / 29% | 22 / 22% | 0.0 | 0.0 | 0.1 | [20261202-205303-baseline-web2-run1](../evidence/T1/20261202-205303-baseline-web2-run1) |
| T1 | baseline | ops | 14 / 26% | 0 / 0% | 44 / 45% | 36 / 36% | 3.1 | 0.1 | 2.8 | [20261202-205303-baseline-web2-run1](../evidence/T1/20261202-205303-baseline-web2-run1) |
| T1 | baseline | web-1 | 16 / 32% | 0 / 0% | 15 / 16% | 16 / 16% | 3.1 | 3.2 | 0.8 | [20261202-210320-baseline-web2-run2](../evidence/T1/20261202-210320-baseline-web2-run2) |
| T1 | baseline | web-2 | 13 / 26% | 0 / 0% | 16 / 16% | 16 / 16% | 1.5 | 1.6 | 0.5 | [20261202-210320-baseline-web2-run2](../evidence/T1/20261202-210320-baseline-web2-run2) |
| T1 | baseline | data-1 | 14 / 21% | 0 / 0% | 29 / 30% | 23 / 23% | 0.2 | 2.9 | 0.1 | [20261202-210320-baseline-web2-run2](../evidence/T1/20261202-210320-baseline-web2-run2) |
| T1 | baseline | data-2 | 7 / 10% | 0 / 0% | 27 / 28% | 22 / 22% | 0.0 | 0.0 | 0.1 | [20261202-210320-baseline-web2-run2](../evidence/T1/20261202-210320-baseline-web2-run2) |
| T1 | baseline | ops | 14 / 19% | 0 / 0% | 43 / 45% | 36 / 36% | 3.1 | 0.1 | 0.2 | [20261202-210320-baseline-web2-run2](../evidence/T1/20261202-210320-baseline-web2-run2) |
| T1 | baseline | web-1 | 20 / 40% | 0 / 0% | 15 / 16% | 16 / 17% | 3.0 | 3.3 | 1.1 | [20261202-211356-baseline-web1-run1](../evidence/T1/20261202-211356-baseline-web1-run1) |
| T1 | baseline | web-2 | 2 / 5% | 0 / 0% | 14 / 16% | 16 / 16% | 0.0 | 0.0 | 0.1 | [20261202-211356-baseline-web1-run1](../evidence/T1/20261202-211356-baseline-web1-run1) |
| T1 | baseline | data-1 | 13 / 19% | 0 / 0% | 29 / 30% | 23 / 23% | 0.2 | 2.9 | 0.1 | [20261202-211356-baseline-web1-run1](../evidence/T1/20261202-211356-baseline-web1-run1) |
| T1 | baseline | data-2 | 6 / 10% | 0 / 0% | 27 / 28% | 22 / 22% | 0.0 | 0.0 | 0.1 | [20261202-211356-baseline-web1-run1](../evidence/T1/20261202-211356-baseline-web1-run1) |
| T1 | baseline | ops | 13 / 16% | 0 / 0% | 43 / 45% | 36 / 36% | 3.1 | 0.1 | 0.2 | [20261202-211356-baseline-web1-run1](../evidence/T1/20261202-211356-baseline-web1-run1) |
| T1 | baseline | web-1 | 19 / 40% | 0 / 0% | 15 / 16% | 17 / 17% | 3.0 | 3.3 | 0.6 | [20261202-212359-baseline-web1-run2](../evidence/T1/20261202-212359-baseline-web1-run2) |
| T1 | baseline | web-2 | 2 / 3% | 0 / 0% | 14 / 14% | 16 / 16% | 0.0 | 0.0 | 0.1 | [20261202-212359-baseline-web1-run2](../evidence/T1/20261202-212359-baseline-web1-run2) |
| T1 | baseline | data-1 | 12 / 17% | 0 / 0% | 30 / 30% | 23 / 23% | 0.2 | 2.9 | 0.1 | [20261202-212359-baseline-web1-run2](../evidence/T1/20261202-212359-baseline-web1-run2) |
| T1 | baseline | data-2 | 6 / 10% | 0 / 0% | 27 / 28% | 22 / 22% | 0.0 | 0.0 | 0.1 | [20261202-212359-baseline-web1-run2](../evidence/T1/20261202-212359-baseline-web1-run2) |
| T1 | baseline | ops | 13 / 19% | 0 / 0% | 43 / 45% | 36 / 36% | 3.1 | 0.1 | 0.2 | [20261202-212359-baseline-web1-run2](../evidence/T1/20261202-212359-baseline-web1-run2) |
| T1 |  | web-1 | 6 / 9% | 0 / 0% | 15 / 16% | 17 / 17% | 0.1 | 0.1 | 0.1 | [20261202-214940-pc-compare](../evidence/T1/20261202-214940-pc-compare) |
| T1 |  | web-2 | 4 / 6% | 0 / 0% | 15 / 16% | 16 / 16% | 0.1 | 0.1 | 0.1 | [20261202-214940-pc-compare](../evidence/T1/20261202-214940-pc-compare) |
| T1 |  | data-1 | 10 / 17% | 0 / 0% | 30 / 31% | 23 / 23% | 0.1 | 0.1 | 0.4 | [20261202-214940-pc-compare](../evidence/T1/20261202-214940-pc-compare) |
| T1 |  | data-2 | 7 / 12% | 0 / 0% | 28 / 28% | 22 / 22% | 0.0 | 0.0 | 0.1 | [20261202-214940-pc-compare](../evidence/T1/20261202-214940-pc-compare) |
| T1 |  | ops | 8 / 18% | 0 / 0% | 41 / 41% | 36 / 36% | 0.1 | 0.0 | 0.3 | [20261202-214940-pc-compare](../evidence/T1/20261202-214940-pc-compare) |
| T2 | baseline | web-1 | 7 / 17% | 0 / 0% | 15 / 16% | 17 / 17% | 63.1 | 41.3 | 0.1 | [20261202-215314-baseline](../evidence/T2/20261202-215314-baseline) |
| T2 | baseline | web-2 | 5 / 14% | 0 / 0% | 15 / 17% | 16 / 16% | 37.9 | 19.2 | 0.1 | [20261202-215314-baseline](../evidence/T2/20261202-215314-baseline) |
| T2 | baseline | data-1 | 23 / 77% | 0 / 0% | 46 / 55% | 25 / 32% | 38.8 | 50.1 | 37.2 | [20261202-215314-baseline](../evidence/T2/20261202-215314-baseline) |
| T2 | baseline | data-2 | 23 / 76% | 0 / 0% | 34 / 51% | 23 / 31% | 38.7 | 23.5 | 37.0 | [20261202-215314-baseline](../evidence/T2/20261202-215314-baseline) |
| T2 | baseline | ops | 16 / 34% | 0 / 0% | 41 / 49% | 36 / 36% | 0.1 | 43.1 | 0.4 | [20261202-215314-baseline](../evidence/T2/20261202-215314-baseline) |
| T2 | after | web-1 | 7 / 18% | 0 / 0% | 16 / 16% | 16 / 16% | 59.2 | 36.5 | 0.1 | [20261202-232148-after](../evidence/T2/20261202-232148-after) |
| T2 | after | web-2 | 6 / 16% | 0 / 0% | 15 / 16% | 16 / 16% | 45.2 | 22.8 | 0.1 | [20261202-232148-after](../evidence/T2/20261202-232148-after) |
| T2 | after | data-1 | 25 / 83% | 0 / 0% | 35 / 53% | 25 / 33% | 40.6 | 26.6 | 44.4 | [20261202-232148-after](../evidence/T2/20261202-232148-after) |
| T2 | after | data-2 | 23 / 80% | 0 / 0% | 31 / 50% | 23 / 32% | 44.6 | 52.8 | 43.9 | [20261202-232148-after](../evidence/T2/20261202-232148-after) |
| T2 | after | ops | 15 / 38% | 0 / 0% | 40 / 41% | 35 / 35% | 0.1 | 43.5 | 0.3 | [20261202-232148-after](../evidence/T2/20261202-232148-after) |

실행 조건:

| 원본 | 시작 | 끝 | 도구 커밋 | 배포 버전 | VIP | Primary | 시계 차이 최대(ms, PC 기준) |
|---|---|---|---|---|---|---|---|
| [20261202-203532-idle](../evidence/T8/20261202-203532-idle) | 2026-12-02T20:35:44+09:00 | 2026-12-02T20:45:46+09:00 | 9133680 | v0.1.6 9133680312c1f1e89e53c2fb225bc0031181df3a | web-1 | data-1 | 931 |
