"""Isolated unit & security tests for tests.postgres_test_guard.

Designed to run with `pytest --noconftest` without PostgreSQL, Docker, or real .env files.
"""

from __future__ import annotations

import sys
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import MagicMock, patch

import pytest
from sqlalchemy.engine import make_url
from sqlalchemy.exc import SQLAlchemyError

BACKEND_ROOT = Path(__file__).resolve().parents[1]
if str(BACKEND_ROOT) not in sys.path:
    sys.path.insert(0, str(BACKEND_ROOT))

from tests.postgres_test_guard import (  # noqa: E402
    FORBIDDEN_PG_OVERRIDE_ENV_VARS,
    FORBIDDEN_URL_QUERY_KEYS,
    PROTECTED_DATABASE_NAMES,
    REQUIRED_TEST_ENV_VARS,
    PostgresTestGuardError,
    assert_app_settings_match_test_target,
    assert_authorized_migration_database,
    assert_authorized_test_database,
    create_guarded_derived_engine,
    create_guarded_engine,
    create_guarded_migration_engine,
    validate_migration_environment,
    validate_test_environment,
    verify_engine_target,
    verify_migration_engine_identity,
)


def _valid_env(**overrides: str) -> dict[str, str]:
    base_url = (
        "postgresql://isolated_tester:synthetic_pass@"
        "127.0.0.1:55432/synthetic_isolated_db"
    )
    env = {
        "DATABASE_URL": base_url,
        "TEST_DATABASE_URL": base_url,
        "TEST_DB_EXPECTED_HOST": "127.0.0.1",
        "TEST_DB_EXPECTED_PORT": "55432",
        "TEST_DB_EXPECTED_NAME": "synthetic_isolated_db",
        "TEST_DB_EXPECTED_USER": "isolated_tester",
        "TEST_DB_RUN_ID": "run-hu071a-20261210-001",
    }
    env.update(overrides)
    return env


def _mock_connection(
    *,
    current_database: str = "synthetic_isolated_db",
    current_user: str = "isolated_tester",
    server_port: int | None = 55432,
    marker_run_id: str | None = "run-hu071a-20261210-001",
    marker_error: Exception | None = None,
) -> MagicMock:
    conn = MagicMock()
    identity_result = MagicMock()
    identity_result.one.return_value = (
        current_database,
        current_user,
        server_port,
    )

    marker_result = MagicMock()
    marker_result.scalar_one_or_none.return_value = marker_run_id

    def execute_side_effect(statement, *args, **kwargs):
        sql = str(statement)
        if "current_database()" in sql:
            return identity_result
        if "_test_environment_guard" in sql:
            if marker_error is not None:
                raise marker_error
            return marker_result
        raise AssertionError(f"Unexpected SQL executed by guard: {sql}")

    conn.execute.side_effect = execute_side_effect
    return conn


# ---------------------------------------------------------------------------
# 1. Missing configuration
# ---------------------------------------------------------------------------


@pytest.mark.parametrize("missing_key", REQUIRED_TEST_ENV_VARS)
def test_rejects_missing_required_env_var(missing_key: str):
    env = _valid_env()
    env.pop(missing_key)
    with pytest.raises(PostgresTestGuardError, match=missing_key):
        validate_test_environment(env=env)


@pytest.mark.parametrize("empty_key", REQUIRED_TEST_ENV_VARS)
def test_rejects_blank_required_env_var(empty_key: str):
    env = _valid_env(**{empty_key: "   "})
    with pytest.raises(PostgresTestGuardError, match=empty_key):
        validate_test_environment(env=env)


# ---------------------------------------------------------------------------
# 2. Malformed URL, non-TCP, and libpq diversion mechanisms
# ---------------------------------------------------------------------------


@pytest.mark.parametrize(
    "bad_url",
    [
        "not-a-valid-url",
        "sqlite:///./local.db",
        "postgresql://isolated_tester:pass@127.0.0.1/synthetic_isolated_db",
        "postgresql://isolated_tester:pass@/synthetic_isolated_db",
        "postgresql://isolated_tester:pass@127.0.0.1:55432/",
        "postgresql://127.0.0.1:55432/synthetic_isolated_db",
        "postgresql://isolated_tester:pass@0.0.0.0:55432/synthetic_isolated_db",
        "postgresql://isolated_tester:pass@host1,host2:55432/synthetic_isolated_db",
        "postgresql://isolated_tester:pass@/var/run/postgresql:55432/synthetic_isolated_db",
    ],
)
def test_rejects_malformed_or_non_tcp_test_url(bad_url: str):
    env = _valid_env(TEST_DATABASE_URL=bad_url)
    with pytest.raises(PostgresTestGuardError):
        validate_test_environment(env=env)


