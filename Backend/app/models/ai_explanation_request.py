
from datetime import datetime

from pydantic import BaseModel, Field


class AIExplanationMethodology(BaseModel):
    id: int = Field(gt=0)
    name: str = Field(min_length=1)
    version: str = Field(min_length=1)


class AIExplanationEvaluation(BaseModel):
    id: int = Field(gt=0)
    date: datetime
    methodology: AIExplanationMethodology


class AIExplanationGlobalResult(BaseModel):
    score: float = Field(allow_inf_nan=False)
    maturity_level: str = Field(min_length=1)


class AIExplanationAmbitResult(BaseModel):
    id: int = Field(gt=0)
    name: str = Field(min_length=1)
    score: float = Field(allow_inf_nan=False)
    maturity_level: str = Field(min_length=1)
    feedback: str | None = None


class AIExplanationIndicator(BaseModel):
    indicator_id: int = Field(gt=0)
    title: str | None = None
    question: str | None = None
    score: float | None = Field(
        default=None,
        allow_inf_nan=False,
    )
    maturity_level: str | None = None


class AIExplanationComponent(BaseModel):
    component_id: int = Field(gt=0)
    name: str = Field(min_length=1)
    description: str | None = None
    score: float | None = Field(
        default=None,
        allow_inf_nan=False,
    )
    indicator_count: int = Field(ge=0)
    answered_count: int = Field(ge=0)
    indicators: list[AIExplanationIndicator] = Field(
        default_factory=list
    )


class AIExplanationThematicAmbit(AIExplanationAmbitResult):
    components: list[AIExplanationComponent] = Field(
        default_factory=list
    )
    unassigned_indicators: list[AIExplanationIndicator] = Field(
        default_factory=list
    )


class AIExplanationGap(BaseModel):
    indicator_id: int | None = Field(default=None, gt=0)
    description: str = Field(min_length=1)
    priority: str = Field(pattern="^(LOW|MEDIUM|HIGH)$")


class AIExplanationRequest(BaseModel):
    evaluation: AIExplanationEvaluation
    global_result: AIExplanationGlobalResult
    ambits: list[AIExplanationThematicAmbit] = Field(
        min_length=1
    )
    gaps: list[AIExplanationGap] = Field(default_factory=list)
