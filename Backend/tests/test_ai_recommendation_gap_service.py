import unittest

from app.services.ai_recommendation_gap_service import (
    AIRecommendationGapService,
)


class TestAIRecommendationGapService(unittest.TestCase):

    def classify(self, score, values=(6, 8, 10)):
        return AIRecommendationGapService.classify(
            score=score,
            maturity_values=values,
        )

    def test_basic_level_has_high_priority(self):
        self.assertEqual(self.classify(6), "HIGH")

    def test_intermediate_level_has_medium_priority(self):
        self.assertEqual(self.classify(8), "MEDIUM")

    def test_maximum_level_has_no_gap(self):
        self.assertIsNone(self.classify(10))

    def test_low_priority_for_small_relative_gap(self):
        self.assertEqual(
            self.classify(9, (0, 5, 9, 10)),
            "LOW",
        )

    def test_exact_one_third_boundary(self):
        self.assertEqual(
            self.classify(4, (0, 2, 4, 6)),
            "MEDIUM",
        )

    def test_exact_two_thirds_boundary(self):
        self.assertEqual(
            self.classify(2, (0, 2, 4, 6)),
            "HIGH",
        )

    def test_custom_methodology_values(self):
        values = (20, 40, 60, 80, 100)

        self.assertEqual(self.classify(20, values), "HIGH")
        self.assertEqual(self.classify(40, values), "HIGH")
        self.assertEqual(self.classify(60, values), "MEDIUM")
        self.assertEqual(self.classify(80, values), "LOW")
        self.assertIsNone(self.classify(100, values))

    def test_unsorted_maturity_values(self):
        self.assertEqual(
            self.classify(8, (10, 6, 8)),
            "MEDIUM",
        )

    def test_duplicate_maturity_values(self):
        self.assertEqual(
            self.classify(8, (6, 8, 8, 10)),
            "MEDIUM",
        )

    def test_single_maturity_value(self):
        self.assertIsNone(self.classify(6, (6,)))

    def test_empty_methodology_is_rejected(self):
        with self.assertRaises(ValueError):
            self.classify(6, ())

    def test_score_below_minimum_is_rejected(self):
        with self.assertRaises(ValueError):
            self.classify(5)

    def test_score_above_maximum_is_rejected(self):
        with self.assertRaises(ValueError):
            self.classify(11)

    def test_unconfigured_intermediate_score_is_rejected(self):
        with self.assertRaises(ValueError):
            self.classify(7)

    def test_invalid_score_types_are_rejected(self):
        for score in (True, None, "8", 8.0):
            with self.subTest(score=score):
                with self.assertRaises(ValueError):
                    self.classify(score)

    def test_invalid_maturity_values_are_rejected(self):
        for values in (
            (6, "8", 10),
            (6, None, 10),
            (False, 6, 10),
            (6, 8.5, 10),
        ):
            with self.subTest(values=values):
                with self.assertRaises(ValueError):
                    self.classify(6, values)

    def test_evaluation_12_distribution(self):
        scores = [8] * 7 + [10] * 23

        priorities = [
            self.classify(score)
            for score in scores
        ]

        self.assertEqual(priorities.count("MEDIUM"), 7)
        self.assertEqual(priorities.count(None), 23)

    def test_evaluation_14_distribution(self):
        scores = [8] * 8 + [10] * 22

        priorities = [
            self.classify(score)
            for score in scores
        ]

        self.assertEqual(priorities.count("MEDIUM"), 8)
        self.assertEqual(priorities.count(None), 22)

    def test_classification_preserves_input_values(self):
        values = [6, 8, 10]
        original = values.copy()

        self.classify(8, values)

        self.assertEqual(values, original)


if __name__ == "__main__":
    unittest.main()
