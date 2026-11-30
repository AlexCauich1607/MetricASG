
from pydantic import BaseModel, ConfigDict, Field, field_validator


class AIRecommendationProposal(BaseModel):
    model_config = ConfigDict(extra="forbid")

    indicator_id: int | None = Field(default=None, gt=0)
    gap_description: str = Field(min_length=1)
    title: str = Field(
        min_length=1,
        max_length=255,
    )
    description: str = Field(
        min_length=1,
        max_length=2000,
    )
    justification: str = Field(min_length=1)
    priority: str = Field(pattern="^(LOW|MEDIUM|HIGH)$")


    @field_validator(
        "gap_description",
        "title",
        "description",
        "justification",
    )
    @classmethod
    def validate_non_blank_text(cls, value: str) -> str:
        """Reject blank content without modifying valid text."""

        if not value.strip():
            raise ValueError(
                "Recommendation text cannot be blank"
            )

        return value


class AIRecommendationResponse(BaseModel):
    model_config = ConfigDict(extra="forbid")

    recommendations: list[AIRecommendationProposal] = Field(
        default_factory=list
    )
