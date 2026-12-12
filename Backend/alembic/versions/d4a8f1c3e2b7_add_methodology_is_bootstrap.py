"""add methodology is_bootstrap provenance

Revision ID: d4a8f1c3e2b7
Revises: c60b8a2f419e
Create Date: 2026-12-11 17:50:00.000000

"""

from typing import Sequence, Union

from alembic import context, op
import sqlalchemy as sa


# revision identifiers, used by Alembic.
revision: str = "d4a8f1c3e2b7"
down_revision: Union[str, Sequence[str], None] = "c60b8a2f419e"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    op.add_column(
        "methodologies",
        sa.Column(
            "is_bootstrap",
            sa.Boolean(),
            server_default=sa.text("false"),
            nullable=False,
        ),
    )

    is_fresh_install = bool(
        context.config.attributes.get("is_fresh_install", False)
    )
    if not is_fresh_install:
        return

    bind = op.get_bind()
    if bind.dialect.name == "postgresql":
        # Accredit the initial 1.0.0 methodology row ONLY when env.py verified
        # an empty pre-migration database (no methodologies table and 0 rows in
        # alembic_version) AND the row was inserted in this exact transaction
        # with empty domain tables. Existing/staged installs keep is_bootstrap=false.
        bind.execute(
            sa.text(
                """
                UPDATE methodologies m
                SET is_bootstrap = true
                WHERE m.version = '1.0.0'
                  AND m.name = 'Metodología ASG'
                  AND m.status = 'PUBLISHED'
                  AND m.is_active = true
                  AND m.xmin::text = (txid_current() % 4294967296)::text
                  AND (SELECT COUNT(*) FROM methodologies) = 1
                  AND NOT EXISTS (SELECT 1 FROM ambits)
                  AND NOT EXISTS (SELECT 1 FROM maturity_levels)
                  AND NOT EXISTS (SELECT 1 FROM evaluations)
                  AND NOT EXISTS (SELECT 1 FROM users)
                  AND NOT EXISTS (SELECT 1 FROM companies)
                  AND NOT EXISTS (SELECT 1 FROM audit_logs)
                """
            )
        )


def downgrade() -> None:
    op.drop_column("methodologies", "is_bootstrap")
