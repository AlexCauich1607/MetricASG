"""Guard and isolation helpers for PostgreSQL integration tests."""

from __future__ import annotations

import os
import re
from dataclasses import dataclass
from typing import Any, Mapping

from sqlalchemy import create_engine, event, text
from sqlalchemy.engine import Connection, Engine, URL, make_url
from sqlalchemy.exc import ArgumentError, SQLAlchemyError
from sqlalchemy.orm import Session


class PostgresTestGuardError(RuntimeError):
    """Raised when PostgreSQL test configuration or identity is unsafe."""


PROTECTED_DATABASE_NAMES: frozenset[str] = frozenset(
    {
        "metricasg_db",
        "metricasg_test_db",
        "metricasg_estab_b",
        "postgres",
        "template0",
        "template1",
    }
)

REQUIRED_TEST_ENV_VARS: tuple[str, ...] = (
    "DATABASE_URL",
    "TEST_DATABASE_URL",
    "TEST_DB_EXPECTED_HOST",
    "TEST_DB_EXPECTED_PORT",
    "TEST_DB_EXPECTED_NAME",
    "TEST_DB_EXPECTED_USER",
    "TEST_DB_RUN_ID",
)

REQUIRED_MIGRATION_ENV_VARS: tuple[str, ...] = (
    "MIGRATION_DATABASE_URL",
    "MIGRATION_DB_EXPECTED_HOST",
    "MIGRATION_DB_EXPECTED_PORT",
    "MIGRATION_DB_EXPECTED_NAME",
    "MIGRATION_DB_EXPECTED_USER",
    "MIGRATION_DB_RUN_ID",
)

FORBIDDEN_PG_OVERRIDE_ENV_VARS: tuple[str, ...] = (
    "PGHOST",
    "PGHOSTADDR",
    "PGPORT",
    "PGDATABASE",
    "PGUSER",
    "PGSERVICE",
    "PGSERVICEFILE",
    "PGSYSCONFDIR",
    "PGPASSFILE",
)

FORBIDDEN_URL_QUERY_KEYS: frozenset[str] = frozenset(
    {
        "host",
        "hostaddr",
        "port",
        "dbname",
        "user",
        "service",
        "servicefile",
        "passfile",
    }
)

FORBIDDEN_TCP_HOSTS: frozenset[str] = frozenset(
    {
        "0.0.0.0",
        "::",
        "[::]",
    }
)

GUARD_MARKER_TABLE = "public._test_environment_guard"


@dataclass(frozen=True)
class ExpectedTestDatabaseConfig:
    """Validated explicit configuration for isolated PostgreSQL tests."""

    database_url: str
    test_database_url: str
    expected_host: str
    expected_port: int
    expected_name: str
    expected_user: str
    run_id: str


def _resolve_env(env: Mapping[str, str] | None) -> Mapping[str, str]:
    return os.environ if env is None else env


def _require_non_empty(env: Mapping[str, str], key: str) -> str:
    raw = env.get(key)
    if raw is None or not str(raw).strip():
        raise PostgresTestGuardError(
            f"Missing or empty required test environment variable: {key}"
        )
    return str(raw).strip()


def _validate_tcp_host(host: str | None, source: str) -> str:
    if host is None or not str(host).strip():
        raise PostgresTestGuardError(
            f"{source} must specify an explicit TCP host"
        )
    normalized = str(host).strip()
    if normalized.startswith("/") or "\\" in normalized:
        raise PostgresTestGuardError(
            f"{source} must use TCP, not a Unix domain socket path"
        )
    if "," in normalized:
        raise PostgresTestGuardError(
            f"{source} must specify a single TCP host, not a host list"
        )
    if normalized.lower() in FORBIDDEN_TCP_HOSTS:
        raise PostgresTestGuardError(
            f"{source} specifies a forbidden wildcard host: {normalized}"
        )
    return normalized


