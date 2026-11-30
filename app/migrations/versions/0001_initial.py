"""DESIGN 5.1의 테이블 11개와 다운로드 예약[A4]"""
from alembic import op

revision = "0001"
down_revision = None

TABLES = """
CREATE TABLE users (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    email text NOT NULL,
    password_hash text NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX users_email_key ON users (lower(email));

CREATE TABLE teams (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    name text NOT NULL,
    storage_limit bigint CHECK (storage_limit >= 0),
    download_limit bigint CHECK (download_limit >= 0),
    created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE team_members (
    team_id uuid NOT NULL REFERENCES teams ON DELETE CASCADE,
    user_id uuid NOT NULL REFERENCES users ON DELETE CASCADE,
    role text NOT NULL CHECK (role IN ('admin', 'member')),
    PRIMARY KEY (team_id, user_id)
);
CREATE INDEX team_members_user ON team_members (user_id);

CREATE TABLE api_keys (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    team_id uuid NOT NULL REFERENCES teams ON DELETE CASCADE,
    key_hash bytea NOT NULL UNIQUE,
    created_at timestamptz NOT NULL DEFAULT now(),
    revoked_at timestamptz
);

CREATE TABLE folders (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    team_id uuid NOT NULL REFERENCES teams ON DELETE CASCADE,
    parent_id uuid,
    name text NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (team_id, id),
    FOREIGN KEY (team_id, parent_id) REFERENCES folders (team_id, id),
    UNIQUE NULLS NOT DISTINCT (team_id, parent_id, name)
);

CREATE TABLE files (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    seq bigint GENERATED ALWAYS AS IDENTITY,
    team_id uuid NOT NULL REFERENCES teams ON DELETE CASCADE,
    folder_id uuid,
    name text NOT NULL,
    size bigint NOT NULL CHECK (size > 0),
    sha256 text CHECK (sha256 ~ '^[0-9a-f]{64}$'),
    fid text,
    state text NOT NULL DEFAULT 'pending' CHECK (state IN ('pending', 'ready', 'deleted')),
    created_at timestamptz NOT NULL DEFAULT now(),
    deleted_at timestamptz,
    FOREIGN KEY (team_id, folder_id) REFERENCES folders (team_id, id),
    CHECK (state = 'pending' OR (sha256 IS NOT NULL AND fid IS NOT NULL)),
    CHECK ((state = 'deleted') = (deleted_at IS NOT NULL))
);
CREATE INDEX files_list ON files (team_id, folder_id, seq) WHERE state = 'ready';
CREATE INDEX files_team ON files (team_id);
CREATE INDEX files_cleanup ON files (state, created_at, deleted_at) WHERE state <> 'ready';

CREATE TABLE share_links (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    file_id uuid NOT NULL REFERENCES files ON DELETE CASCADE,
    token_hash bytea NOT NULL UNIQUE,
    expires_at timestamptz,
    max_downloads integer CHECK (max_downloads > 0),
    used integer NOT NULL DEFAULT 0,
    revoked_at timestamptz,
    created_at timestamptz NOT NULL DEFAULT now(),
    CHECK (max_downloads IS NULL OR used <= max_downloads)
);
CREATE INDEX share_links_file ON share_links (file_id);

CREATE TABLE usage_download (
    request_id text PRIMARY KEY,
    team_id uuid NOT NULL REFERENCES teams ON DELETE CASCADE,
    link_id uuid,
    bytes bigint NOT NULL CHECK (bytes >= 0),
    at timestamptz NOT NULL
);
CREATE INDEX usage_download_team ON usage_download (team_id, at);

CREATE TABLE usage_storage (
    team_id uuid NOT NULL REFERENCES teams ON DELETE CASCADE,
    hour timestamptz NOT NULL,
    bytes bigint NOT NULL CHECK (bytes >= 0),
    PRIMARY KEY (team_id, hour)
);

CREATE TABLE rates (
    effective_from timestamptz PRIMARY KEY,
    storage_price numeric(18, 6) NOT NULL CHECK (storage_price >= 0),
    download_price numeric(18, 6) NOT NULL CHECK (download_price >= 0)
);

CREATE TABLE audit_log (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    team_id uuid,
    actor text NOT NULL,
    action text NOT NULL,
    target text NOT NULL,
    at timestamptz NOT NULL DEFAULT now()
);

-- 다운로드 시작 전 예약[A4]. 실제 전송량으로 정산하는 일은 계량 수집기(W8)가 한다.
CREATE TABLE download_reservations (
    request_id text PRIMARY KEY,
    team_id uuid NOT NULL REFERENCES teams ON DELETE CASCADE,
    bytes bigint NOT NULL CHECK (bytes >= 0),
    created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX download_reservations_team ON download_reservations (team_id, created_at);
"""

# 앱 계정은 행만 다룬다. 감사 기록은 추가와 조회만 할 수 있다.
GRANTS = """
GRANT USAGE ON SCHEMA public TO payuse_app;
GRANT SELECT, INSERT, UPDATE, DELETE ON
    users, teams, team_members, api_keys, folders, files, share_links,
    usage_download, usage_storage, download_reservations TO payuse_app;
GRANT SELECT ON rates TO payuse_app;
GRANT SELECT, INSERT ON audit_log TO payuse_app;
"""

# 원가 조사(W16) 전까지 쓰는 예시 단가[B9]
SEED = "INSERT INTO rates VALUES ('2026-01-01T00:00:00+09', 100, 50);"


def upgrade():
    op.execute(TABLES)
    op.execute(GRANTS)
    op.execute(SEED)


def downgrade():
    op.execute(
        "DROP TABLE download_reservations, audit_log, rates, usage_storage, usage_download, share_links, files,"
        " folders, api_keys, team_members, teams, users"
    )
