import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart' hide TextDirection;

import '../../../app/theme/asg_tokens.dart';
import '../../../core/widgets/asg_design_system.dart';
import '../models/analysis_models.dart';
import '../models/evaluation_result.dart';

/// Niveles oficiales de los anillos del radar ASG en escala `[0, 10]`.
const List<int> kAsgRadarRingLevels = <int>[2, 4, 6, 8, 10];

/// Anillo concéntrico calculado para la geometría del radar institucional.
class AsgRadarRing {
  const AsgRadarRing({
    required this.level,
    required this.radius,
    required this.vertices,
  });

  final int level;
  final double radius;
  final List<Offset> vertices;
}

/// Eje y punto individual calculado para un ámbito en el radar institucional.
class AsgRadarAxisPoint {
  const AsgRadarAxisPoint({
    required this.ambit,
    required this.index,
    required this.angleRadians,
    required this.score,
    required this.point,
    required this.outerVertex,
    required this.labelAnchor,
    required this.color,
  });

  final ResultAmbit ambit;
  final int index;
  final double angleRadians;
  final double? score;
  final Offset? point;
  final Offset outerVertex;
  final Offset labelAnchor;
  final Color color;
}

/// Geometría pura del radar institucional ASG.
class AsgRadarGeometry {
  const AsgRadarGeometry({
    required this.center,
    required this.maxRadius,
    required this.rings,
    required this.axes,
    required this.polygonPoints,
    required this.isCompleteProfile,
  });

  final Offset center;
  final double maxRadius;
  final List<AsgRadarRing> rings;
  final List<AsgRadarAxisPoint> axes;
  final List<Offset> polygonPoints;
  final bool isCompleteProfile;
}

/// Conserva una copia ordenada de los ámbitos según la metodología recibida
/// sin mutar la lista de entrada.
List<ResultAmbit> orderAmbitsForRadar(List<ResultAmbit> ambits) {
  return List<ResultAmbit>.of(ambits, growable: false);
}

/// Calcula la geometría pura del radar ASG (`0` en el centro, `10` en `maxRadius`).
///
/// - Centro exacto en `0.0`.
/// - Radio de cada punto válido: `(score / 10.0) * maxRadius`.
/// - Valores `null` o inválidos no generan punto (`point == null`).
/// - `polygonPoints` solo se construye cuando `axes.length >= 3` y todos los
///   ámbitos tienen puntuación válida (`isCompleteProfile == true`).
AsgRadarGeometry computeAsgRadarGeometry({
  required List<ResultAmbit> ambits,
  required Offset center,
  required double maxRadius,
  double labelOffset = 18.0,
}) {
  final safeMaxRadius = maxRadius.isFinite && maxRadius > 0 ? maxRadius : 0.0;
  final ordered = orderAmbitsForRadar(ambits);
  final count = ordered.length;

  if (count == 0) {
    return AsgRadarGeometry(
      center: center,
      maxRadius: safeMaxRadius,
      rings: const <AsgRadarRing>[],
      axes: const <AsgRadarAxisPoint>[],
      polygonPoints: const <Offset>[],
      isCompleteProfile: false,
    );
  }

  final angles = List<double>.generate(
    count,
    (index) => -math.pi / 2 + (2 * math.pi * index) / count,
    growable: false,
  );

  final rings = kAsgRadarRingLevels
      .map((level) {
        final radius = (level / 10.0) * safeMaxRadius;
        final vertices = angles
            .map(
              (angle) =>
                  center +
                  Offset(math.cos(angle) * radius, math.sin(angle) * radius),
            )
            .toList(growable: false);
        return AsgRadarRing(level: level, radius: radius, vertices: vertices);
      })
      .toList(growable: false);

  final axes = List<AsgRadarAxisPoint>.generate(count, (index) {
    final ambit = ordered[index];
    final angle = angles[index];
    final rawScore = ambit.score;
    final validScore =
        rawScore != null && isValidAsgScore(rawScore) ? rawScore : null;
    final point =
        validScore != null
            ? center +
                Offset(
                  math.cos(angle) * ((validScore / 10.0) * safeMaxRadius),
                  math.sin(angle) * ((validScore / 10.0) * safeMaxRadius),
                )
            : null;
    final outerVertex =
        center +
        Offset(
          math.cos(angle) * safeMaxRadius,
          math.sin(angle) * safeMaxRadius,
        );
    final labelRadius = safeMaxRadius + labelOffset;
    final labelAnchor =
        center +
        Offset(math.cos(angle) * labelRadius, math.sin(angle) * labelRadius);

    return AsgRadarAxisPoint(
      ambit: ambit,
      index: index,
      angleRadians: angle,
      score: validScore,
      point: point,
      outerVertex: outerVertex,
      labelAnchor: labelAnchor,
      color: parseAsgColor(ambit.color),
    );
  }, growable: false);

  final isCompleteProfile =
      count >= 3 && axes.every((axis) => axis.point != null);
  final polygonPoints =
      isCompleteProfile
          ? axes.map((axis) => axis.point!).toList(growable: false)
          : const <Offset>[];

  return AsgRadarGeometry(
    center: center,
    maxRadius: safeMaxRadius,
    rings: rings,
    axes: axes,
    polygonPoints: polygonPoints,
    isCompleteProfile: isCompleteProfile,
  );
}

/// Etiqueta posicionada del radar con su rectángulo real en el lienzo.
class AsgRadarLabelLayout {
  const AsgRadarLabelLayout({
    required this.axis,
    required this.text,
    required this.rect,
    required this.painter,
  });

