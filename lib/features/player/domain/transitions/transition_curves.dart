import 'dart:math' as math;

import 'transition_plan.dart';

/// Gain shapes of a transition, matching the native mixer's
/// `GainRamp.shape` (android `mix/GainAutomation.kt`) for a full 1 → 0
/// fade-out and a 0 → 1 fade-in, and the crossover point C they imply.
abstract final class TransitionCurves {
  /// The exponential curve's floor (-60 dB), as in the mixer.
  static const double exponentialFloor = 0.001;

  /// Gains this close count as equal: cos and sin of a quarter turn differ
  /// in the last bit, and C of a symmetric pair must be its midpoint.
  static const double gainTolerance = 1e-9;

  /// The fade-out gain at [t] (0..1 through the overlap).
  static double fadeOutGain(TransitionCurve curve, double t) =>
      _ramp(curve, 1, 0, t.clamp(0, 1).toDouble());

  /// The fade-in gain at [t] (0..1 through the overlap).
  static double fadeInGain(TransitionCurve curve, double t) =>
      _ramp(curve, 0, 1, t.clamp(0, 1).toDouble());

  /// C (D3 R-1): the first instant, from the overlap start, at which the
  /// incoming gain reaches the outgoing gain. Searched at 1 ms resolution,
  /// so it is exact to the millisecond for any pair of curves; for a
  /// symmetric pair (equal-power with equal-power) it is the midpoint.
  static Duration crossoverOffset(
    Duration overlap, {
    TransitionCurve outCurve = TransitionCurve.equalPower,
    TransitionCurve inCurve = TransitionCurve.equalPower,
  }) {
    final total = overlap.inMilliseconds;
    if (total <= 0) return Duration.zero;
    // Both curves are monotonic, so the gap (in - out) only rises: a
    // binary search finds its first non-negative millisecond.
    var low = 0;
    var high = total;
    while (low < high) {
      final mid = (low + high) ~/ 2;
      final t = mid / total;
      if (fadeInGain(inCurve, t) + gainTolerance >= fadeOutGain(outCurve, t)) {
        high = mid;
      } else {
        low = mid + 1;
      }
    }
    return Duration(milliseconds: low);
  }

  static double _ramp(TransitionCurve curve, double from, double to, double t) {
    switch (curve) {
      case TransitionCurve.linear:
        return from + (to - from) * t;
      case TransitionCurve.equalPower:
        final a = t * math.pi / 2;
        return from * math.cos(a) + to * math.sin(a);
      case TransitionCurve.exponential:
        if (t >= 1) return to;
        final start = math.max(from, exponentialFloor);
        final end = math.max(to, exponentialFloor);
        final g = start * math.pow(end / start, t);
        return g.clamp(0, math.max(start, end)).toDouble();
    }
  }
}
