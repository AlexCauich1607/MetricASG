"""retire company_relationships table

Revision ID: f074c0a1e001
Revises: d4a8f1c3e2b7
Create Date: 2026-12-14 11:30:00.000000

"""

from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


# revision identifiers, used by Alembic.
revision: str = "f074c0a1e001"
down_revision: Union[str, Sequence[str], None] = "d4a8f1c3e2b7"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None

_EXPECTED_COLUMNS = {"id", "parent_company_id", "related_company_id"}


def upgrade() -> None:
    bind = op.get_bind()
    inspector = sa.inspect(bind)

    if not inspector.has_table("company_relationships"):
        raise RuntimeError(
            "Unexpected schema inconsistency: table 'company_relationships' "
            "does not exist."
        )

    if bind.dialect.name == "postgresql":
        # Hold an ACCESS EXCLUSIVE lock for the remainder of the transaction so
        # the emptiness check and DROP TABLE execute atomically.
        bind.execute(
            sa.text("LOCK TABLE company_relationships IN ACCESS EXCLUSIVE MODE")
        )

    actual_columns = {
        col["name"] for col in inspector.get_columns("company_relationships")
    }
    if actual_columns != _EXPECTED_COLUMNS:
        raise RuntimeError(
            "Unexpected schema inconsistency on 'company_relationships': "
            f"expected columns {sorted(_EXPECTED_COLUMNS)}, "
            f"found {sorted(actual_columns)}."
        )

    for table_name in inspector.get_table_names():
        if table_name == "company_relationships":
            continue
        for fk in inspector.get_foreign_keys(table_name):
            if fk.get("referred_table") == "company_relationships":
                raise RuntimeError(
                    "Unexpected schema inconsistency: table "
                    f"'{table_name}' still references 'company_relationships'."
                )

    row_count = bind.execute(
        sa.text("SELECT COUNT(*) FROM company_relationships")
    ).scalar_one()
    if row_count > 0:
        raise RuntimeError(
            "Cannot drop 'company_relationships': table is not empty "
            f"({row_count} row(s) present)."
        )

    op.drop_table("company_relationships")


def downgrade() -> None:
    # Structural rollback only: recreates the empty table definition from the
    # initial schema and does not recover previously deleted data.
    bind = op.get_bind()
    inspector = sa.inspect(bind)

    if inspector.has_table("company_relationships"):
        raise RuntimeError(
            "Unexpected schema inconsistency: table 'company_relationships' "
            "already exists."
        )

    if not inspector.has_table("users"):
        raise RuntimeError(
            "Unexpected schema inconsistency: required table 'users' "
            "does not exist."
        )

    op.create_table(
        "company_relationships",
        sa.Column("id", sa.Integer(), autoincrement=True, nullable=False),
        sa.Column("parent_company_id", sa.Integer(), nullable=False),
        sa.Column("related_company_id", sa.Integer(), nullable=False),
        sa.ForeignKeyConstraint(
            ["parent_company_id"],
            ["users.id"],
            ondelete="CASCADE",
        ),
        sa.ForeignKeyConstraint(
            ["related_company_id"],
            ["users.id"],
            ondelete="CASCADE",
        ),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint(
            "parent_company_id",
            "related_company_id",
            name="uq_company_relationship",
        ),
    )