  final AsgRadarAxisPoint axis;
  final String text;
  final Rect rect;
  final TextPainter painter;
}

/// Calcula los layouts reales de etiquetas del radar para [AsgRadarChartPainter],
/// permitiendo validar ausencia de recortes y colisiones en pruebas unitarias.
List<AsgRadarLabelLayout> computeAsgRadarLabelLayouts({
  required AsgRadarGeometry geometry,
  required Size size,
  required TextScaler textScaler,
  TextStyle labelStyle = const TextStyle(
    color: AsgColors.textPrimary,
    fontSize: 12,
    fontWeight: FontWeight.w700,
  ),
}) {
  final layouts = <AsgRadarLabelLayout>[];
  for (final axis in geometry.axes) {
    final scoreLabel =
        axis.score != null ? axis.score!.toStringAsFixed(1) : 'N/D';
    final text = '${axis.ambit.letter} ($scoreLabel)';
    final labelPainter = TextPainter(
      text: TextSpan(
        text: text,
        style: labelStyle.copyWith(color: darkenAsgColor(axis.color)),
      ),
      textDirection: TextDirection.ltr,
      textScaler: textScaler,
    )..layout(maxWidth: math.max(48.0, size.width * 0.44));

    final cosA = math.cos(axis.angleRadians);
    final sinA = math.sin(axis.angleRadians);
    double dx;
    if (cosA.abs() < 0.25) {
      dx = axis.labelAnchor.dx - (labelPainter.width / 2);
    } else if (cosA > 0) {
      dx = axis.labelAnchor.dx;
    } else {
      dx = axis.labelAnchor.dx - labelPainter.width;
    }

    double dy;
    if (sinA.abs() < 0.25) {
      dy = axis.labelAnchor.dy - (labelPainter.height / 2);
    } else if (sinA > 0) {
      dy = axis.labelAnchor.dy;
    } else {
      dy = axis.labelAnchor.dy - labelPainter.height;
    }

    dx = dx.clamp(2.0, math.max(2.0, size.width - labelPainter.width - 2.0));
    dy = dy.clamp(2.0, math.max(2.0, size.height - labelPainter.height - 2.0));
    final rect = Offset(dx, dy) & labelPainter.size;
    layouts.add(
      AsgRadarLabelLayout(
        axis: axis,
        text: text,
        rect: rect,
        painter: labelPainter,
      ),
    );
  }
  return layouts;
}

/// Pintor institucional del radar ASG basado en [computeAsgRadarGeometry].
class AsgRadarChartPainter extends CustomPainter {
  const AsgRadarChartPainter({
    required this.ambits,
    required this.textScaler,
    this.labelStyle = const TextStyle(
      color: AsgColors.textPrimary,
      fontSize: 12,
      fontWeight: FontWeight.w700,
    ),
    this.tickStyle = const TextStyle(
      color: AsgColors.textMuted,
      fontSize: 10,
      fontWeight: FontWeight.w600,
    ),
  });

  final List<ResultAmbit> ambits;
  final TextScaler textScaler;
  final TextStyle labelStyle;
  final TextStyle tickStyle;

  static double computeMaxRadius(Size size, TextScaler textScaler) {
    final scale = textScaler.scale(1.0).clamp(1.0, 2.0);
    final horizontalMargin = 54.0 * scale.clamp(1.0, 1.55);
    final verticalMargin = 34.0 * scale.clamp(1.0, 1.55);
    final availableX = math.max(0.0, (size.width / 2) - horizontalMargin);
    final availableY = math.max(0.0, (size.height / 2) - verticalMargin);
    return math.min(availableX, availableY);
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || ambits.isEmpty) return;

    final scale = textScaler.scale(1.0).clamp(1.0, 2.0);
    final center = Offset(size.width / 2, size.height / 2);
    final maxRadius = computeMaxRadius(size, textScaler);
    if (maxRadius <= 0) return;

    final geometry = computeAsgRadarGeometry(
      ambits: ambits,
      center: center,
      maxRadius: maxRadius,
      labelOffset: 12.0 + (4.0 * scale),
    );

    final gridPaint =
        Paint()
          ..color = AsgColors.borderSubtle
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.0;

    // Anillos concéntricos en 2, 4, 6, 8 y 10.
    for (final ring in geometry.rings) {
      if (ring.vertices.length >= 3) {
        final path = Path()..addPolygon(ring.vertices, true);
        canvas.drawPath(path, gridPaint);
      } else {
        canvas.drawCircle(geometry.center, ring.radius, gridPaint);
      }

      final tickPainter = TextPainter(
        text: TextSpan(text: '${ring.level}', style: tickStyle),
        textDirection: TextDirection.ltr,
        textScaler: textScaler,
      )..layout();
      final tickPos = Offset(
        geometry.center.dx + 4,
        geometry.center.dy - ring.radius - (tickPainter.height / 2),
      );
      tickPainter.paint(canvas, tickPos);
    }

    // Ejes radiales y punto central de referencia (0).
    for (final axis in geometry.axes) {
      canvas.drawLine(geometry.center, axis.outerVertex, gridPaint);
    }

