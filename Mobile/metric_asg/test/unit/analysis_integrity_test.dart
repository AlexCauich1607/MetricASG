import 'package:flutter_test/flutter_test.dart';
import 'package:metric_asg/features/analysis/models/analysis_models.dart';
import 'package:metric_asg/features/analysis/models/evaluation_result.dart';

void main() {
  group('M12.11.6 BUG-MOB-013 analytic integrity helpers & models', () {
    test('A & B: preserves valid 0.0 and boundary scores 0..10', () {
      expect(parseNullableAsgScore(0), 0.0);
      expect(parseNullableAsgScore(0.0), 0.0);
      expect(parseNullableAsgScore(10), 10.0);
      expect(parseNullableAsgScore(10.0), 10.0);
      expect(parseNullableAsgScore(6.75), 6.75);

      final result = EvaluationResult.fromJson({
        'evaluation_id': 1,
        'date': '2026-02-01T00:00:00Z',
        'global_score': 0,
        'global_maturity_level': 'Inicial',
        'ambits': [
          {
            'ambit_id': 1,
            'ambit_name': 'Ambiental',
            'score': 0.0,
            'letter': 'A',
            'color': '#37AB48',
            'maturity_level': 'Inicial',
            'maturity_color': '#B42318',
            'components': [
              {
                'component_id': 10,
                'name': 'Energía',
                'display_order': 1,
                'score': 0.0,
                'indicator_count': 2,
                'answered_count': 2,
                'indicators': [
                  {'indicator_id': 101, 'score': 0.0},
                  {'indicator_id': 102, 'score': 10.0},
                ],
              },
            ],
          },
        ],
      });

      expect(result.globalScore, 0.0);
      expect(result.ambits.single.score, 0.0);
      expect(result.ambits.single.components.single.score, 0.0);
      expect(
        result.ambits.single.components.single.indicators.first.score,
        0.0,
      );
      expect(
        result.ambits.single.components.single.indicators.last.score,
        10.0,
      );
    });

    test(
      'C, D, E & F: rejects null, absent, unexpected types, NaN, Infinity, and out-of-range without turning them into 0.0',
      () {
        for (final invalid in <Object?>[
          null,
          '5.0',
          '0',
          true,
          double.nan,
          double.infinity,
          double.negativeInfinity,
          -0.01,
          10.01,
        ]) {
          expect(
            parseNullableAsgScore(invalid),
            isNull,
            reason: 'Invalid score $invalid must stay null, never 0.0',
          );
        }

        // C & D: null explícito y campo ausente en EvaluationResult y ResultAmbit.
        final nullResult = EvaluationResult.fromJson({
          'evaluation_id': 2,
          'date': '2026-02-01T00:00:00Z',
          'global_score': null,
          'global_maturity_level': '',
          'ambits': [
            {
              'ambit_id': 1,
              'ambit_name': 'Ambiental',
              'score': null,
              'letter': 'A',
            },
            {
              'ambit_id': 2,
              'ambit_name': 'Social',
              // 'score' ausente
              'letter': 'S',
            },
            {
              'ambit_id': 3,
              'ambit_name': 'Gobernanza',
              'score': '7.5', // tipo inesperado
              'letter': 'G',
            },
          ],
        });

        expect(nullResult.globalScore, isNull);
        expect(nullResult.ambits[0].score, isNull);
        expect(nullResult.ambits[1].score, isNull);
        expect(nullResult.ambits[2].score, isNull);

        // F: NaN, Infinity y fuera de rango en ResultAmbit / ResultComponent / ResultIndicator.
        final outOfRangeResult = EvaluationResult.fromJson({
          'evaluation_id': 3,
          'date': '2026-02-01T00:00:00Z',
          'global_score': 12.5,
          'global_maturity_level': '',
          'ambits': [
            {
              'ambit_id': 1,
              'ambit_name': 'Ambiental',
              'score': double.nan,
              'letter': 'A',
              'components': [
                {
                  'component_id': 11,
                  'name': 'Agua',
                  'score': double.infinity,
                  'indicator_count': 1,
                  'answered_count': 1,
                  'indicators': [
                    {'indicator_id': 103, 'score': -1.0},
                  ],
                },
              ],
            },
          ],
        });

        expect(outOfRangeResult.globalScore, isNull);
        expect(outOfRangeResult.ambits.single.score, isNull);
        expect(outOfRangeResult.ambits.single.components.single.score, isNull);
        expect(
          outOfRangeResult
              .ambits
              .single
              .components
              .single
              .indicators
              .single
              .score,
          isNull,
        );
      },
    );

    test(
      'G & H: preserves negative, positive, zero, and null deltas and non-negative integer counts',
      () {
        expect(parseNullableFiniteDouble(-3.4), -3.4);
        expect(parseNullableFiniteDouble(0), 0.0);
        expect(parseNullableFiniteDouble(4.2), 4.2);
        expect(parseNullableFiniteDouble(null), isNull);
        expect(parseNullableFiniteDouble(double.nan), isNull);
        expect(parseNullableFiniteDouble(double.infinity), isNull);
        expect(parseNullableFiniteDouble('1.5'), isNull);

        expect(parseNonNegativeInt(0), 0);
        expect(parseNonNegativeInt(5), 5);
        expect(parseNonNegativeInt(-2), 0);
        expect(parseNonNegativeInt(null), 0);

        final component = ResultComponent.fromJson({
          'component_id': 20,
          'name': 'Residuos',
          'display_order': 2,
          'indicator_count': 6,
          'answered_count': 4,
          'indicators': [],
        });
        expect(component.displayOrder, 2);
        expect(component.indicatorCount, 6);
        expect(component.answeredCount, 4);
      },
    );

    test('I: preserves partial ambit results distinguishing 0.0 from null', () {
      final partial = EvaluationResult.fromJson({
        'evaluation_id': 4,
        'date': '2026-02-15T00:00:00Z',
        'global_score': 4.5,
        'global_maturity_level': 'Básico',
        'ambits': [
          {
            'ambit_id': 1,
            'ambit_name': 'Ambiental',
            'score': 0.0,
            'letter': 'A',
          },
          {'ambit_id': 2, 'ambit_name': 'Social', 'score': null, 'letter': 'S'},
          {
            'ambit_id': 3,
            'ambit_name': 'Gobernanza',
            'score': 9.0,
            'letter': 'G',
          },
        ],
      });

      expect(partial.globalScore, 4.5);
      expect(partial.ambits[0].score, 0.0);
      expect(partial.ambits[1].score, isNull);
      expect(partial.ambits[2].score, 9.0);
    });

    test(
      'J: preserves null vs 0.0 scores and negative/null deltas in HistoryEvaluationItem',
      () {
        final history = HistoryEvaluationItem.fromJson({
          'evaluation_id': 10,
          'date': '2026-01-10T00:00:00Z',
          'global_score': null,
          'global_delta': -1.25,
          'ambits': [
            {
              'ambit_id': 1,
              'ambit_name': 'Ambiental',
              'score': 0.0,
              'delta': 0.0,
            },
            {
              'ambit_id': 2,
              'ambit_name': 'Social',
              'score': null,
              'delta': null,
            },
            {
              'ambit_id': 3,
              'ambit_name': 'Gobernanza',
              'score': 12.0,
              'delta': -0.5,
            },
          ],
        });

        expect(history.globalScore, isNull);
        expect(history.globalDelta, -1.25);
        expect(history.ambits[0].score, 0.0);
        expect(history.ambits[0].delta, 0.0);
        expect(history.ambits[1].score, isNull);
        expect(history.ambits[1].delta, isNull);
        expect(history.ambits[2].score, isNull);
        expect(history.ambits[2].delta, -0.5);
      },
    );

    test(
      'K: preserves unavailable benchmark averages as null and valid 0.0 averages',
      () {
        final unavailable = BenchmarkResult.fromJson({
          'available': false,
          'methodology_id': 1,
          'global_average': null,
          'ambits': [
            {
              'ambit_id': 1,
              'name': 'Ambiental',
              'letter': 'A',
              'average': null,
            },
            {'ambit_id': 2, 'name': 'Social', 'letter': 'S', 'average': 0.0},
          ],
        });

        expect(unavailable.available, isFalse);
        expect(unavailable.globalAverage, isNull);
        expect(unavailable.ambits[0].average, isNull);
        expect(unavailable.ambits[1].average, 0.0);
      },
    );

    test(
      'L: preserves missing scores and differences in EvaluationComparisonResult',
      () {
        final comparison = EvaluationComparisonResult.fromJson({
          'comparable': true,
          'evaluations': [
            {
              'evaluation_id': 1,
              'date': '2026-01-01T00:00:00Z',
              'methodology_id': 1,
              'methodology_version': '1.0.0',
              'global_score': null,
              'ambits': [
                {'ambit_id': 1, 'ambit_name': 'Ambiental', 'score': 0.0},
                {'ambit_id': 2, 'ambit_name': 'Social', 'score': null},
              ],
            },
            {
              'evaluation_id': 2,
              'date': '2026-06-01T00:00:00Z',
              'methodology_id': 1,
              'methodology_version': '1.0.0',
              'global_score': 8.2,
              'ambits': [
                {'ambit_id': 1, 'ambit_name': 'Ambiental', 'score': 8.2},
              ],
            },
          ],
          'differences': {
            'global_score': null,
            'ambits': [
              {'ambit_id': 1, 'ambit_name': 'Ambiental', 'delta': -2.5},
              {'ambit_id': 2, 'ambit_name': 'Social', 'delta': null},
            ],
          },
        });

        expect(comparison.evaluations[0].globalScore, isNull);
        expect(comparison.evaluations[0].ambits[0].score, 0.0);
        expect(comparison.evaluations[0].ambits[1].score, isNull);
        expect(comparison.evaluations[1].globalScore, 8.2);
        expect(comparison.differences?.globalScoreDelta, isNull);
        expect(comparison.differences?.ambits[0].delta, -2.5);
        expect(comparison.differences?.ambits[1].delta, isNull);
      },
    );
  });
}
