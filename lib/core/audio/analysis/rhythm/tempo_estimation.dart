import 'dart:math' as math;
import 'dart:typed_data';

import 'beat_tracker.dart';
import 'rhythm_parameters.dart';
import 'rhythm_signal.dart';

// App Update 1.7 Fusion F6-1: tempo from the onset envelope.
//
// 1. Salience of a beat period: the mean normalised autocorrelation at
//    the period and its first multiples (a comb), times a wide log-normal
//    prior around 120 BPM. The best period on a 0.5 % grid is refined.
// 2. Octave levels: the half, double, quarter and quadruple of it are
//    refined the same way.
// 3. The beat level is chosen by tracking beats at each level within the
//    beat range: the fastest level whose alternate beats are about equally
//    strong (ratio below octaveContrast) is the beat. A level whose every
//    other beat is weak is a subdivision, so the slower level wins.

/// One metrical level and the beats tracked at it.
class TempoLevel {
  const TempoLevel({
    required this.bpm,
    required this.salience,
    required this.beats,
    required this.contrast,
    required this.onBeat,
  });

  final double bpm;
  final double salience;
  final List<int> beats;

  /// Mean onset strength of the stronger alternate beats over the weaker.
  final double contrast;

  /// Mean onset strength on the beats.
  final double onBeat;
}

/// A level's beats must average at least this share of the strongest
/// level's on-beat onset strength.
const double _strongShare = 0.75;

class TempoChoice {
  const TempoChoice({
    required this.level,
    required this.competitorRatio,
    required this.levelMargin,
  });

  final TempoLevel level;

  /// The best salience of a tempo unrelated to the chosen one (not a
  /// simple ratio of it) over the chosen tempo's salience.
  final double competitorRatio;

  /// How clearly the octave decision was made: the distance, in log ratio,
  /// between the deciding contrast and the threshold (0 = on the edge).
  final double levelMargin;
}

double _interpolate(Float64List r, double lag) {
  if (lag < 0 || lag > r.length - 1) return 0;
  final i = lag.floor();
  if (i + 1 >= r.length) return r[i];
  final f = lag - i;
  return r[i] * (1 - f) + r[i + 1] * f;
}

/// Mean autocorrelation at [period] and its multiples up to four (at least
/// two must fit).
double salienceAt(Float64List r, double period) {
  var sum = 0.0;
  var count = 0;
  for (var k = 1; k <= 4; k++) {
    final lag = k * period;
    if (lag > r.length - 1) break;
    sum += _interpolate(r, lag);
    count++;
  }
  return count < 2 ? 0 : sum / count;
}

double _prior(double bpm) {
  final octaves = math.log(bpm / 120) / math.ln2;
  return math.exp(-0.5 * (octaves / 1.5) * (octaves / 1.5));
}

/// Tempos at these ratios are the same pulse at another metrical level.
/// 3:2 is deliberately not among them: a strong pulse at 3:2 is a rival
/// (a polyrhythm or a misread), so it lowers the confidence.
const List<double> _relatedRatios = [1 / 4, 1 / 3, 1 / 2, 1, 2, 3, 4];

bool _related(double a, double b) {
  for (final ratio in _relatedRatios) {
    if ((a / b / ratio - 1).abs() < 0.03) return true;
  }
  return false;
}