    // Polígono cerrado únicamente cuando el perfil está completo (>= 3 ámbitos válidos).
    if (geometry.isCompleteProfile && geometry.polygonPoints.length >= 3) {
      final polygonPath = Path()..addPolygon(geometry.polygonPoints, true);
      final fillPaint =
          Paint()
            ..color = AsgColors.brandPrimary.withValues(alpha: 0.16)
            ..style = PaintingStyle.fill;
      final strokePaint =
          Paint()
            ..color = AsgColors.brandPrimary
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.5
            ..strokeJoin = StrokeJoin.round;
      canvas.drawPath(polygonPath, fillPaint);
      canvas.drawPath(polygonPath, strokePaint);
    }

    // Puntos individuales por ámbito con su color semántico.
    for (final axis in geometry.axes) {
      final point = axis.point;
      if (point != null) {
        final outerDotPaint =
            Paint()
              ..color = AsgColors.surfaceDefault
              ..style = PaintingStyle.fill;
        final innerDotPaint =
            Paint()
              ..color = axis.color
              ..style = PaintingStyle.fill;
        final borderPaint =
            Paint()
              ..color = darkenAsgColor(axis.color)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.5;

        canvas.drawCircle(point, 5.5, outerDotPaint);
        canvas.drawCircle(point, 4.0, innerDotPaint);
        canvas.drawCircle(point, 4.0, borderPaint);
      }
    }

    final labelLayouts = computeAsgRadarLabelLayouts(
      geometry: geometry,
      size: size,
      textScaler: textScaler,
      labelStyle: labelStyle,
    );
    for (final layout in labelLayouts) {
      layout.painter.paint(canvas, layout.rect.topLeft);
    }
  }

  @override
  bool shouldRepaint(covariant AsgRadarChartPainter oldDelegate) {
    if (oldDelegate.textScaler != textScaler ||
        oldDelegate.labelStyle != labelStyle ||
        oldDelegate.tickStyle != tickStyle ||
        oldDelegate.ambits.length != ambits.length) {
      return true;
    }
    for (var i = 0; i < ambits.length; i++) {
      final a = ambits[i];
      final b = oldDelegate.ambits[i];
      if (a.ambitId != b.ambitId ||
          a.letter != b.letter ||
          a.ambitName != b.ambitName ||
          a.color != b.color ||
          a.score != b.score) {
        return true;
      }
    }
    return false;
  }
}

/// Punto proyectado de la serie temporal histórica.
class HistoryTimelinePoint {
  const HistoryTimelinePoint({
    required this.evaluationId,
    required this.utcDate,
    required this.xDays,
    required this.methodologyId,
    required this.methodologyVersion,
    required this.globalScore,
    required this.ambitScoresById,
  });

  final int evaluationId;
  final DateTime utcDate;
  final double xDays;
  final int? methodologyId;
  final String? methodologyVersion;
  final double? globalScore;
  final Map<int, double?> ambitScoresById;
}

/// Serie por ámbito en el historial temporal, identificada por [ambitId] estable.
class HistoryAmbitSeries {
  const HistoryAmbitSeries({
    required this.ambitId,
    required this.label,
    required this.color,
    required this.segments,
  });

  final int ambitId;
  final String label;
  final Color color;
  final List<List<FlSpot>> segments;
}

/// Geometría temporal pura para el gráfico de tendencia histórica.
///
/// Contrato de fechas: `HistoryEvaluationItem.date` es un `DateTime` no nulo
/// normalizado mediante `.toUtc()`. El orden cronológico y los desplazamientos
/// `xDays` se calculan en tiempo UTC real, sin usar índices ordinales.
class HistoryChartGeometry {
  const HistoryChartGeometry({
    required this.points,
    required this.minX,
    required this.maxX,
    required this.hasZeroSpan,
    required this.globalSegments,
    required this.ambitSeries,
    required this.hasIncompatibleMethodologies,
  });

  final List<HistoryTimelinePoint> points;
  final double minX;
  final double maxX;
  final bool hasZeroSpan;
  final List<List<FlSpot>> globalSegments;
  final List<HistoryAmbitSeries> ambitSeries;
  final bool hasIncompatibleMethodologies;
}

/// Solo se conectan evaluaciones consecutivas cuando ambas poseen metadatos
/// metodológicos suficientes (`methodologyId` y `methodologyVersion` no nulos
/// ni vacíos) y coinciden exactamente. Una evaluación sin metadatos suficientes
/// nunca actúa como puente entre metodologías.
bool _areMethodologiesCompatible(
  HistoryTimelinePoint a,
  HistoryTimelinePoint b,
) {
  final aId = a.methodologyId;
  final bId = b.methodologyId;
  final aVersion = a.methodologyVersion?.trim();
  final bVersion = b.methodologyVersion?.trim();
  if (aId == null ||
      bId == null ||
      aVersion == null ||
      bVersion == null ||
      aVersion.isEmpty ||
      bVersion.isEmpty) {
    return false;
  }
  return aId == bId && aVersion == bVersion;
}

List<List<FlSpot>> _buildSegmentedSpots(
  List<HistoryTimelinePoint> points,
  double? Function(HistoryTimelinePoint point) scoreSelector,
) {
  final segments = <List<FlSpot>>[];
  var current = <FlSpot>[];
  HistoryTimelinePoint? previousPoint;

  for (final point in points) {
    final score = scoreSelector(point);
    final isValid = score != null && isValidAsgScore(score);
    final isCompatible =
        previousPoint == null ||
        _areMethodologiesCompatible(previousPoint, point);

    if (!isCompatible && current.isNotEmpty) {
      segments.add(current);
      current = <FlSpot>[];
    }

    if (isValid) {
      current.add(FlSpot(point.xDays, score));
      previousPoint = point;
    } else {
      if (current.isNotEmpty) {
        segments.add(current);
        current = <FlSpot>[];
      }
      previousPoint = null;
    }
  }

  if (current.isNotEmpty) {
    segments.add(current);
  }
  return segments;
}

