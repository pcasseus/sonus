import 'dart:math' as math;

/// Read-only questions about an F0-2 energy curve (RMS dBFS, one point per
/// 100 ms on the decoded timeline). Used by Fusion to tell fade-out tails
/// from hard endings and to find intentional pauses.
///
/// Every answer is a heuristic on the mono analysis stream; musical quality
/// is only proven by listening QA.
class EnergyProfile {
  EnergyProfile(List<double> levelsDbfs)
    : _levels = List.unmodifiable(levelsDbfs),
      bodyDbfs = _percentile(levelsDbfs, bodyPercentile);

  static const int pointsPerSecond = 10;
  static const Duration pointDuration = Duration(milliseconds: 100);

  /// The "body" level is this percentile of every point above the floor:
  /// robust to quiet intros, outros and pauses.
  static const double bodyPercentile = 0.75;

  /// Points at or below this hold no energy (F0-2 `EnergyCurve.floorDbfs`).
  static const double floorDbfs = -120;

  final List<double> _levels;

  /// The typical loud level of the recording; [floorDbfs] when the curve
  /// holds no energy.
  final double bodyDbfs;

  int get length => _levels.length;

  Duration get end => pointDuration * _levels.length;

  bool get isEmpty => _levels.isEmpty;

  /// The level at [time], or [floorDbfs] outside the curve.
  double levelAt(Duration time) {
    final index = _indexOf(time);
    if (index < 0 || index >= _levels.length) return floorDbfs;
    return _levels[index];
  }

  /// The mean level (in dB) over [from, to); [floorDbfs] when empty.
  double meanDb(Duration from, Duration to) {
    final first = math.max(0, _indexOf(from));
    final last = math.min(_levels.length, _ceilIndexOf(to));
    if (last <= first) return floorDbfs;
    var sum = 0.0;
    for (var i = first; i < last; i++) {
      sum += _levels[i];
    }
    return sum / (last - first);
  }

  /// The highest level over [from, to); [floorDbfs] when empty.
  double maxDb(Duration from, Duration to) {
    final first = math.max(0, _indexOf(from));
    final last = math.min(_levels.length, _ceilIndexOf(to));
    var best = floorDbfs;
    for (var i = first; i < last; i++) {
      if (_levels[i] > best) best = _levels[i];
    }
    return best;
  }

  /// The end of the last point at or above [levelDbfs] before [before], or
  /// null when none is.
  Duration? lastTimeAtOrAbove(double levelDbfs, {Duration? before}) {
    final limit = before == null
        ? _levels.length
        : math.min(_levels.length, _ceilIndexOf(before));
    for (var i = limit - 1; i >= 0; i--) {
      if (_levels[i] >= levelDbfs) return pointDuration * (i + 1);
    }
    return null;
  }

  /// Where the run of points below [levelDbfs] that ends at [end] starts:
  /// the start of the recording's closing quiet section. Equals [end] when
  /// the point just before [end] is at or above the level.
  Duration quietRunStartBefore(Duration end, double levelDbfs) {
    var i = math.min(_levels.length, _ceilIndexOf(end)) - 1;
    while (i >= 0 && _levels[i] < levelDbfs) {
      i--;
    }
    final start = pointDuration * (i + 1);
    return start > end ? end : start;
  }

  /// Whether [from, to) holds a run of at least [minRun] below
  /// [quietDbfs] that is followed, still inside [from, to), by a point at
  /// or above [soundDbfs]: a pause inside the music, not its ending.
  bool hasPauseWithin(
    Duration from,
    Duration to, {
    required double quietDbfs,
    required double soundDbfs,
    required Duration minRun,
  }) {
    final first = math.max(0, _indexOf(from));
    final last = math.min(_levels.length, _ceilIndexOf(to));
    final minPoints = (minRun.inMilliseconds / 100).ceil();
    var run = 0;
    var longRunSeen = false;
    for (var i = first; i < last; i++) {
      final level = _levels[i];
      if (level < quietDbfs) {
        run++;
        if (run >= minPoints) longRunSeen = true;
      } else {
        if (longRunSeen && level >= soundDbfs) return true;
        run = 0;
      }
    }
    return false;
  }

  int _indexOf(Duration time) => time.inMilliseconds ~/ 100;

  int _ceilIndexOf(Duration time) => (time.inMilliseconds + 99) ~/ 100;

  static double _percentile(List<double> levels, double fraction) {
    final sounding = [
      for (final level in levels)
        if (level.isFinite && level > floorDbfs) level,
    ]..sort();
    if (sounding.isEmpty) return floorDbfs;
    final index = ((sounding.length - 1) * fraction).round();
    return sounding[index];
  }
}
