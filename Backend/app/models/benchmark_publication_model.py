"""Persistent, versioned, immutable DP benchmark publications and cumulative privacy budget ledger (IF12-52)."""

from sqlalchemy import (
    Boolean,
    Column,
    DateTime,
    Float,
    Index,
    Integer,
    JSON,
    String,
    UniqueConstraint,
)
from sqlalchemy.sql import func

from app.database.database import Base


class BenchmarkPrivacyBudget(Base):
    __tablename__ = "benchmark_privacy_budgets"

    id = Column(Integer, primary_key=True, autoincrement=True)
    cohort_key = Column(String(128), unique=True, nullable=False, index=True)
    methodology_id = Column(Integer, nullable=False, index=True)
    sector_id = Column(Integer, nullable=False, index=True)
    size_id = Column(Integer, nullable=False, index=True)
    consumed_epsilon = Column(Float, nullable=False, default=0.0)
    max_epsilon = Column(Float, nullable=False)
    publication_count = Column(Integer, nullable=False, default=0)
    updated_at = Column(
        DateTime(timezone=True),
        nullable=False,
        server_default=func.now(),
        onupdate=func.now(),
    )


class BenchmarkPublication(Base):
    __tablename__ = "benchmark_publications"

    id = Column(Integer, primary_key=True, autoincrement=True)
    cohort_key = Column(String(128), nullable=False, index=True)
    publication_version = Column(Integer, nullable=False)
    methodology_id = Column(Integer, nullable=False, index=True)
    sector_id = Column(Integer, nullable=False, index=True)
    size_id = Column(Integer, nullable=False, index=True)
    status = Column(String(24), nullable=False)  # PUBLISHED | SUPPRESSED
    available = Column(Boolean, nullable=False)
    global_average = Column(Float, nullable=True)
    ambits_json = Column(JSON, nullable=False, default=list)
    epsilon_spent = Column(Float, nullable=False)
    mechanism = Column(String(64), nullable=False)
    published_at = Column(
        DateTime(timezone=True),
        nullable=False,
        server_default=func.now(),
    )

    __table_args__ = (
        UniqueConstraint("cohort_key", "publication_version", name="uq_bench_pub_cohort_version"),
        Index("ix_bench_pub_cohort_ver_desc", "cohort_key", "publication_version"),
    )
