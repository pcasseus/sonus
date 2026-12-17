import 'dart:math' as math;
import 'dart:typed_data';

import 'beat_tracker.dart';
import 'onset_accumulator.dart';
import 'rhythm_models.dart';
import 'rhythm_parameters.dart';
import 'rhythm_signal.dart';

// App Update 1.7 Fusion F6-3: downbeat and phrase heuristics. Conservative
// by design: anything the evidence does not clearly support is unknown.
//
// Downbeats. Only four-beat bars are claimed. Each beat gets an accent
// score from four cues, each standardised over the beats:
//   - low-band onset (kick drum and bass notes fall on the bar's first beat
//     more often than elsewhere), weight 1;
//   - harmonic change: the chroma distance between the four beats from
//     this one and the four before it (chords change at bar lines), 1.5;
//   - timbre change: the same for the coarse band levels, 0.5;
//   - the onset itself, 0.5.
// The phase (beat 1..4) with the highest mean accent wins. Its confidence
// comes from the margin over the next phase (a t statistic) and from how
// many 8-bar blocks agree. A three-beat grouping that fits better makes
// the result unknown (not four-beat bars).
//
// Phrases. With downbeats, each bar gets chroma, band levels, level and
// onset density. A boundary is a bar where the four bars after it differ
// clearly from the four before it (in fixed units: a chroma distance of
// 0.2, 3 dB of band level, 3 dB of level). Only clear peaks are reported.

class MeterResult {
  const MeterResult({
    this.downbeats,
    this.phrases = const [],
    this.downbeatsUnknown,
    this.phrasesUnknown,
  });

  final DownbeatGrid? downbeats;
  final List<PhraseBoundary> phrases;
  final RhythmUnknownReason? downbeatsUnknown;
  final RhythmUnknownReason? phrasesUnknown;
}

const int _beatsPerBar = 4;
const int _blockBeats = 32;

MeterResult analyseMeter(
  RhythmSignal signal,
  OnsetFeatures features,
  List<int> beatFrames,
  BeatGrid beats,
  RhythmParameters p,
) {
  final runs = _runs(signal, beatFrames);
  final cues = _BeatCues.of(signal, features, beatFrames, runs);
  final downbeatIndices = <int>[];
  final strengths = <double>[];
  var weighted = 0.0;
  var counted = 0;
  var notFour = false;
  for (final (from, to) in runs) {
    if (to - from < 4 * _beatsPerBar) continue;
    final phase = _phase(cues, from, to);
    if (phase == null) continue;
    if (phase.threeFitsBetter) notFour = true;
    weighted += phase.confidence * (to - from);
    counted += to - from;
    for (var i = from + phase.phase; i < to; i += _beatsPerBar) {
      downbeatIndices.add(i);
      strengths.add(phase.localStrength(cues, i));
    }
  }
  if (counted == 0) {
    return const MeterResult(
      downbeatsUnknown: RhythmUnknownReason.ambiguous,
      phrasesUnknown: RhythmUnknownReason.noDownbeats,
    );
  }
  if (notFour) {
    return const MeterResult(
      downbeatsUnknown: RhythmUnknownReason.notFourBeatBars,
      phrasesUnknown: RhythmUnknownReason.noDownbeats,
    );
  }
  final confidence = weighted / counted * math.sqrt(beats.confidence);
  if (confidence < p.downbeatMinConfidence) {
    return const MeterResult(
      downbeatsUnknown: RhythmUnknownReason.ambiguous,
      phrasesUnknown: RhythmUnknownReason.noDownbeats,
    );
  }
  final grid = DownbeatGrid(
    beatsPerBar: _beatsPerBar,
    beatIndices: Int32List.fromList(downbeatIndices),
    times: Float64List.fromList([
      for (final i in downbeatIndices) beats.times[i],
    ]),
    strengths: Float32List.fromList(strengths),
    confidence: confidence,
  );
  final phrases = _phrases(signal, beatFrames, grid, cues, p);
  return MeterResult(
    downbeats: grid,
    phrases: phrases,
    phrasesUnknown: phrases.isEmpty ? RhythmUnknownReason.ambiguous : null,
  );
}

