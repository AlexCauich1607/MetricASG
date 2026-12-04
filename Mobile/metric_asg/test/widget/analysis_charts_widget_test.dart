import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:metric_asg/features/analysis/models/analysis_models.dart';
import 'package:metric_asg/features/analysis/models/evaluation_result.dart';
import 'package:metric_asg/features/analysis/presentation/analysis_charts.dart';
import 'package:metric_asg/features/dashboard/presentation/widgets/dashboard_performance_chart_card.dart';

Widget _wrapChart(
  Widget child, {
  Size viewport = const Size(390, 844),
  double textScale = 1.0,
}) {
  return MaterialApp(
    theme: ThemeData(useMaterial3: true),
    home: MediaQuery(
      data: MediaQueryData(
        size: viewport,
        textScaler: TextScaler.linear(textScale),
      ),
      child: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: SizedBox(width: viewport.width - 32, child: child),
        ),
      ),
    ),
  );
}

ResultAmbit _ambit({
  required int id,
  required String letter,
  required String name,
  required String color,
  required double? score,
}) {
  return ResultAmbit(
    ambitId: id,
    ambitName: name,
    letter: letter,
    color: color,
    score: score,
    maturityLevel: 'Inicial',
    maturityColor: '#2E7D32',
  );
}

EvaluationResult _evalResult(List<ResultAmbit> ambits, {double? globalScore}) {
  return EvaluationResult(
    evaluationId: 100,
    date: DateTime.utc(2025, 6, 1),
    globalScore: globalScore,
    globalMaturityLevel: 'Inicial',
    globalMaturityColor: '#2E7D32',
    methodologyId: 1,
    ambits: ambits,
  );
}

