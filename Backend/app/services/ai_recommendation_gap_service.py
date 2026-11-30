from collections.abc import Iterable
from typing import Literal


GapPriority = Literal["LOW", "MEDIUM", "HIGH"]


class AIRecommendationGapService:
    """Identify maturity gaps without modifying official scores."""

    @staticmethod
    def classify(
        *,
        score: int,
        maturity_values: Iterable[int],
    ) -> GapPriority | None:
        """Classify the relative distance to maximum maturity."""

        values = tuple(maturity_values)

        if not values:
            raise ValueError("Maturity levels are not configured")

        if any(type(value) is not int for value in values):
            raise ValueError("Invalid methodology maturity value")

        if type(score) is not int:
            raise ValueError("Invalid official indicator score")

        if score not in values:
            raise ValueError(
                "Indicator score does not match a maturity level"
            )

        minimum = min(values)
        maximum = max(values)

        gap = maximum - score

        if gap == 0:
            return None

        span = maximum - minimum

        # Integer comparisons preserve exact classification
        # at the one-third and two-thirds boundaries.
        if 3 * gap >= 2 * span:
            return "HIGH"

        if 3 * gap >= span:
            return "MEDIUM"

        return "LOW"