/// Phrase boundaries for a four-beat downbeat [grid] found elsewhere (the
/// on-device beat tracker), with the same cues and rules as above.
List<PhraseBoundary> phrasesForGrid(
  RhythmSignal signal,
  OnsetFeatures features,
  List<int> beatFrames,
  DownbeatGrid grid,
  RhythmParameters p,
) {
  final runs = _runs(signal, beatFrames);
  final cues = _BeatCues.of(signal, features, beatFrames, runs);
  return _phrases(signal, beatFrames, grid, cues, p);
}

/// Runs of beats [from, to) inside one active segment.
List<(int, int)> _runs(RhythmSignal signal, List<int> frames) {
  final out = <(int, int)>[];
  var from = 0;
  for (var i = 1; i <= frames.length; i++) {
    if (i == frames.length ||
        _segmentOf(signal, frames[i]) != _segmentOf(signal, frames[from])) {
      out.add((from, i));
      from = i;
    }
  }
  return out;
}

int _segmentOf(RhythmSignal signal, int frame) {
  for (var s = 0; s < signal.segments.length; s++) {
    if (frame < signal.segments[s].end) return s;
  }
  return signal.segments.length - 1;
}

/// Per-beat cues and the combined accent.
class _BeatCues {
  _BeatCues(this.accent, this.chroma, this.timbre);

  final Float64List accent;

  /// Mean chroma (12 per beat) and band levels (dB) over each beat.
  final List<Float64List> chroma;
  final List<Float64List> timbre;

  static _BeatCues of(
    RhythmSignal signal,
    OnsetFeatures features,
    List<int> frames,
    List<(int, int)> runs,
  ) {
    final n = frames.length;
    final chroma = <Float64List>[];
    final timbre = <Float64List>[];
    for (var i = 0; i < n; i++) {
      final end = i + 1 < n ? frames[i + 1] : frames[i] + _typicalGap(frames);
      chroma.add(_meanChroma(features, frames[i], end));
      timbre.add(_meanTimbre(features, frames[i], end));
    }
    final accent = Float64List(n);
    // Cues are compared and standardised within a run only: a silence
    // may shift the bar.
    for (final (from, to) in runs) {
      final m = to - from;
      final low = Float64List(m);
      final onset = Float64List(m);
      final harmonic = Float64List(m)..fillRange(0, m, double.nan);
      final colour = Float64List(m)..fillRange(0, m, double.nan);
      for (var j = 0; j < m; j++) {
        final i = from + j;
        low[j] = beatStrength(signal.lowOnset, frames[i]);
        onset[j] = beatStrength(signal.onset, frames[i]);
        if (j >= _beatsPerBar && j + _beatsPerBar <= m) {
          harmonic[j] = _cosineDistance(
            _mean(chroma, i, i + _beatsPerBar),
            _mean(chroma, i - _beatsPerBar, i),
          );
          colour[j] = _rmsDifference(
            _mean(timbre, i, i + _beatsPerBar),
            _mean(timbre, i - _beatsPerBar, i),
          );
        }
      }
      final local = Float64List(m);
      _addStandardised(local, low, 1.0);
      _addStandardised(local, harmonic, 1.5);
      _addStandardised(local, colour, 0.5);
      _addStandardised(local, onset, 0.5);
      accent.setRange(from, to, local);
    }
    return _BeatCues(accent, chroma, timbre);
  }
}

int _typicalGap(List<int> frames) =>
    frames.length < 2 ? 25 : frames[1] - frames[0];

Float64List _meanChroma(OnsetFeatures f, int fromFrame, int toFrame) {
  final per = f.framesPerSecond ~/ OnsetAccumulator.chromaPerSecond;
  final points = f.chroma.length ~/ 12;
  final from = math.min(points - 1, fromFrame ~/ per);
  final to = math.max(from + 1, math.min(points, (toFrame + per - 1) ~/ per));
  final out = Float64List(12);
  for (var j = math.max(0, from); j < to; j++) {
    for (var c = 0; c < 12; c++) {
      out[c] += f.chroma[j * 12 + c] / 255;
    }
  }
  return out;
}