void main() {
  group('M12.11.4 AnalysisAmbitCharts widget', () {
    testWidgets(
      'renders valid scores including 0.0 with BarChart and CustomPaint radar',
      (tester) async {
        final ambits = <ResultAmbit>[
          _ambit(
            id: 1,
            letter: 'E',
            name: 'Ambiental',
            color: '#2E7D32',
            score: 0.0,
          ),
          _ambit(
            id: 2,
            letter: 'S',
            name: 'Social',
            color: '#0288D1',
            score: 7.5,
          ),
          _ambit(
            id: 3,
            letter: 'G',
            name: 'Gobernanza',
            color: '#6A1B9A',
            score: 9.0,
          ),
        ];

        await tester.pumpWidget(
          _wrapChart(AnalysisAmbitCharts(ambits: ambits)),
        );
        await tester.pumpAndSettle();

        expect(find.byType(DashboardPerformanceChartCard), findsOneWidget);
        expect(
          find.byKey(const ValueKey('dashboard_chart_bar_1')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('dashboard_chart_bar_2')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('dashboard_chart_bar_3')),
          findsOneWidget,
        );
        expect(find.text('0.0'), findsOneWidget);
        expect(find.text('7.5'), findsOneWidget);
        expect(find.text('9.0'), findsOneWidget);

        expect(
          find.byWidgetPredicate(
            (w) => w is CustomPaint && w.painter is AsgRadarChartPainter,
          ),
          findsOneWidget,
        );
        expect(find.textContaining('0.0 / 10'), findsWidgets);
        expect(find.textContaining('N/D'), findsNothing);
      },
    );

    testWidgets(
      'handles one missing ambit cleanly without fabricating 0 or polygon',
      (tester) async {
        final ambits = <ResultAmbit>[
          _ambit(
            id: 1,
            letter: 'E',
            name: 'Ambiental',
            color: '#2E7D32',
            score: 8.0,
          ),
          _ambit(
            id: 2,
            letter: 'S',
            name: 'Social',
            color: '#0288D1',
            score: null,
          ),
          _ambit(
            id: 3,
            letter: 'G',
            name: 'Gobernanza',
            color: '#6A1B9A',
            score: 6.0,
          ),
        ];

        await tester.pumpWidget(
          _wrapChart(AnalysisAmbitCharts(ambits: ambits)),
        );
        await tester.pumpAndSettle();

        expect(find.byType(DashboardPerformanceChartCard), findsOneWidget);
        expect(
          find.byKey(const ValueKey('dashboard_chart_bar_1')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('dashboard_chart_invalid_2')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('dashboard_chart_bar_3')),
          findsOneWidget,
        );

        expect(find.textContaining('sin polígono de cierre'), findsOneWidget);
        expect(find.textContaining('N/D'), findsWidgets);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'handles all ambits missing safely without empty BarChart crash',
      (tester) async {
        final ambits = <ResultAmbit>[
          _ambit(
            id: 1,
            letter: 'E',
            name: 'Ambiental',
            color: '#2E7D32',
            score: null,
          ),
          _ambit(
            id: 2,
            letter: 'S',
            name: 'Social',
            color: '#0288D1',
            score: null,
          ),
          _ambit(
            id: 3,
            letter: 'G',
            name: 'Gobernanza',
            color: '#6A1B9A',
            score: null,
          ),
        ];

        await tester.pumpWidget(
          _wrapChart(AnalysisAmbitCharts(ambits: ambits)),
        );
        await tester.pumpAndSettle();

        expect(find.byType(BarChart), findsNothing);
        expect(find.byType(DashboardPerformanceChartCard), findsOneWidget);
        expect(
          find.byKey(const ValueKey('dashboard_chart_invalid_1')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('dashboard_chart_invalid_2')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('dashboard_chart_invalid_3')),
          findsOneWidget,
        );
        expect(find.textContaining('N/D'), findsWidgets);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('M12.11.4 HistoryEvolutionChartCard widget', () {
    testWidgets(
      'renders proportional LineChart with global and ambit series and complete accessible text',
      (tester) async {
        final items = <HistoryEvaluationItem>[
          HistoryEvaluationItem(
            evaluationId: 2,
            date: DateTime.utc(2025, 3, 1),
            methodologyId: 1,
            methodologyVersion: '1.0',
            globalScore: 7.0,
            ambits: const <HistoryAmbitScore>[
              HistoryAmbitScore(ambitId: 1, ambitName: 'Ambiental', score: 6.5),
            ],
          ),
          HistoryEvaluationItem(
            evaluationId: 1,
            date: DateTime.utc(2025, 1, 1),
            methodologyId: 1,
            methodologyVersion: '1.0',
            globalScore: 0.0,
            ambits: const <HistoryAmbitScore>[
              HistoryAmbitScore(ambitId: 1, ambitName: 'Ambiental', score: 2.0),
            ],
          ),
          HistoryEvaluationItem(
            evaluationId: 3,
            date: DateTime.utc(2025, 4, 1),
            methodologyId: 1,
            methodologyVersion: '1.0',
            globalScore: null,
            ambits: const <HistoryAmbitScore>[
              HistoryAmbitScore(
                ambitId: 1,
                ambitName: 'Ambiental',
                score: null,
              ),
            ],
          ),
        ];

        await tester.pumpWidget(
          _wrapChart(HistoryEvolutionChartCard(chronologicalItems: items)),
        );
        await tester.pumpAndSettle();

        final lineChart = tester.widget<LineChart>(find.byType(LineChart));
        expect(lineChart.data.minY, 0);
        expect(lineChart.data.maxY, 10);
        expect(lineChart.data.lineBarsData.first.spots.first.x, 0.0);
        expect(lineChart.data.lineBarsData.first.spots.first.y, 0.0);
        expect(lineChart.data.lineBarsData.first.spots.last.x, 59.0);
        expect(lineChart.data.lineBarsData.first.spots.last.y, 7.0);

        // AUD-M11-10: complete accessible text without duplicate Semantics nodes.
        expect(find.textContaining('Global: 0.0 / 10'), findsOneWidget);
        expect(find.textContaining('Ambiental: 2.0 / 10'), findsOneWidget);
        expect(find.textContaining('Global: N/D'), findsOneWidget);
        expect(find.textContaining('Ambiental: N/D'), findsOneWidget);
      },
    );

    testWidgets(
      'AUD-M11-10 distinguishes duplicate timestamps, methodology separation, single evaluation, and all-missing history',
      (tester) async {
        final duplicateDate = DateTime.utc(2025, 5, 1, 12, 0);
        final items = <HistoryEvaluationItem>[
          HistoryEvaluationItem(
            evaluationId: 99,
            date: duplicateDate,
            methodologyId: 2,
            methodologyVersion: '2.0',
            globalScore: 8.5,
            ambits: const <HistoryAmbitScore>[
              HistoryAmbitScore(ambitId: 10, ambitName: 'Social', score: 8.0),
            ],
          ),
          HistoryEvaluationItem(
            evaluationId: 42,
            date: duplicateDate,
            methodologyId: 1,
            methodologyVersion: '1.0',
            globalScore: 0.0,
            ambits: const <HistoryAmbitScore>[
              HistoryAmbitScore(ambitId: 10, ambitName: 'Social', score: 0.0),
            ],
          ),
        ];

        await tester.pumpWidget(
          _wrapChart(HistoryEvolutionChartCard(chronologicalItems: items)),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.textContaining('#42'), findsOneWidget);
        expect(find.textContaining('#99'), findsOneWidget);
        expect(find.textContaining('Separación metodológica'), findsOneWidget);
        expect(find.textContaining('Metodología 1 (1.0)'), findsOneWidget);
        expect(find.textContaining('Metodología 2 (2.0)'), findsOneWidget);
        expect(find.textContaining('Global: 0.0 / 10'), findsOneWidget);
        expect(find.textContaining('Social: 0.0 / 10'), findsOneWidget);

        // Single evaluation
        await tester.pumpWidget(
          _wrapChart(
            HistoryEvolutionChartCard(
              chronologicalItems: <HistoryEvaluationItem>[items.last],
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.byType(LineChart), findsOneWidget);

        // All scores missing -> no LineChart, yet full historical context remains in textual alternative.
        await tester.pumpWidget(
          _wrapChart(
            HistoryEvolutionChartCard(
              chronologicalItems: <HistoryEvaluationItem>[
                HistoryEvaluationItem(
                  evaluationId: 7,
                  date: DateTime.utc(2025, 6, 1),
                  globalScore: null,
                  ambits: const <HistoryAmbitScore>[
                    HistoryAmbitScore(
                      ambitId: 1,
                      ambitName: 'Ambiental',
                      score: null,
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.byType(LineChart), findsNothing);
        expect(
          find.text('Sin puntuaciones válidas disponibles en el historial.'),
          findsOneWidget,
        );
        expect(find.textContaining('01/06/25'), findsOneWidget);
        expect(find.textContaining('Global: N/D'), findsOneWidget);
        expect(find.textContaining('Ambiental: N/D'), findsOneWidget);

        // Ambit with no valid scores across entire history still appears in textual alternative.
        await tester.pumpWidget(
          _wrapChart(
            HistoryEvolutionChartCard(
              chronologicalItems: <HistoryEvaluationItem>[
                HistoryEvaluationItem(
                  evaluationId: 8,
                  date: DateTime.utc(2025, 7, 1),
                  methodologyId: 1,
                  methodologyVersion: '1.0',
                  globalScore: 7.2,
                  ambits: const <HistoryAmbitScore>[
                    HistoryAmbitScore(
                      ambitId: 1,
                      ambitName: 'Ambiental',
                      score: 7.2,
                    ),
                    HistoryAmbitScore(
                      ambitId: 3,
                      ambitName: 'Gobernanza',
                      score: null,
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(LineChart), findsOneWidget);
        expect(find.textContaining('Gobernanza: N/D'), findsOneWidget);
      },
    );
  });

  group('M12.11.4 BenchmarkComparisonChartCard widget', () {
    testWidgets(
      'distinguishes own missing, average missing, and both missing',
      (tester) async {
        final benchmark = BenchmarkResult(
          available: true,
          methodologyId: 1,
          ambits: const <BenchmarkAmbitItem>[
            BenchmarkAmbitItem(
              ambitId: 1,
              name: 'Ambiental',
              letter: 'E',
              average: 6.4,
            ),
            BenchmarkAmbitItem(
              ambitId: 2,
              name: 'Social',
              letter: 'S',
              average: null,
            ),
            BenchmarkAmbitItem(
              ambitId: 3,
              name: 'Gobernanza',
              letter: 'G',
              average: null,
            ),
          ],
        );
        final companyResult = _evalResult(<ResultAmbit>[
          // Intentionally different order to verify matching by ambitId.
          _ambit(
            id: 2,
            letter: 'S',
            name: 'Social',
            color: '#0288D1',
            score: 0.0,
          ),
          _ambit(
            id: 1,
            letter: 'E',
            name: 'Ambiental',
            color: '#2E7D32',
            score: null,
          ),
        ]);

        await tester.pumpWidget(
          _wrapChart(
            BenchmarkComparisonChartCard(
              benchmark: benchmark,
              companyResult: companyResult,
            ),
          ),
        );
        await tester.pumpAndSettle();

        final barChart = tester.widget<BarChart>(find.byType(BarChart));
        expect(barChart.data.barGroups[0].barRods, hasLength(1));
        expect(barChart.data.barGroups[0].barRods.single.toY, 6.4);
        expect(barChart.data.barGroups[1].barRods, hasLength(1));
        expect(barChart.data.barGroups[1].barRods.single.toY, 0.0);
        expect(barChart.data.barGroups[2].barRods, isEmpty);

        expect(find.text('Mi empresa'), findsOneWidget);
        expect(find.text('Promedio grupo'), findsOneWidget);
        expect(find.textContaining('0.0 / 10'), findsOneWidget);
        expect(find.textContaining('N/D'), findsWidgets);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'renders safe empty state when all benchmark values are missing',
      (tester) async {
        const benchmark = BenchmarkResult(
          available: true,
          methodologyId: 1,
          ambits: <BenchmarkAmbitItem>[
            BenchmarkAmbitItem(
              ambitId: 1,
              name: 'Ambiental',
              letter: 'E',
              average: null,
            ),
            BenchmarkAmbitItem(
              ambitId: 2,
              name: 'Social',
              letter: 'S',
              average: null,
            ),
          ],
        );

        await tester.pumpWidget(
          _wrapChart(
            const BenchmarkComparisonChartCard(
              benchmark: benchmark,
              companyResult: null,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(BarChart), findsNothing);
        expect(find.text('Sin datos comparables disponibles.'), findsOneWidget);
        expect(find.textContaining('N/D'), findsWidgets);
      },
    );
  });

  group('M12.11.4 Responsive matrix across viewports and text scales', () {
    final ambits = <ResultAmbit>[
      _ambit(
        id: 1,
        letter: 'E',
        name: 'Ambiental',
        color: '#2E7D32',
        score: 7.4,
      ),
      _ambit(id: 2, letter: 'S', name: 'Social', color: '#0288D1', score: 8.1),
      _ambit(
        id: 3,
        letter: 'G',
        name: 'Gobernanza',
        color: '#6A1B9A',
        score: 6.9,
      ),
    ];
    final historyItems = <HistoryEvaluationItem>[
      HistoryEvaluationItem(
        evaluationId: 1,
        date: DateTime.utc(2025, 1, 1),
        methodologyId: 1,
        methodologyVersion: '1.0',
        globalScore: 5.5,
        ambits: const <HistoryAmbitScore>[
          HistoryAmbitScore(ambitId: 1, ambitName: 'Ambiental', score: 5.0),
          HistoryAmbitScore(ambitId: 2, ambitName: 'Social', score: 6.0),
        ],
      ),
      HistoryEvaluationItem(
        evaluationId: 2,
        date: DateTime.utc(2025, 4, 1),
        methodologyId: 1,
        methodologyVersion: '1.0',
        globalScore: 7.4,
        ambits: const <HistoryAmbitScore>[
          HistoryAmbitScore(ambitId: 1, ambitName: 'Ambiental', score: 7.4),
          HistoryAmbitScore(ambitId: 2, ambitName: 'Social', score: 8.1),
        ],
      ),
    ];
    const benchmark = BenchmarkResult(
      available: true,
      methodologyId: 1,
      ambits: <BenchmarkAmbitItem>[
        BenchmarkAmbitItem(
          ambitId: 1,
          name: 'Ambiental',
          letter: 'E',
          average: 6.5,
        ),
        BenchmarkAmbitItem(
          ambitId: 2,
          name: 'Social',
          letter: 'S',
          average: 7.2,
        ),
        BenchmarkAmbitItem(
          ambitId: 3,
          name: 'Gobernanza',
          letter: 'G',
          average: 6.0,
        ),
      ],
    );

    for (final viewport in const <Size>[
      Size(320, 640),
      Size(390, 844),
      Size(753, 1205),
      Size(1205, 753),
      Size(640, 320),
    ]) {
      for (final scale in const <double>[1.0, 1.3, 2.0]) {
        testWidgets(
          'renders all 3 chart components cleanly at ${viewport.width.toInt()}x${viewport.height.toInt()} (${scale}x)',
          (tester) async {
            tester.view.physicalSize = viewport;
            tester.view.devicePixelRatio = 1.0;
            addTearDown(() {
              tester.view.resetPhysicalSize();
              tester.view.resetDevicePixelRatio();
            });

            await tester.pumpWidget(
              _wrapChart(
                Column(
                  children: [
                    AnalysisAmbitCharts(ambits: ambits),
                    const SizedBox(height: 12),
                    HistoryEvolutionChartCard(chronologicalItems: historyItems),
                    const SizedBox(height: 12),
                    BenchmarkComparisonChartCard(
                      benchmark: benchmark,
                      companyResult: _evalResult(ambits, globalScore: 7.4),
                    ),
                  ],
                ),
                viewport: viewport,
                textScale: scale,
              ),
            );
            await tester.pumpAndSettle();

            expect(tester.takeException(), isNull);
            expect(find.byType(DashboardPerformanceChartCard), findsOneWidget);
            expect(find.byType(BarChart), findsOneWidget);
            expect(find.byType(LineChart), findsOneWidget);
            expect(
              find.byWidgetPredicate(
                (w) => w is CustomPaint && w.painter is AsgRadarChartPainter,
              ),
              findsOneWidget,
            );

            // Parallel layout only when effective width >= 760 * scale.
            final ambitChartsFinder = find.byType(AnalysisAmbitCharts);
            final parallelRow = find.descendant(
              of: ambitChartsFinder,
              matching: find.byWidgetPredicate(
                (w) => w is Row && w.children.whereType<Expanded>().length == 2,
              ),
            );
            final expectedParallel = (viewport.width - 32) >= (760.0 * scale);
            expect(
              parallelRow,
              expectedParallel ? findsOneWidget : findsNothing,
            );
          },
        );
      }
    }
  });
}
