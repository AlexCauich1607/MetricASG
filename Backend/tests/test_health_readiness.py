"""Readiness contract: real SQL reads, isolated in-memory databases, no migrations."""
from unittest.mock import MagicMock

import pytest
from fastapi.testclient import TestClient
from sqlalchemy import create_engine, text
from sqlalchemy.exc import OperationalError
from sqlalchemy.orm import sessionmaker
from alembic.util.exc import CommandError

from app import main
from app.database import readiness


@pytest.mark.parametrize("revisions,expected_status", [
    (("head-a",), 200),
    (None, 503),
    ((), 503),
    (("old",), 503),
    (("unknown",), 503),
    (("head-a", "unknown"), 503),
])
def test_revision_contract(monkeypatch, revisions, expected_status):
    from sqlalchemy.pool import StaticPool
    engine = create_engine("sqlite://", connect_args={"check_same_thread": False}, poolclass=StaticPool)
    try:
        with engine.begin() as connection:
            if revisions is not None:
                connection.execute(text("CREATE TABLE alembic_version (version_num VARCHAR(32) PRIMARY KEY)"))
                for revision in revisions:
                    connection.execute(text("INSERT INTO alembic_version VALUES (:rev)"), {"rev": revision})
        monkeypatch.setattr(readiness, "expected_heads", lambda: frozenset({"head-a"}))
        monkeypatch.setattr(main, "SessionLocal", sessionmaker(bind=engine))
        with TestClient(main.app) as client:
            response = client.get("/health/ready")
            assert response.status_code == expected_status
            assert client.get("/health").status_code == 200
            if expected_status == 200:
                assert response.json() == {"status": "ready", "database": "ok"}
            else:
                assert response.json() == {"status": "not_ready", "database": "ok", "schema": "not_current"}
    finally:
        engine.dispose()


def test_database_unavailable(monkeypatch):
    session = MagicMock()
    session.__enter__.return_value.connection.side_effect = OperationalError("SELECT 1", {}, Exception("private detail"))
    monkeypatch.setattr(main, "SessionLocal", lambda: session)
    with TestClient(main.app) as client:
        response = client.get("/health/ready")
        assert response.status_code == 503
        assert response.json() == {"status": "not_ready", "database": "unavailable"}
        assert client.get("/health").status_code == 200
    session.__exit__.assert_called_once()


def test_missing_migration_graph(monkeypatch):
    session = MagicMock()
    monkeypatch.setattr(main, "SessionLocal", lambda: session)
    def fail():
        raise CommandError("private path")
    monkeypatch.setattr(readiness, "expected_heads", fail)
    with TestClient(main.app) as client:
        response = client.get("/health/ready")
        assert response.status_code == 503
        assert response.json() == {"status": "not_ready", "schema": "unavailable"}
    session.__exit__.assert_called_once()


def test_packaged_graph_is_nonempty():
    assert readiness.expected_heads()