Float64List _meanTimbre(OnsetFeatures f, int fromFrame, int toFrame) {
  const bands = OnsetAccumulator.coarseBands;
  final out = Float64List(bands);
  final from = math.max(0, fromFrame);
  final to = math.min(f.length, math.max(from + 1, toFrame));
  if (to <= from) return out;
  for (var k = from; k < to; k++) {
    for (var c = 0; c < bands; c++) {
      out[c] += OnsetAccumulator.decodeLevel(f.levels[k * bands + c]);
    }
  }
  for (var c = 0; c < bands; c++) {
    out[c] /= to - from;
  }
  return out;
}

Float64List _mean(List<Float64List> rows, int from, int to) {
  final out = Float64List(rows[from].length);
  for (var i = from; i < to; i++) {
    for (var c = 0; c < out.length; c++) {
      out[c] += rows[i][c];
    }
  }
  for (var c = 0; c < out.length; c++) {
    out[c] /= to - from;
  }
  return out;
}

double _cosineDistance(Float64List a, Float64List b) {
  var dot = 0.0, na = 0.0, nb = 0.0;
  for (var i = 0; i < a.length; i++) {
    dot += a[i] * b[i];
    na += a[i] * a[i];
    nb += b[i] * b[i];
  }
  if (na <= 0 || nb <= 0) return 0;
  return 1 - dot / math.sqrt(na * nb);
}

double _rmsDifference(Float64List a, Float64List b) {
  var acc = 0.0;
  for (var i = 0; i < a.length; i++) {
    acc += (a[i] - b[i]) * (a[i] - b[i]);
  }
  return math.sqrt(acc / a.length);
}

/// Adds [weight] times the standardised [values] (NaN contributes 0).
void _addStandardised(Float64List out, Float64List values, double weight) {
  var sum = 0.0, squares = 0.0;
  var count = 0;
  for (final v in values) {
    if (v.isNaN) continue;
    sum += v;
    squares += v * v;
    count++;
  }
  if (count < 2) return;
  final mean = sum / count;
  final variance = squares / count - mean * mean;
  if (variance <= 1e-12) return;
  final sd = math.sqrt(variance);
  for (var i = 0; i < out.length; i++) {
    if (!values[i].isNaN) out[i] += weight * (values[i] - mean) / sd;
  }
}

class _Phase {
  const _Phase(this.phase, this.confidence, this.threeFitsBetter);

  final int phase;
  final double confidence;
  final bool threeFitsBetter;

  /// Agreement of the evidence within four bars of downbeat [i] (0..1).
  double localStrength(_BeatCues cues, int i) {
    final from = math.max(0, i - 4 * _beatsPerBar);
    final to = math.min(cues.accent.length, i + 4 * _beatsPerBar);
    final local = _phaseMeans(cues.accent, from, to, _beatsPerBar);
    final own = local[(i - from) % _beatsPerBar];
    var other = double.negativeInfinity;
    for (var k = 0; k < _beatsPerBar; k++) {
      if (k != (i - from) % _beatsPerBar) other = math.max(other, local[k]);
    }
    return _logistic(2 * (own - other));
  }
}

/// The downbeat phase of beats [from, to), with its confidence.
_Phase? _phase(_BeatCues cues, int from, int to) {
  final accent = cues.accent;
  final four = _separation(accent, from, to, _beatsPerBar);
  final three = _separation(accent, from, to, 3);
  if (four == null) return null;
  // Blocks of 8 bars that agree with the overall phase.
  var blocks = 0;
  var agree = 0;
  for (var b = from; b + _blockBeats <= to; b += _blockBeats) {
    final local = _phaseMeans(accent, b, b + _blockBeats, _beatsPerBar);
    var best = 0;
    for (var k = 1; k < _beatsPerBar; k++) {
      if (local[k] > local[best]) best = k;
    }
    blocks++;
    if ((b - from + best) % _beatsPerBar == four.$1) agree++;
  }
  final agreement = blocks == 0 ? 1.0 : agree / blocks;
  final confidence = _logistic(1.5 * (four.$2 - 3)) * agreement;
  final threeBetter = three != null && three.$2 > four.$2 + 1;
  return _Phase(four.$1, confidence, threeBetter);
}

