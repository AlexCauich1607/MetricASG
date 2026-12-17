"""Read-only schema readiness using the migration graph shipped with the API."""
from pathlib import Path

from alembic.config import Config
from alembic.runtime.migration import MigrationContext
from alembic.script import ScriptDirectory
from sqlalchemy import text


def expected_heads() -> frozenset[str]:
    config = Config(str(Path(__file__).resolve().parents[2] / "alembic.ini"))
    return frozenset(ScriptDirectory.from_config(config).get_heads())


def schema_is_current(connection) -> bool:
    connection.execute(text("SELECT 1"))
    expected = expected_heads()
    actual = frozenset(MigrationContext.configure(connection).get_current_heads())
    return bool(expected) and actual == expected