@pytest.mark.parametrize("query_key", sorted(FORBIDDEN_URL_QUERY_KEYS))
def test_rejects_forbidden_url_query_override(query_key: str):
    diverted_url = (
        "postgresql://isolated_tester:synthetic_pass@"
        f"127.0.0.1:55432/synthetic_isolated_db?{query_key}=override_val"
    )
    env = _valid_env(TEST_DATABASE_URL=diverted_url)
    with pytest.raises(PostgresTestGuardError, match="forbidden connection override"):
        validate_test_environment(env=env)


@pytest.mark.parametrize("pg_var", FORBIDDEN_PG_OVERRIDE_ENV_VARS)
def test_rejects_forbidden_pg_override_env_vars(pg_var: str):
    env = _valid_env(**{pg_var: "unexpected_override"})
    with pytest.raises(PostgresTestGuardError, match="PG\\* override"):
        validate_test_environment(env=env)


# ---------------------------------------------------------------------------
# 3. Protected destinations (rejected before connecting)
# ---------------------------------------------------------------------------


@pytest.mark.parametrize("protected_db", sorted(PROTECTED_DATABASE_NAMES))
def test_rejects_protected_database_before_connect(protected_db: str):
    protected_url = (
        "postgresql://isolated_tester:synthetic_pass@"
        f"127.0.0.1:55432/{protected_db}"
    )
    env = _valid_env(
        DATABASE_URL=protected_url,
        TEST_DATABASE_URL=protected_url,
        TEST_DB_EXPECTED_NAME=protected_db,
    )
    with patch("tests.postgres_test_guard.create_engine") as mock_create_engine:
        with pytest.raises(PostgresTestGuardError, match="protected database"):
            create_guarded_engine(protected_url, env=env)
        mock_create_engine.assert_not_called()


# ---------------------------------------------------------------------------
# 4. Unexpected host, port, user, or database name
# ---------------------------------------------------------------------------


@pytest.mark.parametrize(
    "override",
    [
        {"TEST_DB_EXPECTED_HOST": "other-host"},
        {"TEST_DB_EXPECTED_PORT": "5432"},
        {"TEST_DB_EXPECTED_PORT": "not-an-int"},
        {"TEST_DB_EXPECTED_PORT": "70000"},
        {"TEST_DB_EXPECTED_USER": "other_user"},
        {"TEST_DB_EXPECTED_NAME": "other_db"},
    ],
)
def test_rejects_host_port_user_or_database_mismatch(override: dict[str, str]):
    env = _valid_env(**override)
    with pytest.raises(PostgresTestGuardError):
        validate_test_environment(env=env)


# ---------------------------------------------------------------------------
# 5. Mismatch between application engine and test engine
# ---------------------------------------------------------------------------


def test_rejects_app_and_test_database_url_mismatch():
    env = _valid_env(
        DATABASE_URL=(
            "postgresql://isolated_tester:synthetic_pass@"
            "127.0.0.1:55432/another_db"
        )
    )
    with pytest.raises(PostgresTestGuardError):
        validate_test_environment(env=env)


def test_rejects_app_settings_database_url_mismatch():
    env = _valid_env()
    with pytest.raises(PostgresTestGuardError, match="settings.database_url"):
        assert_app_settings_match_test_target(
            "postgresql://isolated_tester:synthetic_pass@127.0.0.1:55432/wrong_db",
            env=env,
        )


# ---------------------------------------------------------------------------
# 6. Unexpected live PostgreSQL identity
# ---------------------------------------------------------------------------


