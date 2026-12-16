import logging

from app.core.config import settings
from app.database.database import SessionLocal
from app.services.email_outbox_service import EmailOutboxService

logger = logging.getLogger(__name__)


def main() -> dict[str, int] | None:
    if not settings.outbox_processor_enabled:
        logger.debug("Email outbox processor is disabled")
        return None

    db = SessionLocal()
    try:
        return EmailOutboxService().process_batch(db)
    finally:
        db.close()


if __name__ == "__main__":
    main()
