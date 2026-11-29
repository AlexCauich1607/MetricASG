"""Add title to improvement actions.

Revision ID: b6e8a2c41f90
Revises: 05dbcf87ffc6
"""

from alembic import op
import sqlalchemy as sa


revision = "b6e8a2c41f90"
down_revision = "05dbcf87ffc6"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.add_column(
        "improvement_actions",
        sa.Column(
            "title",
            sa.String(length=255),
            nullable=True,
        ),
    )

    # Recover the original titles of actions created
    # from accepted AI recommendations.
    op.execute(
        sa.text(
            """
            UPDATE improvement_actions AS action
            SET title = LEFT(
                BTRIM(
                    REGEXP_REPLACE(
                        recommendation.title,
                        '[[:space:]]+',
                        ' ',
                        'g'
                    )
                ),
                255
            )
            FROM ai_recommendations AS recommendation
            WHERE recommendation.improvement_action_id = action.id
              AND NULLIF(
                  BTRIM(
                      REGEXP_REPLACE(
                          recommendation.title,
                          '[[:space:]]+',
                          ' ',
                          'g'
                      )
                  ),
                  ''
              ) IS NOT NULL
            """
        )
    )

    # Preserve existing manual actions by deriving
    # an initial title from their original description.
    op.execute(
        sa.text(
            """
            UPDATE improvement_actions
            SET title = COALESCE(
                NULLIF(
                    LEFT(
                        BTRIM(
                            REGEXP_REPLACE(
                                description,
                                '[[:space:]]+',
                                ' ',
                                'g'
                            )
                        ),
                        255
                    ),
                    ''
                ),
                'Acción de mejora #' || id::text
            )
            WHERE title IS NULL
            """
        )
    )

    op.alter_column(
        "improvement_actions",
        "title",
        existing_type=sa.String(length=255),
        nullable=False,
    )


def downgrade() -> None:
    op.drop_column(
        "improvement_actions",
        "title",
    )