def _validate_database_name(db_name: str | None, source: str) -> str:
    if db_name is None or not str(db_name).strip():
        raise PostgresTestGuardError(
            f"{source} must specify a non-empty database name"
        )
    normalized = str(db_name).strip()
    if normalized.lower() in PROTECTED_DATABASE_NAMES:
        raise PostgresTestGuardError(
            f"{source} targets protected database '{normalized}'"
        )
    return normalized


def _parse_and_validate_url(
    raw_url: str | URL,
    *,
    source: str,
    config: ExpectedTestDatabaseConfig,
) -> URL:
    if isinstance(raw_url, URL):
        url = raw_url
    else:
        try:
            url = make_url(raw_url)
        except (ArgumentError, ValueError, TypeError) as exc:
            raise PostgresTestGuardError(
                f"{source} is not a valid SQLAlchemy database URL"
            ) from exc

    driver = (url.drivername or "").strip().lower()
    if driver != "postgresql" and not driver.startswith("postgresql+"):
        raise PostgresTestGuardError(
            f"{source} must use a PostgreSQL driver, got '{url.drivername}'"
        )

    query_keys = {str(key).strip().lower() for key in url.query.keys()}
    forbidden_keys = sorted(query_keys & FORBIDDEN_URL_QUERY_KEYS)
    if forbidden_keys:
        raise PostgresTestGuardError(
            f"{source} contains forbidden connection override parameters: "
            f"{', '.join(forbidden_keys)}"
        )

    if query_keys:
        raise PostgresTestGuardError(
            f"{source} contains unsupported URL query parameters"
        )

    host = _validate_tcp_host(url.host, source)
    if url.port is None or not (1 <= int(url.port) <= 65535):
        raise PostgresTestGuardError(
            f"{source} must specify an explicit TCP port in 1..65535"
        )
    port = int(url.port)

    db_name = _validate_database_name(url.database, source)
    if url.username is None or not str(url.username).strip():
        raise PostgresTestGuardError(
            f"{source} must specify an explicit database user"
        )
    username = str(url.username).strip()

    if host.lower() != config.expected_host.lower():
        raise PostgresTestGuardError(
            f"{source} host '{host}' does not match "
            f"TEST_DB_EXPECTED_HOST '{config.expected_host}'"
        )
    if port != config.expected_port:
        raise PostgresTestGuardError(
            f"{source} port '{port}' does not match "
            f"TEST_DB_EXPECTED_PORT '{config.expected_port}'"
        )
    if db_name != config.expected_name:
        raise PostgresTestGuardError(
            f"{source} database '{db_name}' does not match "
            f"TEST_DB_EXPECTED_NAME '{config.expected_name}'"
        )
    if username != config.expected_user:
        raise PostgresTestGuardError(
            f"{source} user '{username}' does not match "
            f"TEST_DB_EXPECTED_USER '{config.expected_user}'"
        )

    return url


def load_expected_test_config(
    env: Mapping[str, str] | None = None,
) -> ExpectedTestDatabaseConfig:
    """Validate environment variables and return the expected test DB config."""
    resolved_env = _resolve_env(env)

    present_pg_overrides = [
        key for key in FORBIDDEN_PG_OVERRIDE_ENV_VARS if key in resolved_env
    ]
    if present_pg_overrides:
        raise PostgresTestGuardError(
            "Forbidden libpq PG* override variables present in environment: "
            f"{', '.join(present_pg_overrides)}"
        )

    values = {
        key: _require_non_empty(resolved_env, key)
        for key in REQUIRED_TEST_ENV_VARS
    }

    expected_host = _validate_tcp_host(
        values["TEST_DB_EXPECTED_HOST"], "TEST_DB_EXPECTED_HOST"
    )
    try:
        expected_port = int(values["TEST_DB_EXPECTED_PORT"])
    except ValueError as exc:
        raise PostgresTestGuardError(
            "TEST_DB_EXPECTED_PORT must be a valid integer"
        ) from exc

    if not (1 <= expected_port <= 65535):
        raise PostgresTestGuardError(
            "TEST_DB_EXPECTED_PORT must be between 1 and 65535"
        )

    expected_name = _validate_database_name(
        values["TEST_DB_EXPECTED_NAME"], "TEST_DB_EXPECTED_NAME"
    )
    expected_user = values["TEST_DB_EXPECTED_USER"]

    config = ExpectedTestDatabaseConfig(
        database_url=values["DATABASE_URL"],
        test_database_url=values["TEST_DATABASE_URL"],
        expected_host=expected_host,
        expected_port=expected_port,
        expected_name=expected_name,
        expected_user=expected_user,
        run_id=values["TEST_DB_RUN_ID"],
    )

    test_url = _parse_and_validate_url(
        config.test_database_url,
        source="TEST_DATABASE_URL",
        config=config,
    )
    app_url = _parse_and_validate_url(
        config.database_url,
        source="DATABASE_URL",
        config=config,
    )

    if (
        (app_url.host or "").strip().lower(),
        app_url.port,
        app_url.database,
        app_url.username,
    ) != (
        (test_url.host or "").strip().lower(),
        test_url.port,
        test_url.database,
        test_url.username,
    ):
        raise PostgresTestGuardError(
            "DATABASE_URL and TEST_DATABASE_URL must target the exact same "
            "authorized PostgreSQL instance, database, and user"
        )

    return config


