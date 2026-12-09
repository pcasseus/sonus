import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../application/models/pulse/pulse_period.dart';
import '../../application/models/pulse/pulse_period_data.dart';
import 'pulse_colors.dart';
import 'pulse_ring_layout.dart';

/// One spoke as drawn in the current animation frame.
@immutable
class PulseSpokeFrame {
  const PulseSpokeFrame({
    required this.state,
    required this.fraction,
    required this.tip,
    required this.itemFraction,
    required this.ghostFraction,
    required this.hasValue,
  });

  final PulseDayState state;
  final double fraction;
  final Color tip;
  final double itemFraction;
  final double? ghostFraction;
  final bool hasValue;
}

/// Paints the Pulse ring. Purely presentational: every length and colour
/// comes from [PulseRingLayout] (real data), interpolated by the hero's
/// animations only between two real states.
class PulseRingPainter extends CustomPainter {
  PulseRingPainter({
    required this.period,
    required this.spokes,
    required this.palette,
    required this.ramp,
    required this.averageFraction,
    required this.ghostOpacity,
    required this.itemActive,
    required this.itemColor,
    required this.selected,
    required this.haloColor,
    this.selectionProgress = 1,
    this.selectionGlowColor,
  });

  final PulsePeriod period;
  final List<PulseSpokeFrame> spokes;
  final PulsePalette palette;
  final PulseRamp ramp;
  final double averageFraction;
  final double ghostOpacity;
  final bool itemActive;
  final Color itemColor;
  final int? selected;
  final Color haloColor;

  /// How far the selected day's feedback has arrived (0 to 1): its glow and
  /// marker ease in once per selection, never in a loop. Always 1 under
  /// reduced motion.
  final double selectionProgress;

  /// The selected spoke's glow (the measure's colour, or the open item's
  /// artwork accent); drawn only where [PulsePalette.allowGlow] (never
  /// under Low effects, High contrast or Decoration Off).
  final Color? selectionGlowColor;

  /// The selection marker sits just outside the ring, inside its margin.
  static const double markerGap = 3;

  /// Others dim to 55% around a selected day, and to 62% around an open
  /// item (spec §3.1–3.2).
  static const double dayDim = 0.55;
  static const double itemDim = 0.62;

  @override
  void paint(Canvas canvas, Size size) {
    final g = PulseRingGeometry.of(period, size);
    final len = g.maxLength;

    if (palette.haloStrength > 0) {
      canvas.drawCircle(
        g.center,
        g.outerRadius * 1.08,
        Paint()
          ..shader =
              RadialGradient(
                colors: [
                  haloColor.withValues(alpha: palette.haloStrength),
                  haloColor.withValues(alpha: 0),
                ],
              ).createShader(
                Rect.fromCircle(center: g.center, radius: g.outerRadius * 1.08),
              ),
      );
    }

    canvas.drawCircle(
      g.center,
      g.innerRadius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = palette.textSecondary.withValues(alpha: 0.28),
    );

    if (averageFraction > 0) {
      final r = g.innerRadius + averageFraction * len;
      final dots = (2 * math.pi * r / 7).floor().clamp(12, 400);
      final dotPaint = Paint()
        ..color = palette.textSecondary.withValues(alpha: 0.5);
      for (var i = 0; i < dots; i++) {
        canvas.drawCircle(g.point(2 * math.pi * i / dots, r), 0.9, dotPaint);
      }
    }

    // Comparison ghost: dashed, lightest step, same scale.
    if (ghostOpacity > 0) {
      final ghostPaint = Paint()
        ..strokeWidth = math.max(1, g.spokeWidth * 0.6)
        ..strokeCap = StrokeCap.butt
        ..color = (palette.highContrast ? palette.textSecondary : ramp.lightest)
            .withValues(alpha: 0.5 * ghostOpacity);
      for (var i = 0; i < spokes.length; i++) {
        final ghost = spokes[i].ghostFraction;
        if (ghost == null || ghost <= 0) continue;
        _dashed(
          canvas,
          g.point(g.angles[i], g.innerRadius),
          g.point(g.angles[i], g.innerRadius + ghost * len),
          ghostPaint,
        );
      }
    }

    final dim = selected != null
        ? dayDim
        : itemActive
        ? itemDim
        : 1.0;

    for (var i = 0; i < spokes.length; i++) {
      final spoke = spokes[i];
      final angle = g.angles[i];
      final start = g.point(angle, g.innerRadius);
      final isSelected = selected == i;
      switch (spoke.state) {
        case PulseDayState.future:
          continue;
        case PulseDayState.beforeHistory:
          // A short hatched stub: never a zero (rule 2).
          final hatch = Paint()
            ..strokeWidth = math.max(1, g.spokeWidth * 0.5)
            ..color = palette.textSecondary.withValues(
              alpha: (isSelected ? 0.9 : 0.35),
            );
          for (var k = 0; k < 3; k++) {
            canvas.drawLine(
              g.point(angle, g.innerRadius + 2 + k * 4),
              g.point(angle, g.innerRadius + 4 + k * 4),
              hatch,
            );
          }
          continue;
        case PulseDayState.recorded:
          break;
      }

      if (!spoke.hasValue || spoke.fraction <= 0) {
        canvas.drawCircle(
          start,
          math.max(1.2, g.spokeWidth * 0.45),
          Paint()
            ..color = (isSelected ? palette.text : palette.textSecondary)
                .withValues(alpha: isSelected ? 1 : 0.6 * dim),
        );
        continue;
      }

      final end = g.point(angle, g.innerRadius + spoke.fraction * len);
      final alpha = isSelected ? 1.0 : dim;
      final paint = Paint()
        ..strokeWidth = g.spokeWidth
        ..strokeCap = StrokeCap.round;

      if (isSelected) {
        if (palette.allowGlow && selectionProgress > 0) {
          // A soft halo in the measure's colour around the bright spoke.
          canvas.drawLine(
            start,
            end,
            Paint()
              ..strokeWidth = math.max(g.spokeWidth * 3, 4)
              ..strokeCap = StrokeCap.round
              ..color = (selectionGlowColor ?? palette.text).withValues(
                alpha: 0.5 * selectionProgress,
              )
              ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
          );
        }
        paint.color = palette.text;
      } else if (ramp.fill == PulseFill.gradient) {
        // Along the spoke itself: base at the inner ring, tip outward.
        paint.shader = ui.Gradient.linear(start, end, [
          ramp.base.withValues(alpha: alpha),
          spoke.tip.withValues(alpha: alpha),
        ]);
      } else {
        paint.color = spoke.tip.withValues(alpha: alpha);
      }
      canvas.drawLine(start, end, paint);

      if (isSelected && palette.highContrast) {
        canvas.drawCircle(
          end,
          g.spokeWidth,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5
            ..color = palette.text,
        );
      }

      // The selected item's part, from the inner ring outward; a subset of
      // the spoke by construction.
      if (itemActive && spoke.itemFraction > 0) {
        final itemEnd = g.point(
          angle,
          g.innerRadius + spoke.itemFraction * len,
        );
        if (palette.allowGlow) {
          canvas.drawLine(
            start,
            itemEnd,
            Paint()
              ..strokeWidth = g.spokeWidth * 2.2
              ..strokeCap = StrokeCap.round
              ..color = itemColor.withValues(alpha: 0.3)
              ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
          );
        }
        canvas.drawLine(
          start,
          itemEnd,
          Paint()
            ..strokeWidth = palette.itemOutlineOnly
                ? g.spokeWidth + 1.5
                : g.spokeWidth
            ..strokeCap = StrokeCap.round
            ..style = PaintingStyle.stroke
            ..color = itemColor,
        );
      }
    }

    _paintSelection(canvas, g);
  }

