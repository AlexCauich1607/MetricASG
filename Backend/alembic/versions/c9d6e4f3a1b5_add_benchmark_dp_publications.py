"""add benchmark_privacy_budgets and benchmark_publications for IF12-52 DP benchmarking

Revision ID: c9d6e4f3a1b5
Revises: b8c5d3e2f9a4
Create Date: 2026-12-15 11:40:00.000000
"""

from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


revision: str = "c9d6e4f3a1b5"
down_revision: Union[str, Sequence[str], None] = "b8c5d3e2f9a4"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    op.create_table(
        "benchmark_privacy_budgets",
        sa.Column("id", sa.Integer(), autoincrement=True, nullable=False),
        sa.Column("cohort_key", sa.String(length=128), nullable=False),
        sa.Column("methodology_id", sa.Integer(), nullable=False),
        sa.Column("sector_id", sa.Integer(), nullable=False),
        sa.Column("size_id", sa.Integer(), nullable=False),
        sa.Column("consumed_epsilon", sa.Float(), nullable=False),
        sa.Column("max_epsilon", sa.Float(), nullable=False),
        sa.Column("publication_count", sa.Integer(), nullable=False),
        sa.Column(
            "updated_at",
            sa.DateTime(timezone=True),
            server_default=sa.text("now()"),
            nullable=False,
        ),
        sa.PrimaryKeyConstraint("id"),
    )
    op.create_index(op.f("ix_benchmark_privacy_budgets_cohort_key"), "benchmark_privacy_budgets", ["cohort_key"], unique=True)
    op.create_index(op.f("ix_benchmark_privacy_budgets_methodology_id"), "benchmark_privacy_budgets", ["methodology_id"], unique=False)
    op.create_index(op.f("ix_benchmark_privacy_budgets_sector_id"), "benchmark_privacy_budgets", ["sector_id"], unique=False)
    op.create_index(op.f("ix_benchmark_privacy_budgets_size_id"), "benchmark_privacy_budgets", ["size_id"], unique=False)

    op.create_table(
        "benchmark_publications",
        sa.Column("id", sa.Integer(), autoincrement=True, nullable=False),
        sa.Column("cohort_key", sa.String(length=128), nullable=False),
        sa.Column("publication_version", sa.Integer(), nullable=False),
        sa.Column("methodology_id", sa.Integer(), nullable=False),
        sa.Column("sector_id", sa.Integer(), nullable=False),
        sa.Column("size_id", sa.Integer(), nullable=False),
        sa.Column("status", sa.String(length=24), nullable=False),
        sa.Column("available", sa.Boolean(), nullable=False),
        sa.Column("global_average", sa.Float(), nullable=True),
        sa.Column("ambits_json", sa.JSON(), nullable=False),
        sa.Column("epsilon_spent", sa.Float(), nullable=False),
        sa.Column("mechanism", sa.String(length=64), nullable=False),
        sa.Column(
            "published_at",
            sa.DateTime(timezone=True),
            server_default=sa.text("now()"),
            nullable=False,
        ),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint("cohort_key", "publication_version", name="uq_bench_pub_cohort_version"),
    )
    op.create_index(op.f("ix_benchmark_publications_cohort_key"), "benchmark_publications", ["cohort_key"], unique=False)
    op.create_index(op.f("ix_benchmark_publications_methodology_id"), "benchmark_publications", ["methodology_id"], unique=False)
    op.create_index(op.f("ix_benchmark_publications_sector_id"), "benchmark_publications", ["sector_id"], unique=False)
    op.create_index(op.f("ix_benchmark_publications_size_id"), "benchmark_publications", ["size_id"], unique=False)
    op.create_index("ix_bench_pub_cohort_ver_desc", "benchmark_publications", ["cohort_key", "publication_version"], unique=False)


def downgrade() -> None:
    bind = op.get_bind()
    pub_count = bind.execute(sa.text("SELECT COUNT(*) FROM benchmark_publications")).scalar_one()
    consumed_count = bind.execute(
        sa.text(
            "SELECT COUNT(*) FROM benchmark_privacy_budgets "
            "WHERE consumed_epsilon > 0 OR publication_count > 0"
        )
    ).scalar_one()
    if pub_count > 0 or consumed_count > 0:
        raise RuntimeError(
            "Cannot downgrade c9d6e4f3a1b5: benchmark DP publications or consumed "
            "privacy budgets exist and must not be reset."
        )

    op.drop_index("ix_bench_pub_cohort_ver_desc", table_name="benchmark_publications")
    op.drop_index(op.f("ix_benchmark_publications_size_id"), table_name="benchmark_publications")
    op.drop_index(op.f("ix_benchmark_publications_sector_id"), table_name="benchmark_publications")
    op.drop_index(op.f("ix_benchmark_publications_methodology_id"), table_name="benchmark_publications")
    op.drop_index(op.f("ix_benchmark_publications_cohort_key"), table_name="benchmark_publications")
    op.drop_table("benchmark_publications")

    op.drop_index(op.f("ix_benchmark_privacy_budgets_size_id"), table_name="benchmark_privacy_budgets")
    op.drop_index(op.f("ix_benchmark_privacy_budgets_sector_id"), table_name="benchmark_privacy_budgets")
    op.drop_index(op.f("ix_benchmark_privacy_budgets_methodology_id"), table_name="benchmark_privacy_budgets")
    op.drop_index(op.f("ix_benchmark_privacy_budgets_cohort_key"), table_name="benchmark_privacy_budgets")
    op.drop_table("benchmark_privacy_budgets")