def validate_test_environment(
    env: Mapping[str, str] | None = None,
) -> ExpectedTestDatabaseConfig:
    """Validate test DB configuration before importing app DB components."""
    return load_expected_test_config(env=env)


def assert_app_settings_match_test_target(
    app_database_url: str,
    env: Mapping[str, str] | None = None,
) -> ExpectedTestDatabaseConfig:
    """Ensure app.core.config.settings.database_url matches the authorized target."""
    config = load_expected_test_config(env=env)
    _parse_and_validate_url(
        app_database_url,
        source="settings.database_url",
        config=config,
    )
    return config


def verify_engine_target(
    engine: Engine,
    env: Mapping[str, str] | None = None,
) -> ExpectedTestDatabaseConfig:
    """Verify an existing SQLAlchemy engine targets the authorized test DB."""
    config = load_expected_test_config(env=env)
    _parse_and_validate_url(
        engine.url,
        source="engine.url",
        config=config,
    )
    return config


def assert_authorized_test_database(
    db_or_connection: Connection | Session,
    env: Mapping[str, str] | None = None,
) -> tuple[str, str, str]:
    """Verify live PostgreSQL database, user, TCP transport, and run marker."""
    config = load_expected_test_config(env=env)

    identity_row = db_or_connection.execute(
        text("SELECT current_database(), current_user, inet_server_port()")
    ).one()
    current_db, current_user, server_port = identity_row

    _validate_database_name(current_db, "current_database()")
    if current_db != config.expected_name:
        raise PostgresTestGuardError(
            f"Connected database '{current_db}' does not match "
            f"TEST_DB_EXPECTED_NAME '{config.expected_name}'"
        )
    if current_user != config.expected_user:
        raise PostgresTestGuardError(
            f"Connected user '{current_user}' does not match "
            f"TEST_DB_EXPECTED_USER '{config.expected_user}'"
        )
    if server_port is None:
        raise PostgresTestGuardError(
            "PostgreSQL connection is not using TCP transport "
            "(inet_server_port() returned NULL)"
        )

    if server_port != config.expected_port:
        raise PostgresTestGuardError(
            "Connected PostgreSQL TCP port does not match expected port"
        )

    try:
        marker_run_id = db_or_connection.execute(
            text(f"SELECT run_id FROM {GUARD_MARKER_TABLE} WHERE id = 1")
        ).scalar_one_or_none()
    except SQLAlchemyError as exc:
        raise PostgresTestGuardError(
            f"Missing or unreadable {GUARD_MARKER_TABLE}; pytest will not "
            "auto-authorize an unprovisioned database"
        ) from exc

    if marker_run_id is None or marker_run_id != config.run_id:
        raise PostgresTestGuardError(
            f"PostgreSQL run marker in {GUARD_MARKER_TABLE} does not match "
            "TEST_DB_RUN_ID"
        )

    return current_db, current_user, marker_run_id