/// Resuelve el color de una serie histórica por ámbito sin inferir semántica a
/// partir de `ambitId`. El endpoint `/evaluation-dashboard` no expone color
/// por ámbito, por lo que únicamente se asignan tokens ASG cuando el nombre
/// verificable coincide con Ambiental, Social o Gobernanza; para ámbitos
/// desconocidos o personalizados se usa una paleta institucional neutra estable.
Color _historyAmbitColor(String label, int unknownFallbackIndex) {
  final normalized = label.trim().toLowerCase();
  if (normalized == 'ambiental' || normalized == 'environmental') {
    return AsgColors.ambitEnvironmental;
  }
  if (normalized == 'social') {
    return AsgColors.ambitSocial;
  }
  if (normalized == 'gobernanza' ||
      normalized == 'gobierno' ||
      normalized == 'governance') {
    return AsgColors.ambitGovernance;
  }
  const neutralFallbackPalette = <Color>[
    AsgColors.brandNavyLight,
    AsgColors.focus,
    AsgColors.iconMuted,
    AsgColors.warning,
  ];
  return neutralFallbackPalette[unknownFallbackIndex %
      neutralFallbackPalette.length];
}

/// Construye la geometría temporal pura sin mutar [items].
HistoryChartGeometry buildHistoryChartGeometry(
  List<HistoryEvaluationItem> items,
) {
  if (items.isEmpty) {
    return const HistoryChartGeometry(
      points: <HistoryTimelinePoint>[],
      minX: 0,
      maxX: 0,
      hasZeroSpan: true,
      globalSegments: <List<FlSpot>>[],
      ambitSeries: <HistoryAmbitSeries>[],
      hasIncompatibleMethodologies: false,
    );
  }

  final sorted = List<HistoryEvaluationItem>.of(items)..sort((a, b) {
    final timeCmp = a.date.toUtc().millisecondsSinceEpoch.compareTo(
      b.date.toUtc().millisecondsSinceEpoch,
    );
    if (timeCmp != 0) return timeCmp;
    return a.evaluationId.compareTo(b.evaluationId);
  });

  final baseMs = sorted.first.date.toUtc().millisecondsSinceEpoch;
  final ambitNamesById = <int, String>{};
  final points = <HistoryTimelinePoint>[];

  for (final item in sorted) {
    final utcDate = item.date.toUtc();
    final xDays =
        (utcDate.millisecondsSinceEpoch - baseMs) / Duration.millisecondsPerDay;
    final ambitScores = <int, double?>{};
    for (final ambit in item.ambits) {
      final score = ambit.score;
      ambitScores[ambit.ambitId] =
          score != null && isValidAsgScore(score) ? score : null;
      final trimmedName = ambit.ambitName?.trim();
      if (trimmedName != null && trimmedName.isNotEmpty) {
        ambitNamesById.putIfAbsent(ambit.ambitId, () => trimmedName);
      } else {
        ambitNamesById.putIfAbsent(
          ambit.ambitId,
          () => 'Ámbito ${ambit.ambitId}',
        );
      }
    }
    points.add(
      HistoryTimelinePoint(
        evaluationId: item.evaluationId,
        utcDate: utcDate,
        xDays: xDays,
        methodologyId: item.methodologyId,
        methodologyVersion: item.methodologyVersion,
        globalScore:
            item.globalScore != null && isValidAsgScore(item.globalScore)
                ? item.globalScore
                : null,
        ambitScoresById: ambitScores,
      ),
    );
  }

  var hasIncompatibleMethodologies = false;
  for (var i = 1; i < points.length; i++) {
    if (!_areMethodologiesCompatible(points[i - 1], points[i])) {
      hasIncompatibleMethodologies = true;
      break;
    }
  }

  final rawMinX = points.first.xDays;
  final rawMaxX = points.last.xDays;
  final hasZeroSpan = (rawMaxX - rawMinX).abs() < 1e-9;
  final chartMinX = hasZeroSpan ? rawMinX - 1.0 : rawMinX;
  final chartMaxX = hasZeroSpan ? rawMaxX + 1.0 : rawMaxX;

  final globalSegments = _buildSegmentedSpots(
    points,
    (point) => point.globalScore,
  );

  final orderedAmbitIds = ambitNamesById.keys.toList()..sort();
  final ambitSeries = <HistoryAmbitSeries>[];
  var unknownFallbackIndex = 0;
  for (var i = 0; i < orderedAmbitIds.length; i++) {
    final ambitId = orderedAmbitIds[i];
    final label = ambitNamesById[ambitId] ?? 'Ámbito $ambitId';
    final segments = _buildSegmentedSpots(
      points,
      (point) => point.ambitScoresById[ambitId],
    );
    if (segments.isEmpty) continue;
    final color = _historyAmbitColor(label, unknownFallbackIndex);
    final normalized = label.trim().toLowerCase();
    if (normalized != 'ambiental' &&
        normalized != 'environmental' &&
        normalized != 'social' &&
        normalized != 'gobernanza' &&
        normalized != 'gobierno' &&
        normalized != 'governance') {
      unknownFallbackIndex++;
    }
    ambitSeries.add(
      HistoryAmbitSeries(
        ambitId: ambitId,
        label: label,
        color: color,
        segments: segments,
      ),
    );
  }

  return HistoryChartGeometry(
    points: points,
    minX: chartMinX,
    maxX: chartMaxX,
    hasZeroSpan: hasZeroSpan,
    globalSegments: globalSegments,
    ambitSeries: ambitSeries,
    hasIncompatibleMethodologies: hasIncompatibleMethodologies,
  );
}

