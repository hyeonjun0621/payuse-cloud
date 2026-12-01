# DB 승격과 data-1 복귀

자동 승격은 하지 않는다. 사람이 원인을 확인하고 실행한다. 모든 명령은 Git Bash에서 `project/` 기준이다.

```bash
. tests/cloud/env.sh
```

## 왜 격리가 먼저인가

두 서버가 동시에 Primary가 되면 서로 다른 데이터가 쌓이고 합칠 수 없다.

| 상황 | 막는 방법 |
|---|---|
| 옛 Primary가 다시 켜졌고 **새 Primary와 통신됨** | 시작 스크립트가 상대를 확인하고 시작하지 않음 (`fenced`) |
| 옛 Primary가 켜져 있는데 **서로 통신이 안 됨** | 구별할 수 없음. **사람이 VM을 정지**해야 함 |

## 1. 장애 확인

```bash
pgq data-1 'select 1'
pgq data-2 "select pg_is_in_recovery(), pg_last_wal_replay_lsn(), pg_last_xact_replay_timestamp()"
```

data-1이 응답하면 승격하지 않는다. data-2의 마지막 재생 시각을 적는다(이 뒤의 쓰기는 유실될 수 있다).

## 2. data-1 격리

콘솔에서 `data-1` **Stop**을 누르고 상태가 **Stopped**인지 확인한다. 정지되지 않으면 강제 정지한다. 확인하기 전에는 3번으로 가지 않는다.

- 되돌리기: 승격 전이면 Start만 누르면 된다. 승격 후에는 5번을 따른다.

## 3. data-2 승격

```bash
date; vm data-2 'sudo docker exec -u postgres payuse-data-pg-1 /usr/lib/postgresql/16/bin/pg_ctl promote -D /var/lib/postgresql/data/main'
pgq data-2 'select pg_is_in_recovery()'
python tests/cloud/smoke.py "$PUB" write
```

| 결과 | 뜻 |
|---|---|
| `f` | 승격됨 |
| `write 503` | DB 쓰기는 되지만 파일 복제본이 하나뿐이라 업로드는 실패 (예상 동작) |
| `write register 503` | 아직 DB에 쓸 수 없음. 10초 뒤 다시 확인 |
| `write 201` | 모두 됨 (두 volume이 살아 있을 때) |

## 4. WAL 보관 이어가기 [A9]

ops의 수신기는 새 Primary를 스스로 찾아 슬롯을 만든다. 확인하고 basebackup을 새로 받는다.

```bash
pgq data-2 "select application_name, state from pg_stat_replication"
vm ops 'sudo docker exec payuse-ops-wal-1 ls /backup/status; sudo bash /opt/payuse/src/deploy/dc.sh run --rm -T base'
```

- `pg_receivewal streaming`이 나와야 한다. 끊긴 구간(data-1의 마지막 수신부터 재연결까지)을 기록한다.
- `wal_gap` 파일이 있으면 이어 받을 수 없는 상태다. 아래로 새로 시작한다. **이전 백업은 그 시점 뒤로 복구할 수 없다.**

```bash
vm ops 'cd /opt/payuse/src/deploy && sudo bash dc.sh stop wal && sudo bash dc.sh run --rm -T --entrypoint bash wal -c "mv /backup/wal /backup/wal.gap.\$(date -u +%Y%m%dT%H%M%SZ); rm -f /backup/status/wal_gap" && sudo bash dc.sh up -d wal && sleep 10 && sudo bash dc.sh run --rm -T base'
```

## 5. data-1을 새 Standby로 복귀

**data-2가 켜져 있고 Primary인 것을 먼저 확인한다.** data-2가 꺼진 채 빈 data-1을 켜면 새 데이터베이스를 만들 수 있다.

```bash
pgq data-2 'select pg_is_in_recovery()'
```

`f`일 때만 콘솔에서 data-1을 Start한다. 켜지면 `fenced`가 나와야 한다.

```bash
vm data-1 'sudo docker exec payuse-data-pg-1 cat /var/lib/postgresql/data/status'
```

옛 데이터를 지우지 않고 이름만 바꾼 뒤 다시 시작한다. 스스로 data-2를 복제한다.

```bash
vm data-1 'cd /opt/payuse/src/deploy && sudo bash dc.sh stop pg && sudo bash dc.sh run --rm -T --no-deps --entrypoint bash pg -c "mv /var/lib/postgresql/data/main /var/lib/postgresql/data/old-primary" && sudo bash dc.sh up -d pg'
pgq data-1 'select pg_is_in_recovery()'
pgq data-2 "select application_name, state from pg_stat_replication"
```

`t`와 `streaming`을 확인한다. 하루 이상 문제가 없으면 옛 데이터를 지운다(되돌릴 수 없음, 유실된 쓰기를 확인할 마지막 자료).

```bash
vm data-1 'sudo docker exec payuse-data-pg-1 rm -rf /var/lib/postgresql/data/old-primary'
```

## data-1 VM을 다시 만든 경우

디스크가 비어 있으므로 `fenced`가 아니라 바로 복제를 시작한다. 5번의 첫 확인만 하면 된다. 파일 복제는 [storage-repair.md](storage-repair.md)를 이어서 한다.

## 상태 파일 (`/var/lib/postgresql/data/status`)

| 값 | 뜻 | 할 일 |
|---|---|---|
| `primary`, `standby` | 정상 시작 | 없음 |
| `waiting-peer-*` | Standby가 Primary를 기다리거나 상대 확인이 안 됨 | 상대 서버 확인 |
| `fenced` | 상대가 이미 Primary | 5번 |
| `refused-peer-has-data` | 나는 비어 있고 상대는 Standby뿐 | 상대를 승격할지 판단. 여기서 초기화하지 않음 |
| `refused` | 데이터 폴더가 손상됨 | 폴더를 확인하고 이름을 바꾼 뒤 다시 시작 |
