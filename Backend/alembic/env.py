from logging.config import fileConfig

from alembic import context
from sqlalchemy import create_engine, inspect, pool, text

from app.core.config import settings
from app.database.database import Base
import app.models.reevaluation_reminder_model
import app.models.notification_preference_model
import app.models.evaluation_evidence_model
import app.models.ambit_model
import app.models.ambit_component_model
import app.models.company_sector_model
import app.models.company_sizes_model
import app.models.evaluation_ambit_score_model
import app.models.evaluation_indicator_response_model
import app.models.evaluation_model
import app.models.feedback_ambit_model
import app.models.indicator_answer_model
import app.models.indicator_model
import app.models.improvement_action_model
import app.models.maturity_level_model
import app.models.maturity_level_score_range_model
import app.models.auth_session_model
import app.models.refresh_session_model
import app.models.user_model
import app.models.methodology_model
import app.models.company_model
import app.models.company_membership_model
import app.models.audit_log_model
from app.models.company_invitation_model import CompanyInvitation
import app.models.notification_model
import app.models.notification_event_preference_model
import app.models.ai_recommendation_model
import app.models.ai_execution_reservation_model
import app.models.benchmark_publication_model

config = context.config

if config.config_file_name is not None and config.attributes.get("configure_logging", True):
    fileConfig(config.config_file_name)


target_metadata = Base.metadata


def _resolve_target_url() -> str:
    configured = config.get_main_option("sqlalchemy.url")
    if configured and configured.strip():
        return configured.strip()
    return settings.database_url


def run_migrations_offline() -> None:
    context.configure(
        url=_resolve_target_url(),
        target_metadata=target_metadata,
        literal_binds=True,
        dialect_opts={"paramstyle": "named"},
        compare_type=True,
    )

    with context.begin_transaction():
        context.run_migrations()


def run_migrations_online() -> None:
    connectable = create_engine(
        _resolve_target_url(),
        poolclass=pool.NullPool,
    )

    with connectable.connect() as probe_connection:
        inspector = inspect(probe_connection)
        has_alembic_version = inspector.has_table("alembic_version")
        has_methodologies = inspector.has_table("methodologies")
        alembic_rows = 0
        if has_alembic_version:
            alembic_rows = probe_connection.execute(
                text("SELECT COUNT(*) FROM alembic_version")
            ).scalar_one()

        config.attributes["is_fresh_install"] = (
            not has_methodologies and alembic_rows == 0
        )

    with connectable.connect() as connection:
        context.configure(
            connection=connection,
            target_metadata=target_metadata,
            compare_type=True,
        )

        with context.begin_transaction():
            context.run_migrations()


if context.is_offline_mode():
    run_migrations_offline()
else:
    run_migrations_online()