class AnalysisAmbitCharts extends StatelessWidget {
  const AnalysisAmbitCharts({super.key, required this.ambits});

  final List<ResultAmbit> ambits;

  @override
  Widget build(BuildContext context) {
    if (ambits.isEmpty) return const SizedBox.shrink();

    final orderedAmbits = orderAmbitsForRadar(ambits);
    final hasAnyValidBarScore = orderedAmbits.any(
      (a) => a.score != null && isValidAsgScore(a.score),
    );

    final barSummary = orderedAmbits
        .map((a) {
          final score = a.score;
          final label =
              score != null && isValidAsgScore(score)
                  ? '${score.toStringAsFixed(1)} / 10'
                  : 'N/D';
          return '${a.letter} · ${a.ambitName}: $label';
        })
        .join(', ');

    final barCard = AsgChartCard(
      title: 'Puntuación por ámbito',
      subtitle: 'Desempeño oficial en escala 0 a 10 puntos.',
      legend: Wrap(
        spacing: AsgSpacing.md,
        runSpacing: 4,
        children:
            orderedAmbits
                .map(
                  (a) => _LegendChip(
                    color: parseAsgColor(a.color),
                    label: '${a.letter} · ${a.ambitName}',
                  ),
                )
                .toList(),
      ),
      chart: Semantics(
        label: 'Gráfica de barras por ámbito: $barSummary',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!hasAnyValidBarScore)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: AsgSpacing.sm),
                child: Text(
                  'Sin puntuaciones válidas disponibles para graficar.',
                  style: AsgTypography.bodySecondary,
                ),
              )
            else
              SizedBox(
                height: 190,
                child: BarChart(
                  BarChartData(
                    minY: 0,
                    maxY: 10,
                    barTouchData: BarTouchData(
                      enabled: true,
                      touchTooltipData: BarTouchTooltipData(
                        getTooltipItem: (group, groupIndex, rod, rodIndex) {
                          final item = orderedAmbits[group.x.toInt()];
                          return BarTooltipItem(
                            '${item.letter} · ${item.ambitName}\n'
                            '${rod.toY.toStringAsFixed(1)} / 10',
                            const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                              fontSize: 12,
                            ),
                          );
                        },
                      ),
                    ),
                    gridData: FlGridData(
                      show: true,
                      horizontalInterval: 2,
                      drawVerticalLine: false,
                      getDrawingHorizontalLine:
                          (_) => const FlLine(
                            color: AsgColors.borderSubtle,
                            strokeWidth: 1,
                          ),
                    ),
                    borderData: FlBorderData(show: false),
                    titlesData: FlTitlesData(
                      topTitles: const AxisTitles(
                        sideTitles: SideTitles(showTitles: false),
                      ),
                      rightTitles: const AxisTitles(
                        sideTitles: SideTitles(showTitles: false),
                      ),
                      leftTitles: AxisTitles(
                        sideTitles: SideTitles(
                          showTitles: true,
                          reservedSize: 28,
                          interval: 2,
                          getTitlesWidget:
                              (v, _) => Text(
                                v.toInt().toString(),
                                style: const TextStyle(
                                  color: AsgColors.textMuted,
                                  fontSize: 11,
                                ),
                              ),
                        ),
                      ),
                      bottomTitles: AxisTitles(
                        sideTitles: SideTitles(
                          showTitles: true,
                          reservedSize: 34,
                          getTitlesWidget: (v, _) {
                            final i = v.toInt();
                            if (i < 0 || i >= orderedAmbits.length) {
                              return const SizedBox.shrink();
                            }
                            final item = orderedAmbits[i];
                            final score = item.score;
                            final isMissing =
                                score == null || !isValidAsgScore(score);
                            return Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(
                                isMissing
                                    ? '${item.letter} (N/D)'
                                    : item.letter,
                                style: TextStyle(
                                  color: darkenAsgColor(
                                    parseAsgColor(item.color),
                                  ),
                                  fontSize: isMissing ? 10.5 : 12,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                    barGroups: List.generate(orderedAmbits.length, (i) {
                      final item = orderedAmbits[i];
                      final score = item.score;
                      return BarChartGroupData(
                        x: i,
                        barRods: [
                          if (score != null && isValidAsgScore(score))
                            BarChartRodData(
                              toY: score,
                              color: parseAsgColor(item.color),
                              width: 28,
                              borderRadius: const BorderRadius.vertical(
                                top: Radius.circular(6),
                              ),
                              backDrawRodData: BackgroundBarChartRodData(
                                show: true,
                                toY: 10,
                                color: AsgColors.trackBackground,
                              ),
                            ),
                        ],
                      );
                    }),
                  ),
                ),
              ),
            const SizedBox(height: AsgSpacing.xs),
            _AccessibleScoreWrap(
              entries:
                  orderedAmbits.map((a) {
                    final score = a.score;
                    final text =
                        score != null && isValidAsgScore(score)
                            ? '${score.toStringAsFixed(1)} / 10'
                            : 'N/D';
                    return '${a.letter}: $text';
                  }).toList(),
            ),
          ],
        ),
      ),
    );

    if (orderedAmbits.length < 3) return barCard;

    final hasCompleteProfile = orderedAmbits.every(
      (a) => a.score != null && isValidAsgScore(a.score),
    );
    final textScaler = MediaQuery.textScalerOf(context);
    final radarCard = AsgChartCard(
      title: 'Balance dimensional ASG',
      subtitle:
          hasCompleteProfile
              ? 'Equilibrio relativo entre los ámbitos evaluados.'
              : 'Perfil incompleto: se muestran los ámbitos disponibles sin polígono de cierre.',
      chart: Semantics(
        label: 'Radar dimensional ASG: $barSummary',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              height: 230,
              width: double.infinity,
              child: ExcludeSemantics(
                child: CustomPaint(
                  painter: AsgRadarChartPainter(
                    ambits: orderedAmbits,
                    textScaler: textScaler,
                  ),
                ),
              ),
            ),
            const SizedBox(height: AsgSpacing.xs),
            _AccessibleScoreWrap(
              entries:
                  orderedAmbits.map((a) {
                    final score = a.score;
                    final text =
                        score != null && isValidAsgScore(score)
                            ? '${score.toStringAsFixed(1)} / 10'
                            : 'N/D';
                    return '${a.letter} · ${a.ambitName}: $text';
                  }).toList(),
            ),
          ],
        ),
      ),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = textScaler.scale(1.0).clamp(1.0, 2.0);
        final minParallelWidth = 760.0 * scale;
        if (constraints.maxWidth >= minParallelWidth) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: barCard),
              const SizedBox(width: AsgSpacing.md),
              Expanded(child: radarCard),
            ],
          );
        }
        return Column(
          children: [barCard, const SizedBox(height: AsgSpacing.md), radarCard],
        );
      },
    );
  }
}

