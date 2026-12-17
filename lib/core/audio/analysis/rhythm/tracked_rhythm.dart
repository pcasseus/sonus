import 'dart:math' as math;
import 'dart:typed_data';

import 'meter_analysis.dart';
import 'onset_accumulator.dart';
import 'rhythm_models.dart';
import 'rhythm_parameters.dart';
import 'rhythm_signal.dart';

// Sonus 1.7 Fusion: rhythm from the on-device beat tracker (a port of Beat
// This!, docs/sonus-1.7/SONUS_1_7_BEAT_TRACKER.md) in place of the F6
// heuristic's beats and downbeats. The tracker gives times only, so every
// confidence here is measured from the beats themselves; none is a
// probability calibrated against labelled music (there is none on the
// device). Conservative like F6: what the beats do not clearly support is
// unknown.

/// Beats and downbeats from the tracker, in seconds from the file's start.
class TrackedBeats {
  TrackedBeats({required List<double> beats, required List<double> downbeats})
    : beats = Float64List.fromList(beats),
      downbeats = Float64List.fromList(downbeats);

  final Float64List beats;
  final Float64List downbeats;
}

/// Fewer beats than this is no rhythm.
const int _minBeats = 8;

/// A local tempo within this of the median counts as steady.
const double _steadyTolerance = 0.03;

/// Beats spaced within this factor of the median period count as regular
/// (not a gap, a doubled beat or a skipped one).
const double _regularFactor = 1.33;

/// Bars are claimed only when this many beats per bar is the clear mode.
const int _beatsPerBar = 4;

RhythmAnalysis rhythmFromTrackedBeats(
  TrackedBeats tracked,
  OnsetFeatures features,
  RhythmParameters p,
) {
  if (!p.enabled) {
    return const RhythmAnalysis.unknown(RhythmUnknownReason.disabled);
  }
  final signal = prepareSignal(features, p);
  if (signal.activeSeconds < p.minActiveSeconds) {
    return const RhythmAnalysis.unknown(RhythmUnknownReason.tooLittleAudio);
  }
  final times = tracked.beats;
  if (times.length < _minBeats) {
    return const RhythmAnalysis.unknown(RhythmUnknownReason.noPeriodicity);
  }
  final intervals = [
    for (var i = 1; i < times.length; i++) times[i] - times[i - 1],
  ];
  final period = _median(intervals);
  if (period <= 0) {
    return const RhythmAnalysis.unknown(RhythmUnknownReason.noPeriodicity);
  }

  // Tempo: 9-beat least-squares slopes smooth the 20 ms frame grid.
  final local = _localPeriods(times, period);
  final localPeriod = local.isEmpty ? period : _median(local);
  final steady = local.isEmpty
      ? 0.0
      : local
                .where((x) => (x / localPeriod - 1).abs() <= _steadyTolerance)
                .length /
            local.length;
  final regular =
      intervals
          .where(
            (x) => x <= period * _regularFactor && x >= period / _regularFactor,
          )
          .length /
      intervals.length;
  final span = times.last - times.first;
  final coverage = math.min(1.0, span / signal.activeSeconds);
  final tempo = TempoEstimate(
    bpm: 60 / localPeriod,
    confidence: steady * coverage,
    periodicity: regular,
    stability: steady,
    octaveContrast: 0,
    competitorRatio: 0,
    levelMargin: 0,
    beatAlignment: 0,
  );
  final beats = BeatGrid(
    times: times,
    strengths: Float32List(times.length)..fillRange(0, times.length, 1),
    confidence: regular * coverage,
  );

  final fps = signal.framesPerSecond;
  final lastFrame = math.max(0, signal.onset.length - 1);
  final beatFrames = <int>[
    for (final t in times) math.min(lastFrame, math.max(0, (t * fps).round())),
  ];
  final meter = _downbeats(tracked.downbeats, times, beats, p);
  if (meter.downbeats == null) {
    return RhythmAnalysis(
      tempo: tempo,
      beats: beats,
      downbeatsUnknown: meter.downbeatsUnknown,
      phrasesUnknown: RhythmUnknownReason.noDownbeats,
    );
  }
  final phrases = phrasesForGrid(
    signal,
    features,
    beatFrames,
    meter.downbeats!,
    p,
  );
  return RhythmAnalysis(
    tempo: tempo,
    beats: beats,
    downbeats: meter.downbeats,
    phrases: phrases,
    phrasesUnknown: phrases.isEmpty ? RhythmUnknownReason.ambiguous : null,
  );
}

/// The tracker's downbeats as a four-beat grid, or why there is none. Its
/// confidence is the share of bars that hold exactly four beats.
MeterResult _downbeats(
  Float64List downbeats,
  Float64List beats,
  BeatGrid grid,
  RhythmParameters p,
) {
  if (downbeats.length < 4) {
    return const MeterResult(
      downbeatsUnknown: RhythmUnknownReason.ambiguous,
      phrasesUnknown: RhythmUnknownReason.noDownbeats,
    );
  }
  final indices = <int>[];
  for (final d in downbeats) {
    final i = _nearest(beats, d);
    if (indices.isEmpty || i > indices.last) indices.add(i);
  }
  final counts = [
    for (var j = 1; j < indices.length; j++) indices[j] - indices[j - 1],
  ];
  final histogram = <int, int>{};
  for (final c in counts) {
    histogram[c] = (histogram[c] ?? 0) + 1;
  }
  final mode = histogram.entries.reduce((a, b) => b.value > a.value ? b : a);
  if (mode.key != _beatsPerBar) {
    return const MeterResult(
      downbeatsUnknown: RhythmUnknownReason.notFourBeatBars,
      phrasesUnknown: RhythmUnknownReason.noDownbeats,
    );
  }
  final confidence = mode.value / counts.length;
  if (confidence < p.downbeatMinConfidence) {
    return const MeterResult(
      downbeatsUnknown: RhythmUnknownReason.ambiguous,
      phrasesUnknown: RhythmUnknownReason.noDownbeats,
    );
  }
  return MeterResult(
    downbeats: DownbeatGrid(
      beatsPerBar: _beatsPerBar,
      beatIndices: Int32List.fromList(indices),
      times: Float64List.fromList([for (final i in indices) beats[i]]),
      strengths: Float32List(indices.length)..fillRange(0, indices.length, 1),
      confidence: confidence,
    ),
  );
}

int _nearest(Float64List sorted, double t) {
  var lo = 0, hi = sorted.length - 1;
  while (hi - lo > 1) {
    final mid = (lo + hi) >> 1;
    if (sorted[mid] < t) {
      lo = mid;
    } else {
      hi = mid;
    }
  }
  return (t - sorted[lo]).abs() <= (sorted[hi] - t).abs() ? lo : hi;
}

/// Local beat periods (seconds): least-squares slopes of 9-beat windows,
/// every 4 beats, skipping windows with a gap or a doubled beat.
List<double> _localPeriods(Float64List times, double period) {
  final out = <double>[];
  const span = 8;
  for (var i = 0; i + span < times.length; i += 4) {
    var regular = true;
    for (var j = i + 1; j <= i + span && regular; j++) {
      final d = times[j] - times[j - 1];
      regular = d <= period * _regularFactor && d >= period / _regularFactor;
    }
    if (!regular) continue;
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

double _median(List<double> values) {
  if (values.isEmpty) return 0;
  final sorted = [...values]..sort();
  final m = sorted.length ~/ 2;
  return sorted.length.isOdd ? sorted[m] : (sorted[m - 1] + sorted[m]) / 2;
}
