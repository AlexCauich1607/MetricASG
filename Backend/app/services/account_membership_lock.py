from sqlalchemy import text
from sqlalchemy.orm import Session


def lock_account_membership_changes(db: Session) -> None:
    """Serialize account/membership invariant checks until transaction end.

    Acquire before reading authorization state or taking company row locks.
    PostgreSQL READ COMMITTED gives subsequent queries fresh snapshots.
    """
    db.execute(text("SELECT pg_advisory_xact_lock(62062, 1)"))
