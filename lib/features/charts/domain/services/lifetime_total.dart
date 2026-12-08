import '../models/chart_correction.dart';

/// A song's lifetime total as the Sonus 100 counts it (App Update 1.5
/// Expression, B7): its counted plays and the adjustments and resets in
/// force, applied in time order (a play first at the very same instant)
/// and never below zero. The lifetime ranking engine and the weekly
/// replays apply the same rule, so every screen agrees.
abstract final class LifetimeTotal {
  static int of({
    required Iterable<DateTime> plays,
    Iterable<ChartCountCorrection> corrections = const [],
  }) {
    final changes = corrections.toList(growable: false);
    if (changes.isEmpty) return plays.length;
    final events =
        <(DateTime, int, bool)>[
          for (final at in plays) (at.toUtc(), 1, false),
          for (final change in changes)
            (change.atUtc.toUtc(), change.countDelta, true),
        ]..sort((a, b) {
          final byTime = a.$1.compareTo(b.$1);
          if (byTime != 0 || a.$3 == b.$3) return byTime;
          return a.$3 ? 1 : -1;
        });
    var total = 0;
    for (final (_, delta, _) in events) {
      total += delta;
      if (total < 0) total = 0;
    }
    return total;
  }
}