  /// Where the selected day's marker dot sits for a ring of [size], or
  /// null without a selection: just beyond the spoke's tip in the month
  /// view, on the month arc just outside the ring in the year view.
  Offset? markerCentre(Size size) {
    final index = selected;
    final g = PulseRingGeometry.of(period, size);
    if (index == null || index < 0 || index >= g.angles.length) return null;
    return g.point(g.angles[index], _markerRadius(g, index));
  }

  double _markerRadius(PulseRingGeometry g, int index) {
    final outside = g.outerRadius + markerGap;
    if (period.kind == PulsePeriodKind.year || index >= spokes.length) {
      return outside;
    }
    final tip = g.innerRadius + spokes[index].fraction * g.maxLength;
    return math.min(outside, tip + math.max(g.spokeWidth, 2) + markerGap);
  }

  /// The selected day's marker: a dot just beyond its spoke, and in the
  /// year view an arc over its month (the month "Open" opens). Plain
  /// strokes, so they show in every mode, high contrast included.
  void _paintSelection(Canvas canvas, PulseRingGeometry g) {
    final index = selected;
    if (index == null || index < 0 || index >= g.angles.length) return;
    final t = selectionProgress.clamp(0.0, 1.0);
    final r = g.outerRadius + markerGap;
    final strong = palette.highContrast ? 1.0 : 0.9;
    if (period.kind == PulsePeriodKind.year) {
      final days = period.days;
      final month = days[index].month;
      final first = days.indexWhere((d) => d.month == month);
      final last = days.lastIndexWhere((d) => d.month == month);
      final half = g.angles.length > 1
          ? (g.angles[1] - g.angles[0]).abs() / 2
          : 0.0;
      final from = g.angles[first] - half;
      final sweep = g.angles[last] + half - from;
      canvas.drawArc(
        Rect.fromCircle(center: g.center, radius: r),
        // Canvas angles start at 3 o'clock; the ring's at 12.
        from - math.pi / 2,
        sweep,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = palette.highContrast ? 2.5 : 2
          ..strokeCap = StrokeCap.round
          ..color = palette.text.withValues(
            alpha: (palette.highContrast ? 1.0 : 0.5) * t,
          ),
      );
    }
    canvas.drawCircle(
      g.point(g.angles[index], _markerRadius(g, index)),
      2.4 * (0.6 + 0.4 * t),
      Paint()..color = palette.text.withValues(alpha: strong * t),
    );
  }

  void _dashed(Canvas canvas, Offset a, Offset b, Paint paint) {
    final total = (b - a).distance;
    if (total <= 0) return;
    final dir = (b - a) / total;
    const dash = 3.0;
    const gap = 3.0;
    for (var d = 0.0; d < total; d += dash + gap) {
      canvas.drawLine(a + dir * d, a + dir * math.min(d + dash, total), paint);
    }
  }

  @override
  bool shouldRepaint(PulseRingPainter old) =>
      old.spokes != spokes ||
      old.selected != selected ||
      old.ghostOpacity != ghostOpacity ||
      old.itemActive != itemActive ||
      old.itemColor != itemColor ||
      old.palette != palette ||
      old.ramp != ramp ||
      old.period != period ||
      old.averageFraction != averageFraction ||
      old.haloColor != haloColor ||
      old.selectionProgress != selectionProgress ||
      old.selectionGlowColor != selectionGlowColor;
}
