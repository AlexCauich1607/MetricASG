"""add auth_sessions logical sessions

Revision ID: a9b4c2d1e8f3
Revises: f074c0a1e001
Create Date: 2026-12-15 09:05:00.000000

"""

from datetime import datetime
from typing import Sequence, Union
from uuid import uuid4

from alembic import op
import sqlalchemy as sa


# revision identifiers, used by Alembic.
revision: str = "a9b4c2d1e8f3"
down_revision: Union[str, Sequence[str], None] = "f074c0a1e001"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    """Create auth_sessions and link refresh_sessions, invalidating legacy sessions."""
    op.create_table(
        "auth_sessions",
        sa.Column("id", sa.Integer(), autoincrement=True, nullable=False),
        sa.Column("sid", sa.String(length=36), nullable=False),
        sa.Column("user_id", sa.Integer(), nullable=False),
        sa.Column("expires_at", sa.DateTime(), nullable=False),
        sa.Column("revoked_at", sa.DateTime(), nullable=True),
        sa.Column(
            "created_at",
            sa.DateTime(),
            server_default=sa.func.now(),
            nullable=False,
        ),
        sa.ForeignKeyConstraint(["user_id"], ["users.id"], ondelete="CASCADE"),
        sa.PrimaryKeyConstraint("id"),
    )
    op.create_index("ix_auth_sessions_sid", "auth_sessions", ["sid"], unique=True)
    op.create_index(
        "ix_auth_sessions_user_id",
        "auth_sessions",
        ["user_id"],
        unique=False,
    )
    op.create_index(
        "ix_auth_sessions_user_id_revoked_at",
        "auth_sessions",
        ["user_id", "revoked_at"],
        unique=False,
    )

    op.add_column(
        "refresh_sessions",
        sa.Column("auth_session_id", sa.Integer(), nullable=True),
    )

    # Legacy refresh_sessions rows are preserved for audit/history, linked to
    # newly created revoked auth_sessions, and marked revoked so all pre-contract
    # sessions require fresh authentication.
    bind = op.get_bind()
    legacy_rows = bind.execute(
        sa.text(
            "SELECT id, user_id, expires_at, revoked_at, created_at "
            "FROM refresh_sessions ORDER BY id"
        )
    ).mappings().all()

    if legacy_rows:
        now = datetime.utcnow()
        auth_sessions_table = sa.table(
            "auth_sessions",
            sa.column("sid", sa.String),
            sa.column("user_id", sa.Integer),
            sa.column("expires_at", sa.DateTime),
            sa.column("revoked_at", sa.DateTime),
            sa.column("created_at", sa.DateTime),
        )
        for row in legacy_rows:
            effective_revoked_at = row["revoked_at"] or now
            insert_stmt = auth_sessions_table.insert().values(
                sid=str(uuid4()),
                user_id=row["user_id"],
                expires_at=row["expires_at"],
                revoked_at=effective_revoked_at,
                created_at=row["created_at"],
            )
            if bind.dialect.name == "postgresql":
                auth_session_id = bind.execute(
                    insert_stmt.returning(sa.column("id"))
                ).scalar_one()
            else:
                result = bind.execute(insert_stmt)
                auth_session_id = result.inserted_primary_key[0]

            bind.execute(
                sa.text(
                    "UPDATE refresh_sessions "
                    "SET auth_session_id = :auth_session_id, "
                    "    revoked_at = :revoked_at "
                    "WHERE id = :refresh_id"
                ),
                {
                    "auth_session_id": auth_session_id,
                    "revoked_at": effective_revoked_at,
                    "refresh_id": row["id"],
                },
            )

    op.alter_column(
        "refresh_sessions",
        "auth_session_id",
        existing_type=sa.Integer(),
        nullable=False,
    )
    op.create_foreign_key(
        "fk_refresh_sessions_auth_session_id",
        "refresh_sessions",
        "auth_sessions",
        ["auth_session_id"],
        ["id"],
        ondelete="CASCADE",
    )
    op.create_index(
        "ix_refresh_sessions_auth_session_id",
        "refresh_sessions",
        ["auth_session_id"],
        unique=False,
    )


def downgrade() -> None:
    """Structural rollback only.

    Restores the pre-migration schema without un-revoking legacy
    refresh_sessions rows that were invalidated during upgrade; users with
    invalidated sessions must re-authenticate, and access JWT revocation
    guarantees are no longer enforced after downgrade.
    """
    op.drop_index("ix_refresh_sessions_auth_session_id", table_name="refresh_sessions")
    op.drop_constraint(
        "fk_refresh_sessions_auth_session_id",
        "refresh_sessions",
        type_="foreignkey",
    )
    op.drop_column("refresh_sessions", "auth_session_id")

    op.drop_index("ix_auth_sessions_user_id_revoked_at", table_name="auth_sessions")
    op.drop_index("ix_auth_sessions_user_id", table_name="auth_sessions")
    op.drop_index("ix_auth_sessions_sid", table_name="auth_sessions")
    op.drop_table("auth_sessions")
