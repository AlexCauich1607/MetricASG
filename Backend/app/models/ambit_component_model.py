from sqlalchemy import (
    CheckConstraint,
    Column,
    ForeignKey,
    Integer,
    String,
    Text,
    UniqueConstraint,
)
from sqlalchemy.orm import relationship

from ..database.database import Base


class AmbitComponent(Base):
    __tablename__ = "ambit_components"

    __table_args__ = (
        UniqueConstraint(
            "id",
            "ambit_id",
            name="uq_ambit_components_id_ambit",
        ),
        UniqueConstraint(
            "ambit_id",
            "name",
            name="uq_ambit_components_ambit_name",
        ),
        CheckConstraint(
            "length(trim(name)) > 0",
            name="ck_ambit_components_name_not_empty",
        ),
        CheckConstraint(
            "display_order >= 0",
            name="ck_ambit_components_display_order",
        ),
    )

    id = Column(
        Integer,
        primary_key=True,
        autoincrement=True,
    )

    ambit_id = Column(
        Integer,
        ForeignKey("ambits.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )

    name = Column(String(150), nullable=False)

    description = Column(Text, nullable=True)

    display_order = Column(
        Integer,
        nullable=False,
        default=0,
        server_default="0",
    )

    ambit = relationship(
        "Ambit",
        back_populates="components",
    )

    indicators = relationship(
        "Indicator",
        back_populates="component",
        foreign_keys="Indicator.component_id",
        primaryjoin=(
            "and_("
            "AmbitComponent.id == Indicator.component_id, "
            "AmbitComponent.ambit_id == Indicator.ambit_id"
            ")"
        ),
        passive_deletes="all",
    )