@pytest.mark.parametrize(
    "conn_kwargs",
    [
        {"current_database": "metricasg_db"},
        {"current_database": "wrong_runtime_db"},
        {"current_user": "wrong_runtime_user"},
        {"server_port": None},
    ],
)
def test_rejects_unexpected_postgresql_identity(conn_kwargs: dict):
    env = _valid_env()
    conn = _mock_connection(**conn_kwargs)
    with pytest.raises(PostgresTestGuardError):
        assert_authorized_test_database(conn, env=env)


# ---------------------------------------------------------------------------
# 7. Unexpected or missing run identifier (no auto-authorization)
# ---------------------------------------------------------------------------


def test_rejects_missing_guard_marker_table_without_creating_it():
    env = _valid_env()
    conn = _mock_connection(marker_error=SQLAlchemyError("relation does not exist"))
    with pytest.raises(PostgresTestGuardError, match="will not auto-authorize"):
        assert_authorized_test_database(conn, env=env)

    executed_sql = " ".join(str(call.args[0]) for call in conn.execute.call_args_list)
    assert "CREATE" not in executed_sql.upper()
    assert "INSERT" not in executed_sql.upper()


@pytest.mark.parametrize("bad_run_id", [None, "wrong-run-id"])
def test_rejects_unexpected_run_id(bad_run_id: str | None):
    env = _valid_env()
    conn = _mock_connection(marker_run_id=bad_run_id)
    with pytest.raises(PostgresTestGuardError, match="TEST_DB_RUN_ID"):
        assert_authorized_test_database(conn, env=env)


# ---------------------------------------------------------------------------
# 8. Valid synthetic target
# ---------------------------------------------------------------------------


@patch("tests.postgres_test_guard.event.listen")
def test_accepts_valid_synthetic_target_and_identity(mock_listen):
    env = _valid_env()
    config = validate_test_environment(env=env)
    assert config.expected_name == "synthetic_isolated_db"
    assert_app_settings_match_test_target(env["DATABASE_URL"], env=env)

    with patch("tests.postgres_test_guard.create_engine") as mock_create_engine:
        mock_create_engine.return_value = SimpleNamespace(
            url=make_url(env["TEST_DATABASE_URL"])
        )
        engine = create_guarded_engine(env["TEST_DATABASE_URL"], env=env)
        verify_engine_target(engine, env=env)
        mock_create_engine.assert_called_once()

    conn = _mock_connection()
    db_name, db_user, run_id = assert_authorized_test_database(conn, env=env)
    assert (db_name, db_user, run_id) == (
        "synthetic_isolated_db",
        "isolated_tester",
        "run-hu071a-20261210-001",
    )


# ---------------------------------------------------------------------------
# 9. Derived engine protection
# ---------------------------------------------------------------------------


def test_derived_engine_rejects_unsafe_base_before_create_engine():
    env = _valid_env()
    unsafe_base = SimpleNamespace(
        url=make_url("postgresql://isolated_tester:synthetic_pass@127.0.0.1:55432/metricasg_db")
    )
    with patch("tests.postgres_test_guard.create_engine") as mock_create_engine:
        with pytest.raises(PostgresTestGuardError, match="protected database"):
            create_guarded_derived_engine(unsafe_base, env=env)
        mock_create_engine.assert_not_called()


@patch("tests.postgres_test_guard.event.listen")
def test_derived_engine_disposes_if_runtime_identity_fails(mock_listen):
    env = _valid_env()
    safe_base = SimpleNamespace(url=make_url(env["TEST_DATABASE_URL"]))
    mock_derived = MagicMock()
    mock_derived.url = safe_base.url

    with patch("tests.postgres_test_guard.create_engine", return_value=mock_derived):
        with patch(
            "tests.postgres_test_guard.verify_engine_identity",
            side_effect=PostgresTestGuardError("identity mismatch"),
        ):
            with pytest.raises(PostgresTestGuardError, match="identity mismatch"):
                create_guarded_derived_engine(safe_base, env=env)
    mock_derived.dispose.assert_called_once()


@patch("tests.postgres_test_guard.event.listen")
def test_derived_engine_succeeds_for_valid_target(mock_listen):
    env = _valid_env()
    safe_base = SimpleNamespace(url=make_url(env["TEST_DATABASE_URL"]))
    mock_derived = MagicMock()
    mock_derived.url = safe_base.url

    with patch("tests.postgres_test_guard.create_engine", return_value=mock_derived):
        with patch("tests.postgres_test_guard.verify_engine_identity") as mock_verify:
            result = create_guarded_derived_engine(
                safe_base,
                env=env,
                connect_args={"options": "-csearch_path=test_ai_schema"},
            )
    assert result is mock_derived
    mock_verify.assert_called_once_with(mock_derived, env=env)
    mock_derived.dispose.assert_not_called()



