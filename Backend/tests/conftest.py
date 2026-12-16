import base64
import importlib
import os
import pkgutil

import pytest
from fastapi.testclient import TestClient
from sqlalchemy.orm import sessionmaker

from tests.postgres_test_guard import (
    PostgresTestGuardError,
    assert_app_settings_match_test_target,
    assert_migration_marker_selected,
    create_guarded_engine,
    install_connection_guard,
    validate_migration_environment,
    validate_test_environment,
    verify_engine_identity,
)

# Validate explicit isolated PostgreSQL configuration before importing app.*
# (app.database.database creates an engine from settings.database_url on import).
_TEST_DB_CONFIG = validate_test_environment()

from app.core.config import settings

if not settings.outbox_encryption_key.strip():
    settings.outbox_encryption_key = base64.b64encode(os.urandom(32)).decode("ascii")

assert_app_settings_match_test_target(settings.database_url)

from app.database.database import engine as application_engine, get_db

install_connection_guard(application_engine)

from app.main import app

# Register SQLAlchemy models before mapper configuration
import app.models as models_package

for module_info in pkgutil.iter_modules(models_package.__path__):
    if module_info.name.endswith("_model"):
        importlib.import_module(
            f"app.models.{module_info.name}"
        )


TEST_DATABASE_URL = _TEST_DB_CONFIG.test_database_url


engine = create_guarded_engine(
    TEST_DATABASE_URL
)

TestingSessionLocal = sessionmaker(
    bind=engine,
    autoflush=False,
    autocommit=False,
)


@pytest.fixture(scope="session", autouse=True)
def _verify_test_database_identity():
    verify_engine_identity(engine)
    verify_engine_identity(application_engine)


@pytest.fixture
def db_session():
    connection = engine.connect()
    transaction = connection.begin()

    db = TestingSessionLocal(
        bind=connection,
        join_transaction_mode="create_savepoint",
    )

    try:
        yield db
    finally:
        db.close()
        transaction.rollback()
        connection.close()


@pytest.fixture
def client(db_session):
    def override_get_db():
        try:
            yield db_session
        finally:
            pass

    app.dependency_overrides[get_db] = override_get_db

    with TestClient(app) as test_client:
        yield test_client

    app.dependency_overrides.clear()


@pytest.fixture
def independent_db_connections():
    with engine.connect() as first_connection:
        with engine.connect() as second_connection:
            yield first_connection, second_connection


def pytest_runtest_setup(item):
    if item.get_closest_marker("migration") is not None:
        assert_migration_marker_selected(item.config.getoption("-m"))
        validate_migration_environment()
