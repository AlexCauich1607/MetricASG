"""Persistent execution reservation model for multi-process AI concurrency control (PROD-05)."""

from sqlalchemy import Column, DateTime, Index, Integer, String
from sqlalchemy.sql import func

from app.database.database import Base


class AIExecutionReservation(Base):
    __tablename__ = "ai_execution_reservations"

    id = Column(Integer, primary_key=True, autoincrement=True)
    reservation_id = Column(String(36), unique=True, nullable=False, index=True)
    user_id = Column(Integer, nullable=False, index=True)
    company_id = Column(Integer, nullable=True, index=True)
    operation = Column(String(32), nullable=False)
    status = Column(String(16), nullable=False, index=True, default="RESERVED")
    expires_at = Column(DateTime(timezone=True), nullable=False, index=True)
    created_at = Column(DateTime(timezone=True), nullable=False, server_default=func.now())
    released_at = Column(DateTime(timezone=True), nullable=True)

    __table_args__ = (
        Index("ix_ai_res_user_status_exp", "user_id", "status", "expires_at"),
        Index("ix_ai_res_company_status_exp", "company_id", "status", "expires_at"),
    )