# HU-071.A-B2.4: additional hardening coverage.

@pytest.mark.parametrize(
    "kwargs",
    [
        {"creator": lambda: None},
        {"verify_identity": False},
        {"connect_args": {"host": "unexpected"}},
        {"connect_args": {"hostaddr": "127.0.0.1"}},
        {"connect_args": {"dbname": "metricasg_db"}},
        {"connect_args": {"user": "unexpected"}},
        {"connect_args": {"port": 5432}},
        {"connect_args": {"service": "unexpected"}},
        {"connect_args": {"options": "-c role=postgres"}},
    ],
)
def test_hardening_rejects_engine_argument_bypasses(kwargs):
    env = _valid_env()

    with patch("tests.postgres_test_guard.create_engine") as factory:
        with pytest.raises(PostgresTestGuardError):
            create_guarded_engine(
                env["TEST_DATABASE_URL"], env=env, **kwargs
            )
        factory.assert_not_called()


def test_hardening_rejects_unexpected_runtime_port():
    with pytest.raises(PostgresTestGuardError, match="port"):
        assert_authorized_test_database(
            _mock_connection(server_port=5432),
            env=_valid_env(),
        )


def test_hardening_rejects_unapproved_url_options():
    env = _valid_env()
    env["TEST_DATABASE_URL"] += "?options=-crole=postgres"

    with pytest.raises(PostgresTestGuardError):
        validate_test_environment(env=env)


def test_hardening_registers_physical_connection_guards():
    from tests.postgres_test_guard import install_connection_guard

    env = _valid_env()
    engine = MagicMock()
    engine.url = make_url(env["TEST_DATABASE_URL"])

    with patch("tests.postgres_test_guard.event.listen") as listener:
        install_connection_guard(engine, env=env)

    assert listener.call_count == 2

    registered = {
        call.args[1]: call.args[2]
        for call in listener.call_args_list
    }

    assert set(registered) == {"connect", "do_connect"}

    dbapi = MagicMock()
    cursor = dbapi.cursor.return_value
    cursor.fetchone.side_effect = [
        ("synthetic_isolated_db", "isolated_tester", 55432),
        (env["TEST_DB_RUN_ID"],),
    ]

    registered["connect"](dbapi, MagicMock())

    cursor.close.assert_called_once()
    dbapi.rollback.assert_called_once()


@pytest.mark.parametrize(
    "identity, marker",
    [
        (("wrong_db", "isolated_tester", 55432), "valid"),
        (("synthetic_isolated_db", "wrong_user", 55432), "valid"),
        (("synthetic_isolated_db", "isolated_tester", 5432), "valid"),
        (("synthetic_isolated_db", "isolated_tester", None), "valid"),
        (("synthetic_isolated_db", "isolated_tester", 55432), "wrong"),
        (("synthetic_isolated_db", "isolated_tester", 55432), None),
    ],
)
def test_hardening_rejects_wrong_physical_connection(identity, marker):
    from tests.postgres_test_guard import _verify_dbapi_connection

    config = validate_test_environment(env=_valid_env())
    dbapi = MagicMock()
    cursor = dbapi.cursor.return_value
    cursor.fetchone.side_effect = [
        identity,
        None if marker is None else (marker,),
    ]

    with pytest.raises(PostgresTestGuardError):
        _verify_dbapi_connection(dbapi, config)

    cursor.close.assert_called_once()
    dbapi.rollback.assert_called_once()


def test_hardening_rejects_changed_environment_before_connect():
    from tests.postgres_test_guard import install_connection_guard

    env = _valid_env()
    engine = MagicMock()
    engine.url = make_url(env["TEST_DATABASE_URL"])

    with patch("tests.postgres_test_guard.event.listen") as listener:
        install_connection_guard(engine, env=env)

    before_connect = next(
        call.args[2]
        for call in listener.call_args_list
        if call.args[1] == "do_connect"
    )

    env["TEST_DB_RUN_ID"] = "different-run"

    with pytest.raises(PostgresTestGuardError):
        before_connect(None, None, [], {})


