from enum import Enum as PyEnum

from sqlalchemy import (
    Column,
    DateTime,
    Enum as SqlEnum,
    Index,
    Integer,
    String,
    Text,
)
from sqlalchemy.sql import func

from ..database.database import Base


class EmailOutboxStatus(str, PyEnum):
    PENDING = "PENDING"
    PROCESSING = "PROCESSING"
    RETRY_PENDING = "RETRY_PENDING"
    SENT = "SENT"
    FAILED_PERMANENT = "FAILED_PERMANENT"
    CANCELLED = "CANCELLED"


class EmailOutbox(Base):
    __tablename__ = "email_outbox"

    __table_args__ = (
        Index("ix_email_outbox_status_next_attempt", "status", "next_attempt_at"),
        Index(
            "ix_email_outbox_entity_generation",
            "entity_type",
            "entity_id",
            "delivery_generation",
        ),
    )

    id = Column(Integer, primary_key=True, autoincrement=True)
    event_type = Column(String(100), nullable=False)
    entity_type = Column(String(64), nullable=False)
    entity_id = Column(Integer, nullable=False, index=True)
    delivery_generation = Column(Integer, nullable=False, default=1, server_default="1")
    deduplication_key = Column(String(255), nullable=False, unique=True)
    status = Column(
        SqlEnum(
            EmailOutboxStatus,
            name="email_outbox_status",
            native_enum=False,
            create_constraint=True,
            validate_strings=True,
            length=32,
        ),
        nullable=False,
        default=EmailOutboxStatus.PENDING,
        server_default=EmailOutboxStatus.PENDING.value,
    )
    attempts = Column(Integer, nullable=False, default=0, server_default="0")
    next_attempt_at = Column(
        DateTime(timezone=True),
        nullable=False,
        server_default=func.now(),
    )
    lease_owner = Column(String(128), nullable=True)
    lease_expires_at = Column(DateTime(timezone=True), nullable=True)
    last_result = Column(String(255), nullable=True)
    last_error_category = Column(String(32), nullable=True)
    encrypted_payload = Column(Text, nullable=True)
    encryption_key_id = Column(String(32), nullable=True)
    message_id = Column(String(255), nullable=True)
    created_at = Column(
        DateTime(timezone=True),
        nullable=False,
        server_default=func.now(),
    )
    updated_at = Column(
        DateTime(timezone=True),
        nullable=False,
        server_default=func.now(),
        onupdate=func.now(),
    )
    sent_at = Column(DateTime(timezone=True), nullable=True)
    cancelled_at = Column(DateTime(timezone=True), nullable=True)
