#!/usr/bin/env bash
# 역할을 나눈다: 소유자(마이그레이션), 앱(행만), 복제
set -euo pipefail
psql -v ON_ERROR_STOP=1 -U postgres -d payuse \
  -v owner="$PG_OWNER_PASSWORD" -v app="$PG_APP_PASSWORD" -v repl="$PG_REPL_PASSWORD" -v monitor="$PG_MONITOR_PASSWORD" <<'SQL'
CREATE ROLE payuse_owner LOGIN PASSWORD :'owner';
CREATE ROLE payuse_app LOGIN PASSWORD :'app';
CREATE ROLE payuse_repl LOGIN REPLICATION PASSWORD :'repl';
CREATE ROLE payuse_monitor LOGIN PASSWORD :'monitor' IN ROLE pg_monitor;
REVOKE ALL ON DATABASE payuse FROM PUBLIC;
GRANT CONNECT ON DATABASE payuse TO payuse_owner, payuse_app;
ALTER SCHEMA public OWNER TO payuse_owner;
REVOKE ALL ON SCHEMA public FROM PUBLIC;
SQL
echo "host replication payuse_repl samenet scram-sha-256" >>"$PGDATA/pg_hba.conf"
