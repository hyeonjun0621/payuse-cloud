#!/usr/bin/env bash
# VM 한 대의 상태를 글자로 낸다. 시크릿과 공용 IP는 내지 않는다. 시험 앞뒤로 재서 차이를 본다.
set -uo pipefail
echo "node $(. /etc/payuse/node.env; echo "$NODE") role $(cat /etc/payuse/role)"
echo "epoch $(date +%s.%N)"
echo "version $(cat /var/lib/payuse/version 2>/dev/null)"
echo "kernel $(uname -r)"
echo "cpu $(nproc) mem_kb $(awk '/MemTotal/{print $2}' /proc/meminfo)"
echo "ntp $(timedatectl show -p NTPSynchronized --value 2>/dev/null)"
echo "disk $(df -B1 --output=used,avail,pcent / | tail -n1)"
echo "uptime $(uptime -s)"
awk 'NR>2 && $1!~/^(lo|docker|br-|veth)/{gsub(":","",$1); print "net",$1,"rx",$2,"tx",$10}' /proc/net/dev
awk '$3~/^(vd|sd)[a-z]$/{print "diskio",$3,"read",$6*512,"write",$10*512,"busy_ms",$13}' /proc/diskstats
for c in $(sudo docker ps -q --no-trunc); do
  f="/sys/fs/cgroup/system.slice/docker-$c.scope/cpu.stat"
  echo "container $(sudo docker inspect -f '{{.Name}} image {{.Config.Image}} started {{.State.StartedAt}}' "$c" | sed 's|^/||') cpu_usec $(awk '/^usage_usec/{print $2}' "$f" 2>/dev/null)"
done
for s in haproxy keepalived; do
  f="/sys/fs/cgroup/system.slice/$s.service/cpu.stat"
  if [ -r "$f" ]; then echo "service $s cpu_usec $(awk '/^usage_usec/{print $2}' "$f")"; fi
done
if ip -4 -o addr show | grep -q '192.168.10.10/'; then echo "vip yes"; fi
if sudo docker ps --format '{{.Names}}' | grep -qx payuse-data-pg-1; then
  sudo docker exec -u postgres payuse-data-pg-1 psql -d payuse -Atq -F' ' \
    -c "select 'pg recovery', pg_is_in_recovery()" \
    -c "select 'pg stat commit', xact_commit, 'rollback', xact_rollback, 'blks_read', blks_read, 'blks_hit', blks_hit, 'inserted', tup_inserted, 'updated', tup_updated from pg_stat_database where datname='payuse'" \
    -c "select 'pg files', count(*), 'bytes', coalesce(sum(size),0) from files" 2>/dev/null
fi
exit 0