def verify_engine_identity(
    engine: Engine,
    env: Mapping[str, str] | None = None,
) -> tuple[str, str, str]:
    """Verify both static URL target and live PostgreSQL identity of an engine."""
    verify_engine_target(engine, env=env)
    with engine.connect() as connection:
        return assert_authorized_test_database(connection, env=env)



def _verify_dbapi_connection(
    dbapi_connection,
    config: ExpectedTestDatabaseConfig,
) -> None:
    """Validate a new physical connection before releasing it to the pool."""
    cursor = None

    try:
        cursor = dbapi_connection.cursor()

        cursor.execute(
            "SELECT current_database(), current_user, inet_server_port()"
        )
        identity = cursor.fetchone()

        expected = (
            config.expected_name,
            config.expected_user,
            config.expected_port,
        )

        if identity is None or tuple(identity) != expected:
            raise PostgresTestGuardError(
                "Unexpected physical PostgreSQL connection identity"
            )

        cursor.execute(
            f"SELECT run_id FROM {GUARD_MARKER_TABLE} WHERE id = 1"
        )
        marker = cursor.fetchone()

        if marker is None or marker[0] != config.run_id:
            raise PostgresTestGuardError(
                "Unexpected physical PostgreSQL connection run marker"
            )

    except PostgresTestGuardError:
        raise
    except Exception as exc:
        raise PostgresTestGuardError(
            "Unable to verify physical PostgreSQL connection identity"
        ) from exc
    finally:
        try:
            if cursor is not None:
                cursor.close()
        finally:
            dbapi_connection.rollback()


def install_connection_guard(
    engine: Engine,
    *,
    env: Mapping[str, str] | None = None,
) -> Engine:
    """Install guards before an engine is used by integration tests."""
    config = verify_engine_target(engine, env=env)

    def before_connect(dialect, connection_record, cargs, cparams):
        current = load_expected_test_config(env=env)
        if current != config:
            raise PostgresTestGuardError(
                "Test database configuration changed after engine creation"
            )

    def on_connect(dbapi_connection, connection_record):
        _verify_dbapi_connection(dbapi_connection, config)

    event.listen(engine, "do_connect", before_connect)
    event.listen(engine, "connect", on_connect, insert=True)

    return engine


def _validate_engine_kwargs(kwargs: Mapping[str, Any]) -> None:
    """Allow only the connection options needed by existing test suites."""
    if set(kwargs) - {"connect_args"}:
        raise PostgresTestGuardError(
            "Unsupported engine creation arguments"
        )

    if "connect_args" not in kwargs:
        return

    args = kwargs["connect_args"]

    if not isinstance(args, Mapping) or set(args) - {"options"}:
        raise PostgresTestGuardError(
            "Unsupported PostgreSQL connection arguments"
        )

    if "options" not in args:
        return

    options = args["options"]

    if not isinstance(options, str):
        raise PostgresTestGuardError(
            "Invalid PostgreSQL session options"
        )

    pattern = (
        r"-csearch_path=test_ai_[a-zA-Z0-9_]+"
        r"(?: -c lock_timeout=[0-9]+)?"
        r"(?: -c statement_timeout=[0-9]+)?"
    )

    if re.fullmatch(pattern, options) is None:
        raise PostgresTestGuardError(
            "Unsupported PostgreSQL session options"
        )


def create_guarded_engine(
    url: str | URL,
    *,
    env: Mapping[str, str] | None = None,
    **create_engine_kwargs: Any,
) -> Engine:
    """Create a SQLAlchemy engine only after validating the test target."""
    config = load_expected_test_config(env=env)
    validated_url = _parse_and_validate_url(
        url,
        source="create_guarded_engine.url",
        config=config,
    )
    _validate_engine_kwargs(create_engine_kwargs)
    engine = create_engine(validated_url, **create_engine_kwargs)
    try:
        return install_connection_guard(engine, env=env)
    except Exception:
        engine.dispose()
        raise


