from pathlib import Path
from uuid import uuid4

from alembic import command
from alembic.config import Config
from alembic.script import ScriptDirectory
import pytest
from sqlalchemy import inspect, text

from app.core.config import settings
from app.core.roles import UserRole
from tests.postgres_test_guard import (
    assert_app_settings_match_test_target,
    create_guarded_engine,
    validate_test_environment,
    verify_engine_identity,

)


BACKEND_ROOT = Path(__file__).resolve().parents[1]
ALEMBIC_INI = BACKEND_ROOT / "alembic.ini"


def _make_alembic_config(database_url: str) -> Config:
    cfg = Config(str(ALEMBIC_INI))
    cfg.attributes["configure_logging"] = False
    cfg.set_main_option("script_location", str(BACKEND_ROOT / "alembic"))
    cfg.set_main_option("sqlalchemy.url", database_url)
    return cfg


def _get_guarded_migration_context():
    test_cfg = validate_test_environment()
    assert_app_settings_match_test_target(settings.database_url)
    # create_guarded_engine validates the authorized target.
    engine = create_guarded_engine(test_cfg.test_database_url)
    verify_engine_identity(engine)
    alembic_cfg = _make_alembic_config(test_cfg.test_database_url)
    assert alembic_cfg.get_main_option("sqlalchemy.url") == settings.database_url
    return engine, alembic_cfg


def _current_alembic_version(engine) -> str | None:
    with engine.connect() as conn:
        return conn.execute(
            text("SELECT version_num FROM alembic_version")
        ).scalar_one_or_none()


def test_alembic_revision_graph_has_single_head_f074c0a1e001():
    cfg = Config(str(ALEMBIC_INI))
    cfg.set_main_option("script_location", str(BACKEND_ROOT / "alembic"))
    script = ScriptDirectory.from_config(cfg)
    assert script.get_heads() == ["c9d6e4f3a1b5"]
    rev = script.get_revision("f074c0a1e001")
    assert rev is not None
    assert rev.down_revision == "d4a8f1c3e2b7"


@pytest.mark.migration
def test_migration_clean_install_from_base_empty_schema():
    engine, cfg = _get_guarded_migration_context()
    try:
        assert set(inspect(engine).get_table_names()) == {
            "_test_environment_guard"
        }

        command.upgrade(cfg, "head")

        assert _current_alembic_version(engine) == "c9d6e4f3a1b5"
        assert not inspect(engine).has_table("company_relationships")
        assert inspect(engine).has_table("_test_environment_guard")
        verify_engine_identity(engine)
    finally:
        engine.dispose()


