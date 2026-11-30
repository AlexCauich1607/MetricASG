from sqlalchemy import Column, Integer, String, Text, ForeignKey, ForeignKeyConstraint, Index, event
from sqlalchemy.orm import relationship
from sqlalchemy import event
from ..database.database import Base

class Indicator(Base):
    __tablename__ = "indicators"

    __table_args__ = (
        ForeignKeyConstraint(
            ["component_id", "ambit_id"],
            ["ambit_components.id", "ambit_components.ambit_id"],
            name="fk_indicators_component_ambit",
            ondelete="RESTRICT",
        ),
        Index("ix_indicators_component_id", "component_id"),
    )

    id = Column(Integer, primary_key=True, autoincrement=True)

    ambit_id = Column(
        Integer,
        ForeignKey("ambits.id", ondelete="CASCADE"),
        nullable=False
    )

    question = Column(Text)

    title = Column(String(255), nullable=True)

    component_id = Column(Integer, nullable=True)

    component = relationship(
        "AmbitComponent",
        back_populates="indicators",
        foreign_keys=[component_id],
        primaryjoin=(
            "and_("
            "AmbitComponent.id == Indicator.component_id, "
            "AmbitComponent.ambit_id == Indicator.ambit_id"
            ")"
        ),
    )


    answers = relationship(
        "IndicatorAnswer",
        back_populates="indicator",
        cascade="all, delete"
    )

    evidences = relationship(
        "EvaluationEvidence",
        back_populates="indicator",
    )

    improvement_actions = relationship(
        "ImprovementAction",
        back_populates="indicator",
        passive_deletes=True,
    )

@event.listens_for(Indicator, "after_insert")
def create_answers_for_new_indicator(mapper, connection, target):
    ambits_table = Base.metadata.tables["ambits"]
    maturity_levels_table = Base.metadata.tables["maturity_levels"]

    methodology_id = connection.execute(
        ambits_table
        .select()
        .with_only_columns(ambits_table.c.methodology_id)
        .where(ambits_table.c.id == target.ambit_id)
    ).scalar_one()

    maturity_levels = connection.execute(
        maturity_levels_table
        .select()
        .where(
            maturity_levels_table.c.methodology_id
            == methodology_id
        )
    ).fetchall()

    for ml in maturity_levels:
        connection.execute(
            Base.metadata.tables["indicator_answers"]
            .insert()
            .values(
                indicator_id=target.id,
                maturity_level_id=ml.id,
                text=""
            )
        )
