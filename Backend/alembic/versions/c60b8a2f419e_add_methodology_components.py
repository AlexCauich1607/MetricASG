"""add methodology components

Revision ID: c60b8a2f419e
Revises: b6e8a2c41f90
"""

from alembic import op
import sqlalchemy as sa


revision = "c60b8a2f419e"
down_revision = "b6e8a2c41f90"
branch_labels = None
depends_on = None


def upgrade():
    op.create_table(
        "ambit_components",
        sa.Column(
            "id",
            sa.Integer(),
            autoincrement=True,
            nullable=False,
        ),
        sa.Column(
            "ambit_id",
            sa.Integer(),
            nullable=False,
        ),
        sa.Column(
            "name",
            sa.String(length=150),
            nullable=False,
        ),
        sa.Column(
            "description",
            sa.Text(),
            nullable=True,
        ),
        sa.Column(
            "display_order",
            sa.Integer(),
            server_default=sa.text("0"),
            nullable=False,
        ),
        sa.PrimaryKeyConstraint("id"),
        sa.ForeignKeyConstraint(
            ["ambit_id"],
            ["ambits.id"],
            ondelete="CASCADE",
        ),
        sa.UniqueConstraint(
            "id",
            "ambit_id",
            name="uq_ambit_components_id_ambit",
        ),
        sa.UniqueConstraint(
            "ambit_id",
            "name",
            name="uq_ambit_components_ambit_name",
        ),
        sa.CheckConstraint(
            "length(trim(name)) > 0",
            name="ck_ambit_components_name_not_empty",
        ),
        sa.CheckConstraint(
            "display_order >= 0",
            name="ck_ambit_components_display_order",
        ),
    )

    op.create_index(
        "ix_ambit_components_ambit_id",
        "ambit_components",
        ["ambit_id"],
    )

    op.add_column(
        "indicators",
        sa.Column(
            "title",
            sa.String(length=255),
            nullable=True,
        ),
    )

    op.add_column(
        "indicators",
        sa.Column(
            "component_id",
            sa.Integer(),
            nullable=True,
        ),
    )

    op.create_index(
        "ix_indicators_component_id",
        "indicators",
        ["component_id"],
    )

    op.create_foreign_key(
        "fk_indicators_component_ambit",
        "indicators",
        "ambit_components",
        ["component_id", "ambit_id"],
        ["id", "ambit_id"],
        ondelete="RESTRICT",
    )


def downgrade():
    op.drop_constraint(
        "fk_indicators_component_ambit",
        "indicators",
        type_="foreignkey",
    )

    op.drop_index(
        "ix_indicators_component_id",
        table_name="indicators",
    )

    op.drop_column("indicators", "component_id")
    op.drop_column("indicators", "title")

    op.drop_index(
        "ix_ambit_components_ambit_id",
        table_name="ambit_components",
    )

    op.drop_table("ambit_components")
