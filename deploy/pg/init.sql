-- 역할을 나눈다: 소유자(마이그레이션), 앱(행만), 복제. 관리자는 컨테이너 안의 로컬 접속으로만 쓴다.
\getenv owner PG_OWNER_PASSWORD
\getenv app PG_APP_PASSWORD
\getenv repl PG_REPL_PASSWORD
\getenv monitor PG_MONITOR_PASSWORD
CREATE DATABASE payuse;
CREATE ROLE payuse_owner LOGIN PASSWORD :'owner';
CREATE ROLE payuse_app LOGIN PASSWORD :'app';
CREATE ROLE payuse_repl LOGIN REPLICATION PASSWORD :'repl';
CREATE ROLE payuse_monitor LOGIN PASSWORD :'monitor' IN ROLE pg_monitor;
REVOKE ALL ON DATABASE payuse FROM PUBLIC;
-- payuse_repl의 접속 권한은 상대가 Primary인지 묻고 슬롯을 정리하는 데만 쓴다.
GRANT CONNECT ON DATABASE payuse TO payuse_owner, payuse_app, payuse_repl, payuse_monitor;
\connect payuse
ALTER SCHEMA public OWNER TO payuse_owner;
REVOKE ALL ON SCHEMA public FROM PUBLIC;
