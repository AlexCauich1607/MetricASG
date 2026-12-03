import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:metric_asg/app/theme/asg_tokens.dart';
import 'package:metric_asg/features/analysis/models/analysis_models.dart';
import 'package:metric_asg/features/analysis/models/evaluation_result.dart';
import 'package:metric_asg/features/analysis/presentation/analysis_charts.dart';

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

List<ResultAmbit> _threeAmbits(List<double?> scores) {
  return <ResultAmbit>[
    _ambit(
      id: 1,
      letter: 'E',
      name: 'Ambiental',
      color: '#2E7D32',
      score: scores[0],
    ),
    _ambit(
      id: 2,
      letter: 'S',
      name: 'Social',
      color: '#0288D1',
      score: scores[1],
    ),
    _ambit(
      id: 3,
      letter: 'G',
      name: 'Gobernanza',
      color: '#6A1B9A',
      score: scores[2],
    ),
  ];
}

void main() {
  group('M12.11.4 BUG-MOB-009 Radar pure geometry', () {
    const center = Offset(150, 120);
    const maxRadius = 100.0;

    test('[0, 0, 0] places all vertices exactly at center', () {
      final geometry = computeAsgRadarGeometry(
        ambits: _threeAmbits(<double?>[0, 0, 0]),
        center: center,
        maxRadius: maxRadius,
      );

      expect(geometry.isCompleteProfile, isTrue);
      expect(geometry.polygonPoints, hasLength(3));
      for (var i = 0; i < 3; i++) {
        expect(geometry.axes[i].score, 0.0);
        expect(geometry.axes[i].point, center);
        expect(geometry.polygonPoints[i], center);
      }
    });

    test('[10, 10, 10] places all vertices at exact maxRadius', () {
      final geometry = computeAsgRadarGeometry(
        ambits: _threeAmbits(<double?>[10, 10, 10]),
        center: center,
        maxRadius: maxRadius,
      );

      expect(geometry.isCompleteProfile, isTrue);
      for (var i = 0; i < 3; i++) {
        final angle = -math.pi / 2 + (2 * math.pi * i) / 3;
        final expected = Offset(
          center.dx + math.cos(angle) * maxRadius,
          center.dy + math.sin(angle) * maxRadius,
        );
        final actual = geometry.axes[i].point!;
        expect(actual.dx, closeTo(expected.dx, 1e-6));
        expect(actual.dy, closeTo(expected.dy, 1e-6));
      }
    });

    test(
      '[8, 9, 10], [1, 2, 3] and [5, 5, 5] scale linearly by score / 10 * R',
      () {
        for (final scores in <List<double>>[
          <double>[8, 9, 10],
          <double>[1, 2, 3],
          <double>[5, 5, 5],
        ]) {
          final geometry = computeAsgRadarGeometry(
            ambits: _threeAmbits(scores),
            center: center,
            maxRadius: maxRadius,
          );
          expect(geometry.isCompleteProfile, isTrue);
          for (var i = 0; i < 3; i++) {
            final expectedRadius = (scores[i] / 10.0) * maxRadius;
            final point = geometry.axes[i].point!;
            final actualRadius = (point - center).distance;
            expect(actualRadius, closeTo(expectedRadius, 1e-6));
          }
        }
      },
    );

    test('incomplete profile [8, null, 6] omits missing point and polygon', () {
      final geometry = computeAsgRadarGeometry(
        ambits: _threeAmbits(<double?>[8, null, 6]),
        center: center,
        maxRadius: maxRadius,
      );

      expect(geometry.isCompleteProfile, isFalse);
      expect(geometry.polygonPoints, isEmpty);
      expect((geometry.axes[0].point! - center).distance, closeTo(80.0, 1e-6));
      expect(geometry.axes[1].score, isNull);
      expect(geometry.axes[1].point, isNull);
      expect((geometry.axes[2].point! - center).distance, closeTo(60.0, 1e-6));
    });

    test(
      'invalid scores (-1, 11, NaN, Infinity) are rejected without 0 fallback',
      () {
        final geometry = computeAsgRadarGeometry(
          ambits: <ResultAmbit>[
            _ambit(
              id: 1,
              letter: 'E',
              name: 'Ambiental',
              color: '#2E7D32',
              score: -1,
            ),
            _ambit(
              id: 2,
              letter: 'S',
              name: 'Social',
              color: '#0288D1',
              score: 11,
            ),
            _ambit(
              id: 3,
              letter: 'G',
              name: 'Gobernanza',
              color: '#6A1B9A',
              score: double.nan,
            ),
            _ambit(
              id: 4,
              letter: 'X',
              name: 'Extra',
              color: '#D84315',
              score: double.infinity,
            ),
          ],
          center: center,
          maxRadius: maxRadius,
        );

        expect(geometry.isCompleteProfile, isFalse);
        expect(geometry.polygonPoints, isEmpty);
        for (final axis in geometry.axes) {
          expect(axis.score, isNull);
          expect(axis.point, isNull);
        }
      },
    );

    test('rings match levels 2, 4, 6, 8, 10 with exact radii and vertices', () {
      final geometry = computeAsgRadarGeometry(
        ambits: _threeAmbits(<double?>[5, 5, 5]),
        center: center,
        maxRadius: maxRadius,
      );

      expect(geometry.rings.map((r) => r.level).toList(), <int>[
        2,
        4,
        6,
        8,
        10,
      ]);
      for (final ring in geometry.rings) {
        final expectedRadius = (ring.level / 10.0) * maxRadius;
        expect(ring.radius, closeTo(expectedRadius, 1e-6));
        expect(ring.vertices, hasLength(3));
        for (final vertex in ring.vertices) {
          expect((vertex - center).distance, closeTo(expectedRadius, 1e-6));
        }
      }
    });

    test(
      'preserves methodology ambit order without mutating input list and paints cleanly',
      () {
        final unsorted = <ResultAmbit>[
          _ambit(
            id: 3,
            letter: 'G',
            name: 'Gobernanza',
            color: '#6A1B9A',
            score: 9,
          ),
          _ambit(
            id: 1,
            letter: 'E',
            name: 'Ambiental',
            color: '#2E7D32',
            score: 7,
          ),
          _ambit(
            id: 2,
            letter: 'S',
            name: 'Social',
            color: '#0288D1',
            score: 8,
          ),
        ];

        final geometry = computeAsgRadarGeometry(
          ambits: unsorted,
          center: center,
          maxRadius: maxRadius,
        );

        expect(unsorted.map((a) => a.letter).toList(), <String>['G', 'E', 'S']);
        expect(geometry.axes.map((a) => a.ambit.letter).toList(), <String>[
          'G',
          'E',
          'S',
        ]);

        final painter = AsgRadarChartPainter(
          ambits: unsorted,
          textScaler: TextScaler.noScaling,
        );
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder);
        painter.paint(canvas, const Size(320, 230));
        final picture = recorder.endRecording();
        expect(picture, isNotNull);
        picture.dispose();

        expect(painter.shouldRepaint(painter), isFalse);
        expect(
          painter.shouldRepaint(
            AsgRadarChartPainter(
              ambits: _threeAmbits(<double?>[7, 8, 9]),
              textScaler: const TextScaler.linear(1.3),
            ),
          ),
          isTrue,
        );
      },
    );

    test(
      'AUD-M11-11 radar labels have zero overlap and stay within canvas bounds at 1.0x, 1.3x, and 2.0x',
      () {
        final ambits = _threeAmbits(<double?>[10.0, 8.5, 0.0]);
        for (final size in const <Size>[Size(288, 230), Size(358, 230)]) {
          for (final scale in const <double>[1.0, 1.3, 2.0]) {
            final textScaler = TextScaler.linear(scale);
            final maxRadius = AsgRadarChartPainter.computeMaxRadius(
              size,
              textScaler,
            );
            final geometry = computeAsgRadarGeometry(
              ambits: ambits,
              center: Offset(size.width / 2, size.height / 2),
              maxRadius: maxRadius,
              labelOffset: 12.0 + (4.0 * scale),
            );
            final layouts = computeAsgRadarLabelLayouts(
              geometry: geometry,
              size: size,
              textScaler: textScaler,
            );

            expect(layouts, hasLength(3));
            final bounds = Offset.zero & size;
            for (var i = 0; i < layouts.length; i++) {
              final rect = layouts[i].rect;
              expect(rect.left, greaterThanOrEqualTo(bounds.left));
              expect(rect.top, greaterThanOrEqualTo(bounds.top));
              expect(rect.right, lessThanOrEqualTo(bounds.right));
              expect(rect.bottom, lessThanOrEqualTo(bounds.bottom));
              expect(layouts[i].painter.didExceedMaxLines, isFalse);
              for (var j = i + 1; j < layouts.length; j++) {
                expect(rect.overlaps(layouts[j].rect), isFalse);
              }
            }
          }
        }
      },
    );
  });

  group('M12.11.4 BUG-MOB-010 History temporal geometry', () {
    test('projects Jan, Feb, Mar, Dec proportionally by real UTC days', () {
      final items = <HistoryEvaluationItem>[
        HistoryEvaluationItem(
          evaluationId: 1,
          date: DateTime.utc(2025, 1, 1),
          methodologyId: 1,
          methodologyVersion: '1.0',
          globalScore: 4.0,
          ambits: const <HistoryAmbitScore>[],
        ),
        HistoryEvaluationItem(
          evaluationId: 2,
          date: DateTime.utc(2025, 2, 1),
          methodologyId: 1,
          methodologyVersion: '1.0',
          globalScore: 5.0,
          ambits: const <HistoryAmbitScore>[],
        ),
        HistoryEvaluationItem(
          evaluationId: 3,
          date: DateTime.utc(2025, 3, 1),
          methodologyId: 1,
          methodologyVersion: '1.0',
          globalScore: 6.0,
          ambits: const <HistoryAmbitScore>[],
        ),
        HistoryEvaluationItem(
          evaluationId: 4,
          date: DateTime.utc(2025, 12, 1),
          methodologyId: 1,
          methodologyVersion: '1.0',
          globalScore: 8.0,
          ambits: const <HistoryAmbitScore>[],
        ),
      ];

      final geometry = buildHistoryChartGeometry(items);
      expect(geometry.points.map((p) => p.xDays).toList(), <double>[
        0.0,
        31.0,
        59.0,
        334.0,
      ]);
      expect(geometry.globalSegments, hasLength(1));
      expect(geometry.globalSegments.first.map((s) => s.x).toList(), <double>[
        0.0,
        31.0,
        59.0,
        334.0,
      ]);
    });

    test(
      'sorts out-of-order input chronologically by UTC without mutating input',
      () {
        final items = <HistoryEvaluationItem>[
          HistoryEvaluationItem(
            evaluationId: 30,
            date: DateTime.utc(2025, 6, 15),
            globalScore: 7.0,
            ambits: const <HistoryAmbitScore>[],
          ),
          HistoryEvaluationItem(
            evaluationId: 10,
            date: DateTime.utc(2025, 1, 10),
            globalScore: 4.0,
            ambits: const <HistoryAmbitScore>[],
          ),
          HistoryEvaluationItem(
            evaluationId: 20,
            date: DateTime.utc(2025, 3, 20),
            globalScore: 5.5,
            ambits: const <HistoryAmbitScore>[],
          ),
        ];

        final geometry = buildHistoryChartGeometry(items);
        expect(items.map((e) => e.evaluationId).toList(), <int>[30, 10, 20]);
        expect(geometry.points.map((p) => p.evaluationId).toList(), <int>[
          10,
          20,
          30,
        ]);
      },
    );

    test(
      'preserves duplicate timestamps at same X with deterministic evaluationId tie-break',
      () {
        final duplicateDate = DateTime.utc(2025, 5, 1, 12, 0);
        final items = <HistoryEvaluationItem>[
          HistoryEvaluationItem(
            evaluationId: 99,
            date: duplicateDate,
            globalScore: 7.5,
            ambits: const <HistoryAmbitScore>[],
          ),
          HistoryEvaluationItem(
            evaluationId: 42,
            date: duplicateDate,
            globalScore: 6.5,
            ambits: const <HistoryAmbitScore>[],
          ),
        ];

        final geometry = buildHistoryChartGeometry(items);
        expect(geometry.hasZeroSpan, isTrue);
        expect(geometry.minX, -1.0);
        expect(geometry.maxX, 1.0);
        expect(geometry.points.map((p) => p.evaluationId).toList(), <int>[
          42,
          99,
        ]);
        expect(geometry.points[0].xDays, 0.0);
        expect(geometry.points[1].xDays, 0.0);
      },
    );

    test('handles single evaluation safely without zero-span division', () {
      final geometry = buildHistoryChartGeometry(<HistoryEvaluationItem>[
        HistoryEvaluationItem(
          evaluationId: 1,
          date: DateTime.utc(2025, 4, 1),
          globalScore: 0.0,
          ambits: const <HistoryAmbitScore>[],
        ),
      ]);

      expect(geometry.hasZeroSpan, isTrue);
      expect(geometry.minX, -1.0);
      expect(geometry.maxX, 1.0);
      expect(geometry.globalSegments, hasLength(1));
      expect(geometry.globalSegments.first.single.y, 0.0);
    });

    test(
      'splits segments on missing scores and matches ambits by stable ambitId',
      () {
        final items = <HistoryEvaluationItem>[
          HistoryEvaluationItem(
            evaluationId: 1,
            date: DateTime.utc(2025, 1, 1),
            methodologyId: 1,
            methodologyVersion: '1.0',
            globalScore: 5.0,
            ambits: const <HistoryAmbitScore>[
              HistoryAmbitScore(ambitId: 2, ambitName: 'Social', score: 4.0),
              HistoryAmbitScore(ambitId: 1, ambitName: 'Ambiental', score: 6.0),
            ],
          ),
          HistoryEvaluationItem(
            evaluationId: 2,
            date: DateTime.utc(2025, 2, 1),
            methodologyId: 1,
            methodologyVersion: '1.0',
            globalScore: null,
            ambits: const <HistoryAmbitScore>[
              HistoryAmbitScore(
                ambitId: 1,
                ambitName: 'Ambiental',
                score: null,
              ),
              HistoryAmbitScore(ambitId: 2, ambitName: 'Social', score: 5.0),
            ],
          ),
          HistoryEvaluationItem(
            evaluationId: 3,
            date: DateTime.utc(2025, 3, 1),
            methodologyId: 1,
            methodologyVersion: '1.0',
            globalScore: 8.0,
            ambits: const <HistoryAmbitScore>[
              HistoryAmbitScore(ambitId: 1, ambitName: 'Ambiental', score: 7.5),
              HistoryAmbitScore(ambitId: 2, ambitName: 'Social', score: 8.5),
            ],
          ),
        ];

        final geometry = buildHistoryChartGeometry(items);
        expect(geometry.globalSegments, hasLength(2));
        expect(geometry.globalSegments[0].single.y, 5.0);
        expect(geometry.globalSegments[1].single.y, 8.0);

        final envSeries = geometry.ambitSeries.firstWhere(
          (s) => s.ambitId == 1,
        );
        final socSeries = geometry.ambitSeries.firstWhere(
          (s) => s.ambitId == 2,
        );
        expect(envSeries.segments, hasLength(2));
        expect(envSeries.segments[0].single.y, 6.0);
        expect(envSeries.segments[1].single.y, 7.5);
        expect(socSeries.segments, hasLength(1));
        expect(socSeries.segments.single.map((s) => s.y).toList(), <double>[
          4.0,
          5.0,
          8.5,
        ]);
      },
    );

    test(
      'AUD-M11-08 separates series on different methodologyId, incompatible version, unknown bridge, or partial metadata',
      () {
        // 1. Known -> unknown -> incompatible must NOT bridge.
        final bridgedItems = <HistoryEvaluationItem>[
          HistoryEvaluationItem(
            evaluationId: 1,
            date: DateTime.utc(2025, 1, 1),
            methodologyId: 1,
            methodologyVersion: '1.0',
            globalScore: 5.0,
            ambits: const <HistoryAmbitScore>[
              HistoryAmbitScore(
                ambitId: 10,
                ambitName: 'Ambiental',
                score: 5.0,
              ),
            ],
          ),
          HistoryEvaluationItem(
            evaluationId: 2,
            date: DateTime.utc(2025, 2, 1),
            methodologyId: null,
            methodologyVersion: null,
            globalScore: 6.5,
            ambits: const <HistoryAmbitScore>[
              HistoryAmbitScore(
                ambitId: 10,
                ambitName: 'Ambiental',
                score: 6.5,
              ),
            ],
          ),
          HistoryEvaluationItem(
            evaluationId: 3,
            date: DateTime.utc(2025, 3, 1),
            methodologyId: 2,
            methodologyVersion: '2.0',
            globalScore: 8.0,
            ambits: const <HistoryAmbitScore>[
              HistoryAmbitScore(
                ambitId: 10,
                ambitName: 'Ambiental',
                score: 8.0,
              ),
            ],
          ),
        ];
        final bridgedGeometry = buildHistoryChartGeometry(bridgedItems);
        expect(bridgedGeometry.hasIncompatibleMethodologies, isTrue);
        expect(bridgedGeometry.globalSegments, hasLength(3));
        expect(bridgedGeometry.ambitSeries.single.segments, hasLength(3));

        // 2. Same methodologyId but incompatible methodologyVersion.
        final versionMismatch =
            buildHistoryChartGeometry(<HistoryEvaluationItem>[
              HistoryEvaluationItem(
                evaluationId: 1,
                date: DateTime.utc(2025, 1, 1),
                methodologyId: 1,
                methodologyVersion: '1.0',
                globalScore: 5.0,
                ambits: const <HistoryAmbitScore>[],
              ),
              HistoryEvaluationItem(
                evaluationId: 2,
                date: DateTime.utc(2025, 2, 1),
                methodologyId: 1,
                methodologyVersion: '2.0',
                globalScore: 7.0,
                ambits: const <HistoryAmbitScore>[],
              ),
            ]);
        expect(versionMismatch.hasIncompatibleMethodologies, isTrue);
        expect(versionMismatch.globalSegments, hasLength(2));

        // 3. Partially absent metadata (methodologyVersion null or empty) must not connect.
        final partialMetadata =
            buildHistoryChartGeometry(<HistoryEvaluationItem>[
              HistoryEvaluationItem(
                evaluationId: 1,
                date: DateTime.utc(2025, 1, 1),
                methodologyId: 1,
                methodologyVersion: null,
                globalScore: 5.0,
                ambits: const <HistoryAmbitScore>[],
              ),
              HistoryEvaluationItem(
                evaluationId: 2,
                date: DateTime.utc(2025, 2, 1),
                methodologyId: 1,
                methodologyVersion: '',
                globalScore: 7.0,
                ambits: const <HistoryAmbitScore>[],
              ),
            ]);
        expect(partialMetadata.hasIncompatibleMethodologies, isTrue);
        expect(partialMetadata.globalSegments, hasLength(2));
      },
    );

    test(
      'AUD-M11-09 resolves ASG colors by verified ambit name and avoids E/S/G inference on arbitrary or custom IDs',
      () {
        final geometry = buildHistoryChartGeometry(<HistoryEvaluationItem>[
          HistoryEvaluationItem(
            evaluationId: 1,
            date: DateTime.utc(2025, 1, 1),
            methodologyId: 1,
            methodologyVersion: '1.0',
            globalScore: 7.0,
            ambits: const <HistoryAmbitScore>[
              HistoryAmbitScore(
                ambitId: 99,
                ambitName: 'Ambiental',
                score: 7.0,
              ),
              HistoryAmbitScore(ambitId: 42, ambitName: 'Social', score: 8.0),
              HistoryAmbitScore(
                ambitId: 7,
                ambitName: 'Gobernanza',
                score: 6.0,
              ),
              HistoryAmbitScore(
                ambitId: 1,
                ambitName: 'Innovación',
                score: 5.5,
              ),
            ],
          ),
        ]);

        final byId = {for (final s in geometry.ambitSeries) s.ambitId: s};
        expect(byId[99]!.color, AsgColors.ambitEnvironmental);
        expect(byId[42]!.color, AsgColors.ambitSocial);
        expect(byId[7]!.color, AsgColors.ambitGovernance);
        // ambitId=1 named 'Innovación' must NOT be inferred as Ambiental.
        expect(byId[1]!.color, isNot(AsgColors.ambitEnvironmental));
        expect(byId[1]!.color, isNot(AsgColors.ambitSocial));
        expect(byId[1]!.color, isNot(AsgColors.ambitGovernance));
      },
    );
  });
}
