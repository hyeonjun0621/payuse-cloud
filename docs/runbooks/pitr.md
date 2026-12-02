# 시점 복구 (PITR)

운영 DB를 되돌리지 않고, ops에 **별도 인스턴스**를 만들어 필요한 행만 되살린다. 네트워크가 없는 컨테이너라 운영에 영향을 주지 않는다.

```bash
. tests/cloud/env.sh
P=data-1   # 승격했다면 data-2
```

## 시험 절차

시각은 초까지 적는다.

| 순서 | 할 일 | 시각 |
|---|---|---|
| 1 | basebackup | |
| 2 | 기준 행 입력과 시각 기록 | |
| 3 | 테이블 훼손 | |
| 4 | 별도 인스턴스로 복구 | |
| 5 | 운영에 되살리고 쓰기 확인 | |

**1. basebackup**

```bash
vm ops 'sudo bash /opt/payuse/src/deploy/dc.sh run --rm -T base'
BASE="$(vm ops 'sudo docker exec payuse-ops-wal-1 sh -c "ls /backup/base | tail -n1"')"; echo "$BASE"
```

실제 장애에서는 **훼손 시각보다 먼저 시작한 백업**을 고른다. 매일 03:00 백업이 훼손 뒤에 생겼으면 그 백업에는 이미 훼손이 들어 있다(2026-12-03 T5에서 겪음). 이름이 UTC 시작 시각(`YYYYMMDDTHHMMSSZ`)이므로 목표 시각보다 이른 것 중 가장 늦은 것을 쓴다.

**2. 기준 행**

```bash
pgq $P "insert into rates values (now(), 111, 55)"
TARGET="$(pgq $P 'select clock_timestamp()')"; echo "$TARGET"
```

**3. 훼손.** 단가 표를 지운다. 되돌리기는 4~5번이다. **시험 데이터만 있을 때 실행한다.**

```bash
sleep 5; date; pgq $P 'drop table rates'
sleep 10
```

**4. 별도 인스턴스로 복구**

```bash
vm ops "cd /opt/payuse/src/deploy && sudo BASE='$BASE' TARGET='$TARGET' bash dc.sh run -d --name payuse-pitr pitr"
sleep 20; vm ops 'sudo docker logs --tail 5 payuse-pitr; sudo docker exec -u postgres payuse-pitr psql -d payuse -Atc "select pg_get_wal_replay_pause_state()" -c "select count(*) from rates"'
```

`paused`와 행 수가 나와야 한다. `recovery ended before configured recovery target was reached`면 목표 시각까지의 WAL이 없는 것이다.

훼손(예: `DROP TABLE`) 직전 시각으로 멈추면 복구가 그 트랜잭션의 커밋 직전에서 멈춰, 다시 실행된 배타 잠금 때문에 표 조회가 끝나지 않는다(2026-12-02 T5에서 확인). 이때는 **복구용 인스턴스만** 승격해 커밋되지 않은 훼손을 되돌린다(2026-12-03 진단에서 확인: 승격 뒤 바로 1,025행을 읽음, `evidence/T5/20261203-013657-pitr-stopped/diag-open.txt`). 훼손보다 조금 이른 시각(DROP의 잠금보다 앞)으로 멈추는 방법도 된다(같은 날 REPAIR에서 1,024행). 네트워크가 없는 인스턴스라 운영 DB와 백업에는 영향이 없다.

```bash
vm ops 'sudo docker exec -u postgres payuse-pitr psql -d payuse -Atc "select pg_wal_replay_resume()"'; sleep 5
vm ops 'sudo docker exec -u postgres payuse-pitr psql -d payuse -Atc "select pg_is_in_recovery()"'   # f 가 나와야 함
```

**5. 되살리기**

```bash
vm ops 'sudo docker exec -u postgres payuse-pitr pg_dump -d payuse -t rates' | vm $P 'sudo docker exec -i -u postgres payuse-data-pg-1 psql -d payuse -q -v ON_ERROR_STOP=1 --single-transaction'
pgq $P 'select count(*) from rates'; date
python tests/cloud/smoke.py "$PUB" write; date
```

**RPO** = 마지막으로 복구된 쓰기와 훼손 시각의 차이, **RTO** = 훼손 시각부터 쓰기 성공까지.

**정리**

```bash
vm ops 'sudo docker rm -f payuse-pitr'
```

## 한계

- 파일 내용은 복구하지 않는다(휴지통 30일로만 되돌림).
- 보관한 basebackup 3개, WAL 3 GB 안의 시점만 된다. `/backup/status/wal_pruned`가 있으면 그 앞 시점은 안 된다.
- 백업이 같은 클라우드 안에 있다.
