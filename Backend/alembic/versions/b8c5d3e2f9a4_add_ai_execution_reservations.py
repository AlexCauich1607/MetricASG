"""add ai_execution_reservations for PROD-05 concurrency control

Revision ID: b8c5d3e2f9a4
Revises: a9b4c2d1e8f3
Create Date: 2026-12-15 10:15:00.000000
"""

from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


revision: str = "b8c5d3e2f9a4"
down_revision: Union[str, Sequence[str], None] = "a9b4c2d1e8f3"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    op.create_table(
        "ai_execution_reservations",
        sa.Column("id", sa.Integer(), autoincrement=True, nullable=False),
        sa.Column("reservation_id", sa.String(length=36), nullable=False),
        sa.Column("user_id", sa.Integer(), nullable=False),
        sa.Column("company_id", sa.Integer(), nullable=True),
        sa.Column("operation", sa.String(length=32), nullable=False),
        sa.Column("status", sa.String(length=16), nullable=False),
        sa.Column("expires_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column(
            "created_at",
            sa.DateTime(timezone=True),
            server_default=sa.text("now()"),
            nullable=False,
        ),
        sa.Column("released_at", sa.DateTime(timezone=True), nullable=True),
        sa.PrimaryKeyConstraint("id"),
    )
    op.create_index(
        op.f("ix_ai_execution_reservations_reservation_id"),
        "ai_execution_reservations",
        ["reservation_id"],
        unique=True,
    )
    op.create_index(
        op.f("ix_ai_execution_reservations_user_id"),
        "ai_execution_reservations",
        ["user_id"],
        unique=False,
    )
    op.create_index(
        op.f("ix_ai_execution_reservations_company_id"),
        "ai_execution_reservations",
        ["company_id"],
        unique=False,
    )
    op.create_index(
        op.f("ix_ai_execution_reservations_status"),
        "ai_execution_reservations",
        ["status"],
        unique=False,
    )
    op.create_index(
        op.f("ix_ai_execution_reservations_expires_at"),
        "ai_execution_reservations",
        ["expires_at"],
        unique=False,
    )
    op.create_index(
        "ix_ai_res_user_status_exp",
        "ai_execution_reservations",
        ["user_id", "status", "expires_at"],
        unique=False,
    )
    op.create_index(
        "ix_ai_res_company_status_exp",
        "ai_execution_reservations",
        ["company_id", "status", "expires_at"],
        unique=False,
    )


def downgrade() -> None:
    op.drop_index("ix_ai_res_company_status_exp", table_name="ai_execution_reservations")
    op.drop_index("ix_ai_res_user_status_exp", table_name="ai_execution_reservations")
    op.drop_index(op.f("ix_ai_execution_reservations_expires_at"), table_name="ai_execution_reservations")
    op.drop_index(op.f("ix_ai_execution_reservations_status"), table_name="ai_execution_reservations")
    op.drop_index(op.f("ix_ai_execution_reservations_company_id"), table_name="ai_execution_reservations")
    op.drop_index(op.f("ix_ai_execution_reservations_user_id"), table_name="ai_execution_reservations")
    op.drop_index(op.f("ix_ai_execution_reservations_reservation_id"), table_name="ai_execution_reservations")
    op.drop_table("ai_execution_reservations")