class HistoryEvolutionChartCard extends StatelessWidget {
  const HistoryEvolutionChartCard({
    super.key,
    required this.chronologicalItems,
  });

  final List<HistoryEvaluationItem> chronologicalItems;

  @override
  Widget build(BuildContext context) {
    if (chronologicalItems.isEmpty) return const SizedBox.shrink();

    final geometry = buildHistoryChartGeometry(chronologicalItems);
    final hasAnySeries =
        geometry.globalSegments.isNotEmpty || geometry.ambitSeries.isNotEmpty;

    final dateFmt = DateFormat('dd/MM/yy');
    final allAmbitLabelsById = <int, String>{};
    for (final item in chronologicalItems) {
      for (final ambit in item.ambits) {
        final trimmed = ambit.ambitName?.trim();
        allAmbitLabelsById.putIfAbsent(
          ambit.ambitId,
          () =>
              (trimmed != null && trimmed.isNotEmpty)
                  ? trimmed
                  : 'Ámbito ${ambit.ambitId}',
        );
      }
    }
    final allOrderedAmbitIds = allAmbitLabelsById.keys.toList()..sort();

    final timestampCounts = <int, int>{};
    for (final point in geometry.points) {
      final ms = point.utcDate.millisecondsSinceEpoch;
      timestampCounts[ms] = (timestampCounts[ms] ?? 0) + 1;
    }

    final summaryEntries = <String>[
      if (geometry.hasIncompatibleMethodologies)
        'Separación metodológica: las series no se conectan entre metodologías incompatibles o sin metadatos suficientes.',
      ...geometry.points.map((point) {
        final hasDuplicateDate =
            (timestampCounts[point.utcDate.millisecondsSinceEpoch] ?? 0) > 1;
        final idSuffix = hasDuplicateDate ? ' (#${point.evaluationId})' : '';
        final globalText =
            point.globalScore != null
                ? '${point.globalScore!.toStringAsFixed(1)} / 10'
                : 'N/D';
        final ambitParts = allOrderedAmbitIds.map((ambitId) {
          final label = allAmbitLabelsById[ambitId] ?? 'Ámbito $ambitId';
          final score = point.ambitScoresById[ambitId];
          final text =
              score != null ? '${score.toStringAsFixed(1)} / 10' : 'N/D';
          return '$label: $text';
        });
        final parts = <String>['Global: $globalText', ...ambitParts];
        if (geometry.hasIncompatibleMethodologies) {
          final methId = point.methodologyId?.toString() ?? 'N/D';
          final methVer = point.methodologyVersion?.trim();
          final methLabel =
              methVer != null && methVer.isNotEmpty
                  ? 'Metodología $methId ($methVer)'
                  : 'Metodología $methId';
          parts.add(methLabel);
        }
        return '${dateFmt.format(point.utcDate)}$idSuffix — ${parts.join(' · ')}';
      }),
    ];

    if (!hasAnySeries) {
      return AsgChartCard(
        title: 'Tendencia histórica global',
        subtitle:
            geometry.hasIncompatibleMethodologies
                ? 'Puntuación por fecha UTC (series separadas por metodología).'
                : 'Puntuación global por fecha de evaluación completada.',
        chart: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Sin puntuaciones válidas disponibles en el historial.',
              style: AsgTypography.bodySecondary,
            ),
            if (summaryEntries.isNotEmpty) ...[
              const SizedBox(height: AsgSpacing.xs),
              _AccessibleScoreWrap(entries: summaryEntries),
            ],
          ],
        ),
      );
    }

    final textScaler = MediaQuery.textScalerOf(context);
    final scale = textScaler.scale(1.0).clamp(1.0, 2.0);

    final seriesEntries = <({String label, Color color, LineChartBarData bar})>[
      for (final spots in geometry.globalSegments)
        (
          label: 'Global',
          color: AsgColors.brandPrimary,
          bar: LineChartBarData(
            spots: spots,
            isCurved: false,
            color: AsgColors.brandPrimary,
            barWidth: 3,
            dotData: const FlDotData(show: true),
            belowBarData: BarAreaData(
              show: true,
              color: AsgColors.brandPrimary.withValues(alpha: 0.08),
            ),
          ),
        ),
      for (final series in geometry.ambitSeries)
        for (final spots in series.segments)
          (
            label: series.label,
            color: series.color,
            bar: LineChartBarData(
              spots: spots,
              isCurved: false,
              color: series.color,
              barWidth: 2,
              dashArray: const <int>[5, 3],
              dotData: const FlDotData(show: true),
            ),
          ),
    ];

    final legendItems = <Widget>[
      if (geometry.globalSegments.isNotEmpty)
        const _LegendChip(color: AsgColors.brandPrimary, label: 'Global'),
      for (final series in geometry.ambitSeries)
        _LegendChip(color: series.color, label: series.label),
    ];

    return AsgChartCard(
      title: 'Tendencia histórica global',
      subtitle:
          geometry.hasIncompatibleMethodologies
              ? 'Puntuación por fecha UTC (series separadas por metodología).'
              : 'Puntuación global y por ámbito en línea temporal real.',
      legend:
          legendItems.isEmpty
              ? null
              : Wrap(
                spacing: AsgSpacing.md,
                runSpacing: 4,
                children: legendItems,
              ),
      chart: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final span = geometry.maxX - geometry.minX;
              final maxLabels = (constraints.maxWidth / (64.0 * scale))
                  .floor()
                  .clamp(2, 6);
              final labelInterval =
                  geometry.hasZeroSpan
                      ? 1.0
                      : math.max(1.0, span / (maxLabels - 1));
              final baseUtc = geometry.points.first.utcDate;

              return ExcludeSemantics(
                child: SizedBox(
                  height: 220,
                  child: LineChart(
                    LineChartData(
                      minX: geometry.minX,
                      maxX: geometry.maxX,
                      minY: 0,
                      maxY: 10,
                      lineTouchData: LineTouchData(
                        enabled: true,
                        touchTooltipData: LineTouchTooltipData(
                          getTooltipItems: (touchedSpots) {
                            return touchedSpots.map((spot) {
                              final entry = seriesEntries[spot.barIndex];
                              final date = baseUtc.add(
                                Duration(
                                  milliseconds:
                                      (spot.x * Duration.millisecondsPerDay)
                                          .round(),
                                ),
                              );
                              return LineTooltipItem(
                                '${entry.label} (${dateFmt.format(date)})\n'
                                '${spot.y.toStringAsFixed(1)} / 10',
                                const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 11.5,
                                ),
                              );
                            }).toList();
                          },
                        ),
                      ),
                      gridData: FlGridData(
                        show: true,
                        horizontalInterval: 2,
                        drawVerticalLine: false,
                        getDrawingHorizontalLine:
                            (_) => const FlLine(
                              color: AsgColors.borderSubtle,
                              strokeWidth: 1,
                            ),
                      ),
                      borderData: FlBorderData(show: false),
                      titlesData: FlTitlesData(
                        topTitles: const AxisTitles(
                          sideTitles: SideTitles(showTitles: false),
                        ),
                        rightTitles: const AxisTitles(
                          sideTitles: SideTitles(showTitles: false),
                        ),
                        leftTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            reservedSize: 28,
                            interval: 2,
                            getTitlesWidget:
                                (v, _) => Text(
                                  v.toInt().toString(),
                                  style: const TextStyle(
                                    color: AsgColors.textMuted,
                                    fontSize: 11,
                                  ),
                                ),
                          ),
                        ),
                        bottomTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            reservedSize: 30,
                            interval: labelInterval,
                            getTitlesWidget: (v, meta) {
                              if (geometry.hasZeroSpan && v.abs() > 0.05) {
                                return const SizedBox.shrink();
                              }
                              final date = baseUtc.add(
                                Duration(
                                  milliseconds:
                                      (v * Duration.millisecondsPerDay).round(),
                                ),
                              );
                              return Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: Text(
                                  DateFormat('dd/MM').format(date),
                                  style: const TextStyle(
                                    color: AsgColors.textMuted,
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                      lineBarsData: seriesEntries.map((e) => e.bar).toList(),
                    ),
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: AsgSpacing.xs),
          _AccessibleScoreWrap(entries: summaryEntries),
        ],
      ),
    );
  }
}