TempoChoice? estimateTempo(
  RhythmSignal signal,
  Float64List r,
  RhythmParameters p,
) {
  final fps = signal.framesPerSecond;
  double periodOf(double bpm) => 60 * fps / bpm;

  final grid = <double>[];
  final scores = <double>[];
  for (var bpm = p.minBpm; bpm <= p.maxBpm; bpm *= 1.005) {
    grid.add(bpm);
    scores.add(salienceAt(r, periodOf(bpm)) * _prior(bpm));
  }
  var best = 0;
  for (var i = 1; i < grid.length; i++) {
    if (scores[i] > scores[best]) best = i;
  }
  if (scores[best] <= 0.02) return null;
  final bestBpm = _refine(r, grid[best], 0.006, periodOf, weighted: true);
  final bestScore = salienceAt(r, periodOf(bestBpm)) * _prior(bestBpm);

  // Candidate beat levels: the peaks of the salience curve in the beat
  // range (at least 30 % of the best), plus the octaves of the best.
  final targets = <double>[];
  for (var i = 1; i + 1 < grid.length; i++) {
    final bpm = grid[i];
    if (bpm < p.minTactusBpm * 0.97 || bpm > p.maxTactusBpm * 1.03) continue;
    if (scores[i] >= scores[i - 1] &&
        scores[i] > scores[i + 1] &&
        scores[i] >= 0.3 * bestScore) {
      targets.add(bpm);
    }
  }
  for (final factor in const [4.0, 2.0, 1.0, 0.5, 0.25]) {
    final target = bestBpm * factor;
    if (target >= p.minTactusBpm * 0.97 && target <= p.maxTactusBpm * 1.03) {
      targets.add(target);
    }
  }
  final levels = <TempoLevel>[];
  for (final target in targets) {
    final bpm = _refine(r, target, 0.02, periodOf, weighted: false);
    if (levels.any((l) => (l.bpm / bpm - 1).abs() < 0.02)) continue;
    final beats = trackBeats(signal, periodOf(bpm), p.tightness);
    levels.add(
      TempoLevel(
        bpm: bpm,
        salience: salienceAt(r, periodOf(bpm)),
        beats: beats,
        contrast: _alternateContrast(signal, beats),
        onBeat: _meanStrength(signal.onset, beats),
      ),
    );
  }
  if (levels.isEmpty) return null;
  levels.sort((a, b) => b.bpm.compareTo(a.bpm));

  // Fastest first: the first level with about even pulses whose beats sit
  // on onsets as strong as any level's.
  var strongest = 0.0;
  for (final l in levels) {
    strongest = math.max(strongest, l.onBeat);
  }
  final threshold = math.log(p.octaveContrast);
  bool even(TempoLevel l) =>
      l.beats.length >= 4 && math.log(l.contrast) < threshold;
  bool strong(TempoLevel l) => l.onBeat >= _strongShare * strongest;
  var chosen = -1;
  for (var i = 0; i < levels.length; i++) {
    if (even(levels[i]) && strong(levels[i])) {
      chosen = i;
      break;
    }
  }
  double margin;
  if (chosen < 0) {
    chosen = 0;
    for (var i = 1; i < levels.length; i++) {
      if (levels[i].onBeat / levels[i].contrast >
          levels[chosen].onBeat / levels[chosen].contrast) {
        chosen = i;
      }
    }
    margin = 0;
  } else {
    // The closest call: this level's own evenness, or the evenness of the
    // next faster strong level that was refused.
    margin = threshold - math.log(levels[chosen].contrast);
    for (var i = 0; i < chosen; i++) {
      if (strong(levels[i])) {
        margin = math.min(margin, math.log(levels[i].contrast) - threshold);
      }
    }
  }
  final level = levels[chosen];
  // The strongest tempo unrelated to the chosen one, against the strongest
  // related one.
  var competitor = 0.0;
  var family = 0.0;
  for (var i = 0; i < grid.length; i++) {
    if (_related(grid[i], level.bpm)) {
      family = math.max(family, scores[i]);
    } else {
      competitor = math.max(competitor, scores[i]);
    }
  }
  return TempoChoice(
    level: level,
    competitorRatio: family <= 0 ? 1 : competitor / family,
    levelMargin: margin,
  );
}

/// The tempo within ±[span] of [bpm] with the highest salience.
double _refine(
  Float64List r,
  double bpm,
  double span,
  double Function(double) periodOf, {
  required bool weighted,
}) {
  var bestBpm = bpm;
  var bestScore = double.negativeInfinity;
  for (var x = -span; x <= span + 1e-9; x += 0.0005) {
    final candidate = bpm * (1 + x);
    final s =
        salienceAt(r, periodOf(candidate)) * (weighted ? _prior(candidate) : 1);
    if (s > bestScore) {
      bestScore = s;
      bestBpm = candidate;
    }
  }
  return bestBpm;
}

double _meanStrength(Float64List onset, List<int> beats) {
  if (beats.isEmpty) return 0;
  var sum = 0.0;
  for (final b in beats) {
    sum += beatStrength(onset, b);
  }
  return sum / beats.length;
}

/// How much stronger the stronger alternate beats are than the weaker
/// (at least 1). Parity restarts in each segment, since a silence may
/// shift the bar.
double _alternateContrast(RhythmSignal signal, List<int> beats) {
  if (beats.length < 4) return double.infinity;
  var strong = 0.0;
  var weak = 0.0;
  var s = 0;
  var i = 0;
  while (i < beats.length) {
    while (s < signal.segments.length && beats[i] >= signal.segments[s].end) {
      s++;
    }
    final end = s < signal.segments.length ? signal.segments[s].end : 1 << 30;
    var even = 0.0;
    var odd = 0.0;
    var k = 0;
    for (; i < beats.length && beats[i] < end; i++, k++) {
      final v = beatStrength(signal.onset, beats[i]);
      if (k.isEven) {
        even += v;
      } else {
        odd += v;
      }
    }
    // Mean per beat of the stronger and weaker parity.
    final evens = (k + 1) ~/ 2;
    final odds = k ~/ 2;
    if (odds == 0) continue;
    final e = even / evens;
    final o = odd / odds;
    strong += math.max(e, o) * k;
    weak += math.min(e, o) * k;
  }
  if (strong <= 0) return double.infinity;
  return weak <= strong * 1e-3 ? 1000 : strong / weak;
}
