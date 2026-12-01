# SeaweedFS 복제 복구

data VM 한 대가 멈추면 **읽기는 되고 새 업로드는 503**이다. 복제본은 자동으로 복구되지 않는다.

```bash
. tests/cloud/env.sh
weed() { printf '%s\n' "$@" | vm ops 'sudo docker exec -i payuse-ops-master-1 weed shell -master=192.168.10.21:9333,192.168.10.22:9333,192.168.10.31:9333'; }
```

## 1. 상태 확인

```bash
vm ops 'curl -s http://192.168.10.31:9333/cluster/status'
weed volume.list
weed lock "volume.fix.replication" unlock
```

마지막 명령은 **바꾸지 않고** 부족한 복제본만 보여 준다. master가 과반(3대 중 2대) 살아 있어야 한다.

## 2. 같은 VM이 다시 켜진 경우

디스크가 남아 있으면 대개 그대로 2개가 된다. 업로드가 되는지 확인하고 1번을 다시 실행한다.

```bash
python tests/cloud/smoke.py "$PUB" write
```

## 3. VM을 새로 만든 경우

빈 volume 서버가 등록된 것을 확인한 뒤 복구한다.

- 목적: 남은 복제본을 새 서버로 복사한다. 원본은 지우지 않는다.
- 영향: 복사하는 동안 디스크와 네트워크를 쓴다.

```bash
date; weed lock "volume.fix.replication -apply" unlock; date
bash tests/cloud/health.sh | grep -E 'volume|copies'
```

모든 volume이 `copies=2`가 될 때까지 다시 실행한다. 걸린 시간을 기록한다.

## 4. 양쪽 내용이 다른지 확인

```bash
weed lock "volume.check.disk" unlock
```

`-apply`를 붙이기 전에는 바꾸지 않는다. 차이가 나오면 결과를 먼저 기록하고 판단한다.