/// The best phase for [period]-beat grouping and its t statistic over the
/// runner-up.
(int, double)? _separation(Float64List accent, int from, int to, int period) {
  final n = to - from;
  if (n < 4 * period) return null;
  final means = _phaseMeans(accent, from, to, period);
  var best = 0;
  for (var k = 1; k < period; k++) {
    if (means[k] > means[best]) best = k;
  }
  var second = double.negativeInfinity;
  for (var k = 0; k < period; k++) {
    if (k != best) second = math.max(second, means[k]);
  }
  var sum = 0.0, squares = 0.0;
  for (var i = from; i < to; i++) {
    sum += accent[i];
    squares += accent[i] * accent[i];
  }
  final mean = sum / n;
  final sd = math.sqrt(math.max(1e-9, squares / n - mean * mean));
  final perPhase = n / period;
  return (best, (means[best] - second) / (sd * math.sqrt(2 / perPhase)));
}

Float64List _phaseMeans(Float64List accent, int from, int to, int period) {
  final sums = Float64List(period);
  final counts = Int32List(period);
  for (var i = from; i < to; i++) {
    sums[(i - from) % period] += accent[i];
    counts[(i - from) % period]++;
  }
  for (var k = 0; k < period; k++) {
    if (counts[k] > 0) sums[k] /= counts[k];
  }
  return sums;
}

double _logistic(double x) => 1 / (1 + math.exp(-x));

// ------------------------------------------------------------------ phrases

List<PhraseBoundary> _phrases(
  RhythmSignal signal,
  List<int> beatFrames,
  DownbeatGrid grid,
  _BeatCues cues,
  RhythmParameters p,
) {
  final bars = grid.beatIndices;
  final nBars = bars.length;
  if (nBars < 9) return const [];
  final chroma = <Float64List>[];
  final timbre = <Float64List>[];
  final level = Float64List(nBars);
  for (var j = 0; j < nBars; j++) {
    final from = bars[j];
    final to = math.min(from + _beatsPerBar, cues.chroma.length);
    chroma.add(_mean(cues.chroma, from, to));
    timbre.add(_mean(cues.timbre, from, to));
    level[j] = _powerMeanDb(timbre.last);
  }
  final segment = [for (final b in bars) _segmentOf(signal, beatFrames[b])];
  const k = 4;
  final novelty = Float64List(nBars);
  for (var j = k; j + k < nBars; j++) {
    // Every bar in both windows must be complete and consecutive: the
    // next downbeat follows four beats later (no silence, no track end).
    if (bars[j + k] - bars[j - k] != 2 * k * _beatsPerBar ||
        segment[j - k] != segment[j + k]) {
      continue;
    }
    final harmonic = _cosineDistance(
      _mean(chroma, j, j + k),
      _mean(chroma, j - k, j),
    );
    final colour = _rmsDifference(
      _mean(timbre, j, j + k),
      _mean(timbre, j - k, j),
    );
    var before = 0.0, after = 0.0;
    for (var i = 0; i < k; i++) {
      before += level[j - k + i];
      after += level[j + i];
    }
    final loud = ((after - before) / k).abs();
    novelty[j] = harmonic / 0.2 + colour / 3 + loud / 3;
  }
  final out = <PhraseBoundary>[];
  var previous = -1;
  for (var j = k; j + k <= nBars; j++) {
    final v = novelty[j];
    var peak = v > 0;
    for (var d = -2; d <= 2 && peak; d++) {
      if (d == 0 || j + d < 0 || j + d >= nBars) continue;
      if (novelty[j + d] > v || (d > 0 && novelty[j + d] == v)) peak = false;
    }
    if (!peak) continue;
    final confidence = _logistic(3 * (v - 1.2)) * grid.confidence;
    if (confidence < p.phraseMinConfidence) continue;
    final since = previous < 0 ? 0 : j - previous;
    out.add(
      PhraseBoundary(
        time: grid.times[j],
        bar: j,
        barsSincePrevious: since == 4 || since == 8 || since == 16 ? since : 0,
        confidence: confidence,
      ),
    );
    previous = j;
  }
  return out;
}

double _powerMeanDb(Float64List bandsDb) {
  var power = 0.0;
  for (final db in bandsDb) {
    power += math.pow(10, db / 10);
  }
  return 10 * math.log(power) / math.ln10;
}
