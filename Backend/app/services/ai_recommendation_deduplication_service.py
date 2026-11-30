import unicodedata


RecommendationKey = tuple[int | None, str, str]


class AIRecommendationDeduplicationService:
    """Build deterministic keys without modifying original proposals."""

    @staticmethod
    def normalize_text(value: str) -> str:
        """Normalize Unicode, whitespace and letter case."""

        normalized = unicodedata.normalize("NFC", value)

        normalized = normalized.casefold()

        normalized = unicodedata.normalize("NFC", normalized)

        return " ".join(normalized.split())

    @classmethod
    def build_key(
        cls,
        *,
        indicator_id: int | None,
        title: str,
        description: str,
    ) -> RecommendationKey:

        return (
            indicator_id,
            cls.normalize_text(title),
            cls.normalize_text(description),
        )