class BenchmarkComparisonChartCard extends StatelessWidget {
  const BenchmarkComparisonChartCard({
    super.key,
    required this.benchmark,
    required this.companyResult,
  });

  final BenchmarkResult benchmark;
  final EvaluationResult? companyResult;

  @override
  Widget build(BuildContext context) {
    final companyScoresById = <int, double>{
      for (final a in companyResult?.ambits ?? const <ResultAmbit>[])
        if (a.score case final score? when isValidAsgScore(score))
          a.ambitId: score,
    };

    final hasAnyComparableValue = benchmark.ambits.any((item) {
      final own = companyScoresById[item.ambitId];
      final avg = item.average;
      return own != null || (avg != null && isValidAsgScore(avg));
    });

    final accessibleEntries =
        benchmark.ambits.map((item) {
          final own = companyScoresById[item.ambitId];
          final avg = item.average;
          final ownLabel =
              own != null ? '${own.toStringAsFixed(1)} / 10' : 'N/D';
          final avgLabel =
              avg != null && isValidAsgScore(avg)
                  ? '${avg.toStringAsFixed(1)} / 10'
                  : 'N/D';
          return '${item.letter} · ${item.name} — Mi empresa: $ownLabel | Promedio grupo: $avgLabel';
        }).toList();

    return AsgChartCard(
      title: 'Mi empresa vs grupo comparable',
      subtitle: 'Comparación directa por ámbito frente al promedio sectorial.',
      legend: Wrap(
        spacing: AsgSpacing.md,
        runSpacing: 4,
        children: const [
          _LegendChip(color: AsgColors.brandPrimary, label: 'Mi empresa'),
          _LegendChip(color: AsgColors.brandAccent, label: 'Promedio grupo'),
        ],
      ),
      chart: Semantics(
        label: 'Benchmark por ámbito: ${accessibleEntries.join('; ')}',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (benchmark.ambits.isEmpty || !hasAnyComparableValue)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: AsgSpacing.sm),
                child: Text(
                  'Sin datos comparables disponibles.',
                  style: AsgTypography.bodySecondary,
                ),
              )
            else
              SizedBox(
                height: 210,
                child: BarChart(
                  BarChartData(
                    minY: 0,
                    maxY: 10,
                    barTouchData: BarTouchData(
                      enabled: true,
                      touchTooltipData: BarTouchTooltipData(
                        getTooltipItem: (group, groupIndex, rod, rodIndex) {
                          final item = benchmark.ambits[group.x.toInt()];
                          final seriesLabel =
                              rod.color == AsgColors.brandPrimary
                                  ? 'Mi empresa'
                                  : 'Promedio grupo';
                          return BarTooltipItem(
                            '${item.letter} · $seriesLabel\n'
                            '${rod.toY.toStringAsFixed(1)} / 10',
                            const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                              fontSize: 12,
                            ),
                          );
                        },
                      ),
                    ),
                    gridData: FlGridData(
                      show: true,
                      horizontalInterval: 2,
                      drawVerticalLine: false,
                      getDrawingHorizontalLine:
                          (_) => const FlLine(
                            color: AsgColors.borderSubtle,
                            strokeWidth: 1,
                          ),
                    ),
                    borderData: FlBorderData(show: false),
                    titlesData: FlTitlesData(
                      topTitles: const AxisTitles(
                        sideTitles: SideTitles(showTitles: false),
                      ),
                      rightTitles: const AxisTitles(
                        sideTitles: SideTitles(showTitles: false),
                      ),
                      leftTitles: AxisTitles(
                        sideTitles: SideTitles(
                          showTitles: true,
                          reservedSize: 28,
                          interval: 2,
                          getTitlesWidget:
                              (v, _) => Text(
                                v.toInt().toString(),
                                style: const TextStyle(
                                  color: AsgColors.textMuted,
                                  fontSize: 11,
                                ),
                              ),
                        ),
                      ),
                      bottomTitles: AxisTitles(
                        sideTitles: SideTitles(
                          showTitles: true,
                          reservedSize: 32,
                          getTitlesWidget: (v, _) {
                            final idx = v.toInt();
                            if (idx < 0 || idx >= benchmark.ambits.length) {
                              return const SizedBox.shrink();
                            }
                            final item = benchmark.ambits[idx];
                            final ownScore = companyScoresById[item.ambitId];
                            final groupAvg = item.average;
                            final bothMissing =
                                ownScore == null &&
                                (groupAvg == null ||
                                    !isValidAsgScore(groupAvg));
                            return Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: Text(
                                bothMissing
                                    ? '${item.letter} (N/D)'
                                    : item.letter,
                                style: TextStyle(
                                  color: AsgColors.brandPrimary,
                                  fontWeight: FontWeight.w800,
                                  fontSize: bothMissing ? 10.5 : 12,
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                    barGroups: List.generate(benchmark.ambits.length, (i) {
                      final item = benchmark.ambits[i];
                      final ownScore = companyScoresById[item.ambitId];
                      final groupAvg = item.average;
                      return BarChartGroupData(
                        x: i,
                        barsSpace: 6,
                        barRods: [
                          if (ownScore != null)
                            BarChartRodData(
                              toY: ownScore,
                              color: AsgColors.brandPrimary,
                              width: 14,
                              borderRadius: const BorderRadius.vertical(
                                top: Radius.circular(4),
                              ),
                            ),
                          if (groupAvg != null && isValidAsgScore(groupAvg))
                            BarChartRodData(
                              toY: groupAvg,
                              color: AsgColors.brandAccent,
                              width: 14,
                              borderRadius: const BorderRadius.vertical(
                                top: Radius.circular(4),
                              ),
                            ),
                        ],
                      );
                    }),
                  ),
                ),
              ),
            if (accessibleEntries.isNotEmpty) ...[
              const SizedBox(height: AsgSpacing.xs),
              _AccessibleScoreWrap(entries: accessibleEntries),
            ],
          ],
        ),
      ),
    );
  }
}

class _AccessibleScoreWrap extends StatelessWidget {
  const _AccessibleScoreWrap({required this.entries});

  final List<String> entries;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: AsgSpacing.md,
      runSpacing: 4,
      children:
          entries
              .map(
                (entry) => Text(
                  entry,
                  style: const TextStyle(
                    color: AsgColors.textSecondary,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              )
              .toList(),
    );
  }
}

class _LegendChip extends StatelessWidget {
  const _LegendChip({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(3),
          ),
        ),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            label,
            style: const TextStyle(
              color: AsgColors.textSecondary,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}
