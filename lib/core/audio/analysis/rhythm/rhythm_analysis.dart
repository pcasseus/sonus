import 'dart:math' as math;
import 'dart:typed_data';

import 'beat_tracker.dart';
import 'meter_analysis.dart';
import 'onset_accumulator.dart';
import 'rhythm_models.dart';
import 'rhythm_parameters.dart';
import 'rhythm_signal.dart';
import 'tempo_estimation.dart';

// App Update 1.7 Fusion F6-1..F6-3: the rhythm of one recording, from its
// onset features. Pure and deterministic; runs in the analysis isolate.

RhythmAnalysis computeRhythm(OnsetFeatures features, RhythmParameters p) {
  if (!p.enabled) {
    return const RhythmAnalysis.unknown(RhythmUnknownReason.disabled);
  }
  final signal = prepareSignal(features, p);
  if (signal.activeSeconds < p.minActiveSeconds) {
    return const RhythmAnalysis.unknown(RhythmUnknownReason.tooLittleAudio);
  }
  final maxLag = (4 * 60 * signal.framesPerSecond / p.minBpm).ceil();
  final r = autocorrelation(signal, maxLag);
  final choice = r[0] == 0 ? null : estimateTempo(signal, r, p);
  if (choice == null || choice.level.beats.length < 4) {
    return const RhythmAnalysis.unknown(RhythmUnknownReason.noPeriodicity);
  }

  final fps = signal.framesPerSecond;
  final frames = choice.level.beats;
  final times = Float64List(frames.length);
  final strengths = Float32List(frames.length);
  final raw = [for (final b in frames) beatStrength(signal.onset, b)];
  final typical = _median(raw);
  for (var i = 0; i < frames.length; i++) {
    times[i] =
        refineBeat(signal.onset, frames[i]) / fps - p.onsetLatencySeconds;
    strengths[i] = typical <= 0 ? 0 : math.min(1, raw[i] / typical);
  }

  final local = _localPeriods(times, signal, fps);
  final period = local.isEmpty ? 60 / choice.level.bpm : _median(local);
  final bpm = 60 / period;
  final stability = local.isEmpty
      ? 0.0
      : local.where((x) => (x / period - 1).abs() <= 0.03).length /
            local.length;
  final alignment = _alignment(signal, frames);

  final tempoConfidence = tempoConfidenceOf(
    competitorRatio: choice.competitorRatio,
    levelMargin: choice.levelMargin,
  );
  final beatConfidence = beatConfidenceOf(
    competitorRatio: choice.competitorRatio,
    levelMargin: choice.levelMargin,
  );
  final tempo = TempoEstimate(
    bpm: bpm,
    confidence: tempoConfidence,
    periodicity: choice.level.salience,
    stability: stability,
    octaveContrast: choice.level.contrast,
    competitorRatio: choice.competitorRatio,
    levelMargin: choice.levelMargin,
    beatAlignment: alignment,
  );
  final beats = BeatGrid(
    times: times,
    strengths: strengths,
    confidence: beatConfidence,
  );
  final meter = analyseMeter(signal, features, frames, beats, p);
  return RhythmAnalysis(
    tempo: tempo,
    beats: beats,
    downbeats: meter.downbeats,
    phrases: meter.phrases,
    downbeatsUnknown: meter.downbeatsUnknown,
    phrasesUnknown: meter.phrasesUnknown,
  );
}

/// Local beat periods (seconds): least-squares slopes of 9-beat windows,
/// every 4 beats, within one segment.
List<double> _localPeriods(Float64List times, RhythmSignal signal, int fps) {
  final out = <double>[];
  const span = 8;
  for (var i = 0; i + span < times.length; i += 4) {
    final start = (times[i] * fps).round();
    final end = (times[i + span] * fps).round();
    if (!_sameSegment(signal, start, end)) continue;
    var sx = 0.0, sy = 0.0, sxx = 0.0, sxy = 0.0;
    for (var j = 0; j <= span; j++) {
      final y = times[i + j];
      sx += j;
      sy += y;
      sxx += j * j;
      sxy += j * y;
    }
    const n = span + 1;
    out.add((n * sxy - sx * sy) / (n * sxx - sx * sx));
  }
  return out;
}

bool _sameSegment(RhythmSignal signal, int a, int b) {
  for (final s in signal.segments) {
    if (a >= s.start - 2 && b <= s.end + 2) return true;
  }
  return false;
}

/// Mean onset on the beats over the mean onset of the active frames.
double _alignment(RhythmSignal signal, List<int> beats) {
  var on = 0.0;
  for (final b in beats) {
    on += beatStrength(signal.onset, b);
  }
  on /= beats.length;
  var all = 0.0;
  for (final s in signal.segments) {
    for (var i = s.start; i < s.end; i++) {
      all += signal.onset[i];
    }
  }
  all /= math.max(1, signal.activeFrames);
  return all <= 0 ? 0 : on / all;
}

double _logistic(double x) => 1 / (1 + math.exp(-x));

/// A rival tempo (not an octave of the chosen one) at least this salient,
/// relative to the chosen family, makes the tempo ambiguous.
const double ambiguousCompetitorRatio = 0.85;

/// Ambiguous tempos never claim more than this.
const double ambiguousConfidenceCap = 0.5;

/// Tempo confidence: the estimated probability that the tempo is right
/// within 2 % at this metrical level or an octave of it. A logistic model
/// of the two features that carried the evidence on the synthetic
/// calibration set (F6 report §4): a strong unrelated rival tempo lowers
/// it, a clear octave decision raises it. A rival nearly as strong as the
/// chosen tempo (a polyrhythm, or two equally plausible readings) caps it
/// at [ambiguousConfidenceCap]: under-confident rather than wrong.
double tempoConfidenceOf({
  required double competitorRatio,
  required double levelMargin,
}) => _capped(
  _logistic(
    4.85 -
        4.51 * competitorRatio.clamp(0, 1.5) +
        0.48 * levelMargin.clamp(0, 1),
  ),
  competitorRatio,
);

/// Beat confidence: the estimated probability that the beats reach an
/// F-measure of 0.8 (±70 ms), from the same features and with the same
/// cap (F6 report §4).
double beatConfidenceOf({
  required double competitorRatio,
  required double levelMargin,
}) => _capped(
  _logistic(
    1.45 -
        2.53 * competitorRatio.clamp(0, 1.5) +
        2.86 * levelMargin.clamp(0, 1),
  ),
  competitorRatio,
);

double _capped(double confidence, double competitorRatio) =>
    competitorRatio >= ambiguousCompetitorRatio
    ? math.min(confidence, ambiguousConfidenceCap)
    : confidence;

double _median(List<double> values) {
  if (values.isEmpty) return 0;
  final sorted = [...values]..sort();
  final m = sorted.length ~/ 2;
  return sorted.length.isOdd ? sorted[m] : (sorted[m - 1] + sorted[m]) / 2;
}