def test_hardening_preserves_existing_ai_schema_options():
    from tests.postgres_test_guard import _validate_engine_kwargs

    _validate_engine_kwargs({
        "connect_args": {
            "options": (
                "-csearch_path=test_ai_generation_abcdef "
                "-c lock_timeout=10000 "
                "-c statement_timeout=20000"
            )
        }
    })

    _validate_engine_kwargs({
        "connect_args": {
            "options": "-csearch_path=test_ai_review_abcdef"
        }
    })


def _valid_migration_env(**overrides: str) -> dict[str, str]:
    mig_url = (
        "postgresql://isolated_migrator:synthetic_pass@"
        "127.0.0.1:55432/synthetic_isolated_migration"
    )
    env = _valid_env()
    env.update({
        "MIGRATION_DATABASE_URL": mig_url,
        "MIGRATION_DB_EXPECTED_HOST": "127.0.0.1",
        "MIGRATION_DB_EXPECTED_PORT": "55432",
        "MIGRATION_DB_EXPECTED_NAME": "synthetic_isolated_migration",
        "MIGRATION_DB_EXPECTED_USER": "isolated_migrator",
        "MIGRATION_DB_RUN_ID": "run-mig-001",
    })
    env.update(overrides)
    return env


def test_migration_guard_rejects_missing_configuration():
    env = _valid_env()
    with pytest.raises(PostgresTestGuardError, match="MIGRATION_DATABASE_URL"):
        validate_migration_environment(env)


def test_migration_guard_rejects_same_db_as_general_db():
    same_url = (
        "postgresql://isolated_migrator:synthetic_pass@"
        "127.0.0.1:55432/synthetic_isolated_db"
    )
    env = _valid_migration_env(
        MIGRATION_DATABASE_URL=same_url,
        MIGRATION_DB_EXPECTED_NAME="synthetic_isolated_db",
    )
    with pytest.raises(PostgresTestGuardError, match="TEST_DB_EXPECTED_NAME"):
        validate_migration_environment(env)


def test_migration_guard_rejects_same_role_as_general_db():
    same_role_url = (
        "postgresql://isolated_tester:synthetic_pass@"
        "127.0.0.1:55432/synthetic_isolated_migration"
    )
    env = _valid_migration_env(
        MIGRATION_DATABASE_URL=same_role_url,
        MIGRATION_DB_EXPECTED_USER="isolated_tester",
    )
    with pytest.raises(PostgresTestGuardError, match="TEST_DB_EXPECTED_USER"):
        validate_migration_environment(env)


@pytest.mark.parametrize("protected_db", sorted(PROTECTED_DATABASE_NAMES))
def test_migration_guard_rejects_protected_or_unauthorized_targets(protected_db):
    bad_url = (
        f"postgresql://isolated_migrator:synthetic_pass@"
        f"127.0.0.1:55432/{protected_db}"
    )
    env = _valid_migration_env(
        MIGRATION_DATABASE_URL=bad_url,
        MIGRATION_DB_EXPECTED_NAME=protected_db,
    )
    with pytest.raises(PostgresTestGuardError, match="protected database"):
        validate_migration_environment(env)


def test_migration_guard_rejects_non_migration_environment_tag():
    env = _valid_migration_env()
    conn = MagicMock()
    conn.execute.side_effect = [
        SimpleNamespace(
            one=lambda: ("synthetic_isolated_migration", "isolated_migrator", 55432)
        ),
        SimpleNamespace(
            one_or_none=lambda: ("run-mig-001", "github_actions_ci")
        ),
    ]
    with pytest.raises(PostgresTestGuardError, match="not authorized for migration"):
        assert_authorized_migration_database(conn, env=env)


def test_conftest_migration_marker_guard_rejects_wrong_marker():
    from tests.postgres_test_guard import assert_migration_marker_selected

    with pytest.raises(PostgresTestGuardError, match="-m migration"):
        assert_migration_marker_selected("not migration")

    with pytest.raises(PostgresTestGuardError, match="-m migration"):
        assert_migration_marker_selected("")

    assert_migration_marker_selected("migration")