@pytest.mark.migration
def test_migration_upgrade_empty_downgrade_and_non_empty_rejection():
    engine, cfg = _get_guarded_migration_context()
    created_user_ids: list[int] = []
    created_pair: tuple[int, int] | None = None

    try:
        # 1. Downgrade to d4a8f1c3e2b7 and verify reconstructed schema + CASCADE
        command.upgrade(cfg, "head")
        command.downgrade(cfg, "d4a8f1c3e2b7")
        assert _current_alembic_version(engine) == "d4a8f1c3e2b7"

        inspector = inspect(engine)
        assert inspector.has_table("company_relationships")

        columns = {
            col["name"]: col
            for col in inspector.get_columns("company_relationships")
        }
        assert set(columns.keys()) == {
            "id",
            "parent_company_id",
            "related_company_id",
        }
        assert columns["parent_company_id"]["nullable"] is False
        assert columns["related_company_id"]["nullable"] is False

        pk = inspector.get_pk_constraint("company_relationships")
        assert pk["constrained_columns"] == ["id"]

        uqs = inspector.get_unique_constraints("company_relationships")
        assert any(
            uq["name"] == "uq_company_relationship"
            and uq["column_names"] == ["parent_company_id", "related_company_id"]
            for uq in uqs
        )

        fks = inspector.get_foreign_keys("company_relationships")
        assert len(fks) == 2
        assert all(fk["referred_table"] == "users" for fk in fks)
        assert all(
            fk.get("options", {}).get("ondelete") == "CASCADE" for fk in fks
        )

        # 2. Upgrade with empty table must succeed and drop company_relationships
        command.upgrade(cfg, "f074c0a1e001")
        assert _current_alembic_version(engine) == "f074c0a1e001"
        assert not inspect(engine).has_table("company_relationships")

        # 3. Downgrade, insert synthetic data, and verify upgrade aborts while
        #    preserving both the synthetic records and revision d4a8f1c3e2b7
        command.downgrade(cfg, "d4a8f1c3e2b7")
        users_cols = {col["name"] for col in inspect(engine).get_columns("users")}
        assert {"email", "password", "role", "active"}.issubset(users_cols)

        unique_hex = uuid4().hex
        with engine.begin() as conn:
            u1 = conn.execute(
                text(
                    "INSERT INTO users (email, password, role, active) "
                    "VALUES (:e1, 'pwd', :role, true) RETURNING id"
                ),
                {
                    "e1": f"mig-u1-{unique_hex}@test.local",
                    "role": UserRole.USER.value,
                },
            ).scalar_one()
            u2 = conn.execute(
                text(
                    "INSERT INTO users (email, password, role, active) "
                    "VALUES (:e2, 'pwd', :role, true) RETURNING id"
                ),
                {
                    "e2": f"mig-u2-{unique_hex}@test.local",
                    "role": UserRole.USER.value,
                },
            ).scalar_one()
            created_user_ids.extend([u1, u2])
            conn.execute(
                text(
                    "INSERT INTO company_relationships "
                    "(parent_company_id, related_company_id) "
                    "VALUES (:p, :r)"
                ),
                {"p": u1, "r": u2},
            )
            created_pair = (u1, u2)

        with pytest.raises(RuntimeError, match="not empty"):
            command.upgrade(cfg, "f074c0a1e001")

        assert _current_alembic_version(engine) == "d4a8f1c3e2b7"
        with engine.connect() as conn:
            assert inspect(conn).has_table("company_relationships")
            preserved_count = conn.execute(
                text(
                    "SELECT COUNT(*) FROM company_relationships "
                    "WHERE parent_company_id = :p AND related_company_id = :r"
                ),
                {"p": u1, "r": u2},
            ).scalar_one()
            assert preserved_count == 1
    finally:
        # Clean up exclusively records created by this test; do not run
        # unconditional `upgrade head` that would mask an earlier failure.
        if created_pair is not None and inspect(engine).has_table(
            "company_relationships"
        ):
            with engine.begin() as conn:
                conn.execute(
                    text(
                        "DELETE FROM company_relationships "
                        "WHERE parent_company_id = :p AND related_company_id = :r"
                    ),
                    {"p": created_pair[0], "r": created_pair[1]},
                )
        if created_user_ids:
            with engine.begin() as conn:
                conn.execute(
                    text("DELETE FROM users WHERE id = ANY(:ids)"),
                    {"ids": created_user_ids},
                )

    command.upgrade(cfg, "head")
    assert _current_alembic_version(engine) == "c9d6e4f3a1b5"
    assert not inspect(engine).has_table("company_relationships")


@pytest.mark.migration
def test_migration_rejects_incoming_foreign_key_dependency():
    engine, cfg = _get_guarded_migration_context()
    tmp_table = f"_tmp_fk_ref_{uuid4().hex[:8]}"

    try:
        command.upgrade(cfg, "head")
        command.downgrade(cfg, "d4a8f1c3e2b7")
        with engine.begin() as conn:
            conn.execute(
                text(
                    f"CREATE TABLE {tmp_table} ("
                    "id SERIAL PRIMARY KEY, "
                    "rel_id INTEGER REFERENCES company_relationships(id)"
                    ")"
                )
            )

        with pytest.raises(
            RuntimeError,
            match="still references 'company_relationships'",
        ):
            command.upgrade(cfg, "f074c0a1e001")

        assert _current_alembic_version(engine) == "d4a8f1c3e2b7"
        assert inspect(engine).has_table("company_relationships")
    finally:
        with engine.begin() as conn:
            conn.execute(text(f"DROP TABLE IF EXISTS {tmp_table}"))

    command.upgrade(cfg, "head")
    assert _current_alembic_version(engine) == "c9d6e4f3a1b5"
    assert not inspect(engine).has_table("company_relationships")