def create_guarded_derived_engine(
    base_engine: Engine,
    *,
    env: Mapping[str, str] | None = None,
    **create_engine_kwargs: Any,
) -> Engine:
    """Create and verify a derived engine (e.g. isolated AI schema engine)."""
    verify_engine_target(base_engine, env=env)
    derived_engine = create_guarded_engine(
        base_engine.url,
        env=env,
        **create_engine_kwargs,
    )
    try:
        verify_engine_identity(derived_engine, env=env)
    except Exception:
        derived_engine.dispose()
        raise
    return derived_engine


def _assert_migration_isolated_from_general_db(
    migration_url: URL,
    migration_config: ExpectedTestDatabaseConfig,
    resolved_env: Mapping[str, str],
) -> None:
    """Ensure migration target DB and role are strictly distinct from general DB."""
    general_name = (resolved_env.get("TEST_DB_EXPECTED_NAME") or "").strip()
    general_user = (resolved_env.get("TEST_DB_EXPECTED_USER") or "").strip()

    if general_name and general_name == migration_config.expected_name:
        raise PostgresTestGuardError(
            "MIGRATION_DB_EXPECTED_NAME must differ from TEST_DB_EXPECTED_NAME"
        )
    if general_user and general_user == migration_config.expected_user:
        raise PostgresTestGuardError(
            "MIGRATION_DB_EXPECTED_USER must differ from TEST_DB_EXPECTED_USER"
        )

    for key in ("DATABASE_URL", "TEST_DATABASE_URL"):
        raw_general = (resolved_env.get(key) or "").strip()
        if not raw_general:
            continue
        try:
            general_url = make_url(raw_general)
        except (ArgumentError, ValueError, TypeError):
            continue
        if (general_url.database or "").strip() == migration_config.expected_name:
            raise PostgresTestGuardError(
                f"MIGRATION_DATABASE_URL must not target the same database as {key}"
            )
        if (general_url.username or "").strip() == migration_config.expected_user:
            raise PostgresTestGuardError(
                f"MIGRATION_DATABASE_URL must not use the same role as {key}"
            )
        if (
            (general_url.host or "").strip().lower(),
            general_url.port,
            general_url.database,
        ) == (
            (migration_url.host or "").strip().lower(),
            migration_url.port,
            migration_url.database,
        ):
            raise PostgresTestGuardError(
                f"MIGRATION_DATABASE_URL must not match {key}"
            )


def load_expected_migration_config(
    env: Mapping[str, str] | None = None,
) -> ExpectedTestDatabaseConfig:
    """Validate explicit configuration for the isolated migration test database."""
    resolved_env = _resolve_env(env)

    present_pg_overrides = [
        key for key in FORBIDDEN_PG_OVERRIDE_ENV_VARS if key in resolved_env
    ]
    if present_pg_overrides:
        raise PostgresTestGuardError(
            "Forbidden libpq PG* override variables present in environment: "
            f"{', '.join(present_pg_overrides)}"
        )

    values = {
        key: _require_non_empty(resolved_env, key)
        for key in REQUIRED_MIGRATION_ENV_VARS
    }

    expected_host = _validate_tcp_host(
        values["MIGRATION_DB_EXPECTED_HOST"], "MIGRATION_DB_EXPECTED_HOST"
    )
    try:
        expected_port = int(values["MIGRATION_DB_EXPECTED_PORT"])
    except ValueError as exc:
        raise PostgresTestGuardError(
            "MIGRATION_DB_EXPECTED_PORT must be a valid integer"
        ) from exc

    if not (1 <= expected_port <= 65535):
        raise PostgresTestGuardError(
            "MIGRATION_DB_EXPECTED_PORT must be between 1 and 65535"
        )

    expected_name = _validate_database_name(
        values["MIGRATION_DB_EXPECTED_NAME"], "MIGRATION_DB_EXPECTED_NAME"
    )
    expected_user = values["MIGRATION_DB_EXPECTED_USER"]

    config = ExpectedTestDatabaseConfig(
        database_url=values["MIGRATION_DATABASE_URL"],
        test_database_url=values["MIGRATION_DATABASE_URL"],
        expected_host=expected_host,
        expected_port=expected_port,
        expected_name=expected_name,
        expected_user=expected_user,
        run_id=values["MIGRATION_DB_RUN_ID"],
    )

    migration_url = _parse_and_validate_url(
        config.test_database_url,
        source="MIGRATION_DATABASE_URL",
        config=config,
    )
    _assert_migration_isolated_from_general_db(
        migration_url, config, resolved_env
    )
    return config


