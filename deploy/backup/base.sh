#!/usr/bin/env bash
# basebackup 한 번. 성공했을 때만 오래된 백업과 WAL을 정리한다.
. /payuse/common.sh
used="$(df --output=pcent /backup | tail -n1 | tr -dc 0-9)"
[ "$used" -lt 85 ] || { say "FAILED: disk ${used}% used"; exit 1; }
id="$(date -u +%Y%m%dT%H%M%SZ)"
tmp=/backup/base/.tmp
rm -rf "$tmp"
"$bin/pg_basebackup" -d "$conn" -D "$tmp" -Ft -z -X stream -c fast --no-password
gzip -t "$tmp/base.tar.gz" "$tmp/pg_wal.tar.gz"
sync
mv "$tmp" "/backup/base/$id"
bases() { find /backup/base -mindepth 1 -maxdepth 1 -type d -name '2*' | sort; }
bases | head -n -"$BASE_KEEP" | xargs -r rm -rf
# 남은 백업 가운데 가장 오래된 것보다 앞선 WAL은 필요 없다.
oldest="$(bases | head -n1)"
start="$(tar -xzOf "$oldest/base.tar.gz" backup_label | grep '^START WAL' | grep -oE '[0-9A-F]{24}')"
"$bin/pg_archivecleanup" /backup/wal "$start"
echo "$id $(date -Is)" >/backup/status/base_ok
say "base backup $id done, size $(du -sh "/backup/base/$id" | cut -f1), oldest WAL $start"
