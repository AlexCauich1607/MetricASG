from ..models.feedback_ambit_model import FeedbackAmbit
from ..models.maturity_level_model import MaturityLevel
from sqlalchemy import event
from sqlalchemy import (
    Column,
    Integer,
    String,
    Text,
    Boolean,
    DateTime,
    Float,
    ForeignKey
)
from sqlalchemy.orm import relationship
from sqlalchemy.sql import func
from ..database.database import Base

class Ambit(Base):
    __tablename__ = "ambits"

    id = Column(Integer, primary_key=True, autoincrement=True)
    name = Column(String(150), nullable=False)
    description = Column(Text)
    letter = Column(String(1))
    color = Column(String(20))
    is_removable = Column(Boolean, default=True)

    methodology_id = Column(
        Integer,
        ForeignKey("methodologies.id", ondelete="RESTRICT"),
        nullable=False,
    )

    components = relationship(
        "AmbitComponent",
        back_populates="ambit",
        passive_deletes="all",
        order_by="AmbitComponent.display_order, AmbitComponent.id",
    )

    indicators = relationship(
        "Indicator",
        cascade="all, delete",
        passive_deletes=True
    )
    feedbacks = relationship(
        "FeedbackAmbit",
        cascade="all, delete",
        passive_deletes=True
    )
    
    feedbacks = relationship(
        "FeedbackAmbit",
        back_populates="ambit",
        cascade="all, delete"
    )

    methodology = relationship(
        "Methodology",
        back_populates="ambits",
    )


@event.listens_for(Ambit, "after_insert")
def create_feedbacks_for_new_ambit(mapper, connection, target):
    
    maturity_levels = connection.execute(
        MaturityLevel.__table__
        .select()
        .where(
            MaturityLevel.__table__.c.methodology_id
            == target.methodology_id
        )
    ).fetchall()

   
    for ml in maturity_levels:
        connection.execute(
            FeedbackAmbit.__table__.insert().values(
                ambit_id=target.id,
                maturity_level_id=ml.id,
                text=""
            )
        )