def validate_migration_environment(
    env: Mapping[str, str] | None = None,
) -> ExpectedTestDatabaseConfig:
    """Validate isolated migration DB configuration before DDL operations."""
    return load_expected_migration_config(env=env)


def assert_authorized_migration_database(
    db_or_connection: Connection | Session,
    env: Mapping[str, str] | None = None,
) -> tuple[str, str, str]:
    """Verify live PostgreSQL migration DB, role, TCP transport, and marker."""
    config = load_expected_migration_config(env=env)

    identity_row = db_or_connection.execute(
        text("SELECT current_database(), current_user, inet_server_port()")
    ).one()
    current_db, current_user, server_port = identity_row

    _validate_database_name(current_db, "current_database()")
    if current_db != config.expected_name:
        raise PostgresTestGuardError(
            f"Connected database '{current_db}' does not match "
            f"MIGRATION_DB_EXPECTED_NAME '{config.expected_name}'"
        )
    if current_user != config.expected_user:
        raise PostgresTestGuardError(
            f"Connected user '{current_user}' does not match "
            f"MIGRATION_DB_EXPECTED_USER '{config.expected_user}'"
        )
    if server_port is None or server_port != config.expected_port:
        raise PostgresTestGuardError(
            "Connected PostgreSQL TCP port does not match expected migration port"
        )

    try:
        marker_row = db_or_connection.execute(
            text(
                f"SELECT run_id, environment_tag FROM {GUARD_MARKER_TABLE} WHERE id = 1"
            )
        ).one_or_none()
    except SQLAlchemyError as exc:
        raise PostgresTestGuardError(
            f"Missing or unreadable {GUARD_MARKER_TABLE} on migration database"
        ) from exc

    if marker_row is None or marker_row[0] != config.run_id:
        raise PostgresTestGuardError(
            f"PostgreSQL run marker in {GUARD_MARKER_TABLE} does not match "
            "MIGRATION_DB_RUN_ID"
        )
    if "migration" not in str(marker_row[1]).lower():
        raise PostgresTestGuardError(
            f"PostgreSQL environment_tag '{marker_row[1]}' is not authorized "
            "for migration tests"
        )

    return current_db, current_user, marker_row[0]


def verify_migration_engine_identity(
    engine: Engine,
    env: Mapping[str, str] | None = None,
) -> tuple[str, str, str]:
    """Verify static URL target and live identity of a migration engine."""
    config = load_expected_migration_config(env=env)
    _parse_and_validate_url(
        engine.url,
        source="migration_engine.url",
        config=config,
    )
    with engine.connect() as connection:
        return assert_authorized_migration_database(connection, env=env)


def create_guarded_migration_engine(
    url: str | URL,
    *,
    env: Mapping[str, str] | None = None,
    **create_engine_kwargs: Any,
) -> Engine:
    """Create a SQLAlchemy engine only after validating the migration target."""
    config = load_expected_migration_config(env=env)
    validated_url = _parse_and_validate_url(
        url,
        source="create_guarded_migration_engine.url",
        config=config,
    )
    _validate_engine_kwargs(create_engine_kwargs)
    engine = create_engine(validated_url, **create_engine_kwargs)
    try:
        verify_migration_engine_identity(engine, env=env)
    except Exception:
        engine.dispose()
        raise
    return engine


def assert_migration_marker_selected(markexpr: str | None) -> None:
    """Require @pytest.mark.migration tests to run only with `-m migration`."""
    normalized = (markexpr or "").strip()
    if normalized != "migration":
        raise PostgresTestGuardError(
            "Tests marked @pytest.mark.migration must run exclusively with -m migration"
        )
