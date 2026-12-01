"""계량 수집기의 읽은 위치, 저장량 보정 표시, 모니터링 계정 권한 (W8, W9)"""
from alembic import op

revision = "0002"
down_revision = "0001"


def upgrade():
    op.execute("""
ALTER TABLE usage_storage ADD COLUMN corrected boolean NOT NULL DEFAULT false;
CREATE TABLE meter_positions (
    node text NOT NULL,
    log_id text NOT NULL,
    position bigint NOT NULL CHECK (position >= 0),
    updated_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (node, log_id)
);
GRANT SELECT, INSERT, UPDATE ON meter_positions TO payuse_app;
-- 모니터링 계정은 지표 계산에 필요한 표만 읽는다.
GRANT USAGE ON SCHEMA public TO payuse_monitor;
GRANT SELECT ON meter_positions, usage_download TO payuse_monitor;
""")


def downgrade():
    op.execute("""
REVOKE ALL ON usage_download, meter_positions FROM payuse_monitor;
REVOKE USAGE ON SCHEMA public FROM payuse_monitor;
DROP TABLE meter_positions;
ALTER TABLE usage_storage DROP COLUMN corrected;
""")
