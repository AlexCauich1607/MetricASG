"""add email_outbox table

Revision ID: d1e2f3a4b5c6
Revises: c9d6e4f3a1b5
Create Date: 2026-12-15 15:00:00.000000
"""

from alembic import op
import sqlalchemy as sa


revision: str = "d1e2f3a4b5c6"
down_revision: str | None = "c9d6e4f3a1b5"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.create_table(
        "email_outbox",
        sa.Column("id", sa.Integer(), autoincrement=True, nullable=False),
        sa.Column("event_type", sa.String(length=100), nullable=False),
        sa.Column("entity_type", sa.String(length=64), nullable=False),
        sa.Column("entity_id", sa.Integer(), nullable=False),
        sa.Column(
            "delivery_generation",
            sa.Integer(),
            server_default="1",
            nullable=False,
        ),
        sa.Column("deduplication_key", sa.String(length=255), nullable=False),
        sa.Column(
            "status",
            sa.String(length=32),
            server_default="PENDING",
            nullable=False,
        ),
        sa.Column("attempts", sa.Integer(), server_default="0", nullable=False),
        sa.Column(
            "next_attempt_at",
            sa.DateTime(timezone=True),
            server_default=sa.text("now()"),
            nullable=False,
        ),
        sa.Column("lease_owner", sa.String(length=128), nullable=True),
        sa.Column("lease_expires_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("last_result", sa.String(length=255), nullable=True),
        sa.Column("last_error_category", sa.String(length=32), nullable=True),
        sa.Column("encrypted_payload", sa.Text(), nullable=True),
        sa.Column("encryption_key_id", sa.String(length=32), nullable=True),
        sa.Column("message_id", sa.String(length=255), nullable=True),
        sa.Column(
            "created_at",
            sa.DateTime(timezone=True),
            server_default=sa.text("now()"),
            nullable=False,
        ),
        sa.Column(
            "updated_at",
            sa.DateTime(timezone=True),
            server_default=sa.text("now()"),
            nullable=False,
        ),
        sa.Column("sent_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("cancelled_at", sa.DateTime(timezone=True), nullable=True),
        sa.CheckConstraint(
            "status IN ('PENDING', 'PROCESSING', 'RETRY_PENDING', 'SENT', 'FAILED_PERMANENT', 'CANCELLED')",
            name="email_outbox_status",
        ),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint("deduplication_key", name="uq_email_outbox_dedup_key"),
    )
    op.create_index("ix_email_outbox_entity_id", "email_outbox", ["entity_id"], unique=False)
    op.create_index(
        "ix_email_outbox_status_next_attempt",
        "email_outbox",
        ["status", "next_attempt_at"],
        unique=False,
    )
    op.create_index(
        "ix_email_outbox_entity_generation",
        "email_outbox",
        ["entity_type", "entity_id", "delivery_generation"],
        unique=False,
    )


def downgrade() -> None:
    op.drop_index("ix_email_outbox_entity_generation", table_name="email_outbox")
    op.drop_index("ix_email_outbox_status_next_attempt", table_name="email_outbox")
    op.drop_index("ix_email_outbox_entity_id", table_name="email_outbox")
    op.drop_table("email_outbox")
