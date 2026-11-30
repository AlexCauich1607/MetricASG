import unittest

from app.services.ai_recommendation_deduplication_service import (
    AIRecommendationDeduplicationService,
)


class TestAIRecommendationDeduplicationService(unittest.TestCase):

    def build_key(
        self,
        indicator_id=15,
        title="Monitoreo energetico",
        description="Registrar consumos mensuales",
    ):
        return AIRecommendationDeduplicationService.build_key(
            indicator_id=indicator_id,
            title=title,
            description=description,
        )

    def test_identical_proposals_have_same_key(self):
        self.assertEqual(
            self.build_key(),
            self.build_key(),
        )

    def test_ignores_letter_case(self):
        self.assertEqual(
            self.build_key(),
            self.build_key(
                title="MONITOREO ENERGETICO",
                description="REGISTRAR CONSUMOS MENSUALES",
            ),
        )

    def test_ignores_redundant_whitespace(self):
        self.assertEqual(
            self.build_key(),
            self.build_key(
                title="  Monitoreo   energetico  ",
                description="Registrar\tconsumos\nmensuales",
            ),
        )

    def test_normalizes_equivalent_unicode(self):
        self.assertEqual(
            self.build_key(title="Gestión"),
            self.build_key(title="Gestio\u0301n"),
        )

    def test_preserves_different_indicators(self):
        self.assertNotEqual(
            self.build_key(indicator_id=15),
            self.build_key(indicator_id=20),
        )

    def test_supports_general_proposals_without_indicator(self):
        self.assertEqual(
            self.build_key(indicator_id=None),
            self.build_key(indicator_id=None),
        )

        self.assertNotEqual(
            self.build_key(indicator_id=None),
            self.build_key(indicator_id=15),
        )

    def test_preserves_different_action_descriptions(self):
        self.assertNotEqual(
            self.build_key(),
            self.build_key(
                description="Registrar consumos semanales"
            ),
        )

    def test_preserves_different_titles(self):
        self.assertNotEqual(
            self.build_key(),
            self.build_key(title="Auditoria energetica"),
        )

    def test_preserves_punctuation(self):
        self.assertNotEqual(
            self.build_key(title="Gestion: energia"),
            self.build_key(title="Gestion energia"),
        )

    def test_preserves_meaningful_accent_differences(self):
        self.assertNotEqual(
            self.build_key(title="Si"),
            self.build_key(title="Sí"),
        )

    def test_normalization_does_not_modify_original_text(self):
        title = "  Monitoreo ENERGETICO  "
        description = "Registrar  consumos"

        key = self.build_key(
            title=title,
            description=description,
        )

        self.assertEqual(title, "  Monitoreo ENERGETICO  ")
        self.assertEqual(description, "Registrar  consumos")

        self.assertEqual(
            key,
            (15, "monitoreo energetico", "registrar consumos"),
        )


if __name__ == "__main__":
    unittest.main()
