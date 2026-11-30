"""마이그레이션은 앱 계정이 아니라 소유자 계정(MIGRATE_DSN)으로만 실행한다."""
import os

import psycopg
from alembic import context
from sqlalchemy import create_engine
from sqlalchemy.pool import NullPool

dsn = os.environ["MIGRATE_DSN"]
engine = create_engine("postgresql+psycopg://", creator=lambda: psycopg.connect(dsn), poolclass=NullPool)

with engine.connect() as conn:
    context.configure(connection=conn, transaction_per_migration=True)
    with context.begin_transaction():
        context.run_migrations()
