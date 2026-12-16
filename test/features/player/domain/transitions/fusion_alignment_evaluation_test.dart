// Sonus 1.7 F6-4 (DP9) offline evaluation: phrase alignment decisions on
// rendered, labelled synthetic tracks. Each track is rendered, analysed by
// the real F6 rhythm analysis, stored and read back through the cache
// mappers, and aligned by PhraseAligner. The true beats and downbeats of
// the render then measure what the plan would actually do: the beat
// offsets over the overlap, and whether the bars really line up.
//
// Synthetic only; this is not the §9 rendered-mix metric (no mix is
// rendered here), and says nothing about how it sounds. To print the
// table:
//   flutter test -j 1 --dart-define=F6_REPORT=true <this file>
@Timeout(Duration(minutes: 10))
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/audio/analysis/audio_analysis_models.dart';
import 'package:sonus_next/core/audio/analysis/rhythm/rhythm_models.dart';
import 'package:sonus_next/core/audio/analysis_cache/cached_audio_analysis.dart';
import 'package:sonus_next/features/player/application/services/transitions/transition_analysis_mapper.dart';
import 'package:sonus_next/features/player/domain/transitions/fusion_intelligence.dart';
import 'package:sonus_next/features/player/domain/transitions/phrase_alignment.dart';
import 'package:sonus_next/features/player/domain/transitions/transition_facts.dart';

import '../../../../core/audio/analysis/rhythm/rhythm_test_signals.dart';
import '../../../../core/audio/analysis/rhythm/rhythm_test_support.dart'
    as rhythm;

const bool _report = bool.fromEnvironment('F6_REPORT');

void _print(String line) {
  // ignore: avoid_print
  if (_report) print(line); // The evaluation report, on request only.
}

const _aligner = PhraseAligner(FusionIntelligence(phraseAlignment: true));
const double _seconds = 40;

/// The rendered track's rhythm as Fusion would read it from the cache.
TrackRhythmFacts? _facts(RhythmAnalysis analysis) {
  final row = CachedAudioAnalysis(
    signature: 'eval',
    fullHash: null,
    analysisVersion: AudioAnalysis.currentVersion,
    status: CachedAnalysisStatus.complete,
    analysedAt: DateTime.utc(2026, 12, 16),
    tempoBpm: analysis.tempo?.bpm,
    tempoConfidence: analysis.tempo?.confidence,
    beats: CachedAnalysisMapper.beatEvents(analysis.beats),
    downbeats: CachedAnalysisMapper.downbeatEvents(analysis.downbeats),
    phraseBoundaries: analysis.downbeats == null
        ? null
        : CachedAnalysisMapper.phraseEvents(
            analysis.phrases,
            analysis.downbeats!.confidence,
          ),
  );
  return TransitionAnalysisMapper.rhythmOf(row);
}

Duration _s(double s) => Duration(microseconds: (s * 1e6).round());

double _nearest(List<double> sorted, double t) {
  var best = double.infinity;
  for (final x in sorted) {
    final d = (x - t).abs();
    if (d < best) best = d;
  }
  return best;
}

double _quantile(List<double> values, double q) {
  final sorted = [...values]..sort();
  final rank = (q * sorted.length).ceil() - 1;
  return sorted[rank.clamp(0, sorted.length - 1)];
}

class _Pair {
  _Pair(this.name, this.out, this.into, {this.expectAligned});

  final String name;
  final TrackSpec out;
  final TrackSpec into;

  /// Whether a correct aligner must align (true), must not (false), or
  /// may do either (null: depends on what the analysis can see).
  final bool? expectAligned;
}

class _Outcome {
  _Outcome(this.pair, this.result, this.trueOffsets, this.barsAligned);

  final _Pair pair;
  final AlignmentResult result;

  /// True |offset| (ms) of every incoming beat in the overlap that meets
  /// an outgoing beat, from the render's labels.
  final List<double> trueOffsets;

  /// Whether the incoming first downbeat truly lands on an outgoing
  /// downbeat (±70 ms).
  final bool? barsAligned;
}

_Outcome _evaluate(_Pair pair) {
  final out = renderTrack(pair.out);
  final into = renderTrack(pair.into);
  final result = _aligner.align(
    outgoing: _facts(rhythm.rhythmOf(out.samples)),
    incoming: _facts(rhythm.rhythmOf(into.samples)),
    earliestFadeStart: _s(_seconds - 10),
    exit: _s(_seconds - 1.5),
    entry: Duration.zero,
  );
  final alignment = result.alignment;
  if (alignment == null) return _Outcome(pair, result, const [], null);
  final start = alignment.fadeStart.inMicroseconds / 1e6;
  final end = _seconds - 1.5;
  final offsets = <double>[];
  for (final b in into.beats) {
    final t = start + b;
    if (t >= end) break;
    if (t < out.beats.first - 0.1 || t > out.beats.last + 0.1) continue;
    offsets.add(_nearest(out.beats, t) * 1000);
  }
  final firstDownbeat = into.downbeats.isEmpty ? null : into.downbeats.first;
  return _Outcome(
    pair,
    result,
    offsets,
    firstDownbeat == null
        ? null
        : _nearest(out.downbeats, start + firstDownbeat) <= 0.07,
  );
}

List<_Pair> _pairs() => [
  for (final bpm in [96.0, 124.0, 140.0])
    _Pair(
      'rock $bpm → rock $bpm',
      TrackSpec(bpm: bpm, seconds: _seconds, seed: 1),
      TrackSpec(bpm: bpm, seconds: _seconds, seed: 2, start: 0.5),
    ),
  _Pair(
    'rock 124 (8-bar sections) → rock 124',
    const TrackSpec(bpm: 124, seconds: _seconds, sectionBars: 8, seed: 3),
    const TrackSpec(bpm: 124, seconds: _seconds, seed: 4),
  ),
  _Pair(
    'swing 110 → swing 110',
    const TrackSpec(
      bpm: 110,
      style: RhythmStyle.swing,
      seconds: _seconds,
      seed: 5,
    ),
    const TrackSpec(
      bpm: 110,
      style: RhythmStyle.swing,
      seconds: _seconds,
      seed: 6,
    ),
  ),
  _Pair(
    'rock 124 → rock 124.3 (0.25 %)',
    const TrackSpec(bpm: 124, seconds: _seconds, seed: 7),
    const TrackSpec(bpm: 124.3, seconds: _seconds, seed: 8),
  ),
  _Pair(
    'rock 120 → rock 122 (1.7 %, drifts)',
    const TrackSpec(bpm: 120, seconds: _seconds, seed: 9),
    const TrackSpec(bpm: 122, seconds: _seconds, seed: 10),
    expectAligned: false,
  ),
  _Pair(
    'rock 120 → rock 126 (5 %)',
    const TrackSpec(bpm: 120, seconds: _seconds, seed: 11),
    const TrackSpec(bpm: 126, seconds: _seconds, seed: 12),
    expectAligned: false,
  ),
  _Pair(
    'rock 120 → syncopated 120 (no downbeats)',
    const TrackSpec(bpm: 120, seconds: _seconds, seed: 13),
    const TrackSpec(
      bpm: 120,
      style: RhythmStyle.syncopated,
      seconds: _seconds,
      seed: 14,
    ),
  ),
  _Pair(
    'rock 120 → waltz 120 (3/4)',
    const TrackSpec(bpm: 120, seconds: _seconds, seed: 15),
    const TrackSpec(
      bpm: 120,
      style: RhythmStyle.waltz,
      seconds: _seconds,
      seed: 16,
    ),
    expectAligned: false,
  ),
  _Pair(
    'rock 124 drift ±3 % → rock 124',
    const TrackSpec(bpm: 124, seconds: _seconds, drift: 0.03, seed: 17),
    const TrackSpec(bpm: 124, seconds: _seconds, seed: 18),
  ),
  _Pair(
    'rock 124 noise 6 dB → rock 124',
    const TrackSpec(bpm: 124, seconds: _seconds, snrDb: 6, seed: 19),
    const TrackSpec(bpm: 124, seconds: _seconds, seed: 20),
  ),
  _Pair(
    'click 128 → click 128 (unaccented)',
    const TrackSpec(
      bpm: 128,
      style: RhythmStyle.click,
      seconds: _seconds,
      seed: 21,
    ),
    const TrackSpec(
      bpm: 128,
      style: RhythmStyle.click,
      seconds: _seconds,
      seed: 22,
    ),
  ),
];

void main() {
  test('phrase alignment on rendered synthetic pairs: every alignment is '
      'truly on the beat and on the bar; mismatched tempos and 3/4 never '
      'align', () {
    final outcomes = [for (final pair in _pairs()) _evaluate(pair)];
    _print(
      '| Pair | Decision | Overlap | On phrase | Predicted median / p95 '
      '| True median / p95 (n) | Bars truly aligned |',
    );
    _print('|---|---|---|---|---|---|---|');
    var aligned = 0;
    for (final o in outcomes) {
      final a = o.result.alignment;
      if (a == null) {
        _print(
          '| ${o.pair.name} | refused: ${o.result.refusal!.name} '
          '| – | – | – | – | – |',
        );
      } else {
        aligned++;
        final overlap = (_seconds - 1.5) - a.fadeStart.inMicroseconds / 1e6;
        _print(
          '| ${o.pair.name} | aligned | ${overlap.toStringAsFixed(1)} s '
          '| ${a.onPhrase ? 'yes' : 'no'} '
          '| ${a.medianOffset.inMicroseconds / 1000} / '
          '${a.p95Offset.inMicroseconds / 1000} ms '
          '| ${_quantile(o.trueOffsets, 0.5).toStringAsFixed(1)} / '
          '${_quantile(o.trueOffsets, 0.95).toStringAsFixed(1)} ms '
          '(${o.trueOffsets.length}) | ${o.barsAligned} |',
        );
        // Regression floors: an alignment must truly hold (§9 bar on the
        // labels: median ≤ 10 ms, p95 ≤ 20 ms) and land on a true bar.
        expect(o.trueOffsets.length, greaterThanOrEqualTo(4));
        expect(_quantile(o.trueOffsets, 0.5), lessThanOrEqualTo(10));
        expect(_quantile(o.trueOffsets, 0.95), lessThanOrEqualTo(20));
        expect(o.barsAligned, isTrue, reason: o.pair.name);
      }
      if (o.pair.expectAligned == false) {
        expect(a, isNull, reason: o.pair.name);
      }
    }
    _print('Aligned $aligned of ${outcomes.length} pairs.');
    // The steady, accented 4/4 pairs do align (coverage floor).
    expect(aligned, greaterThanOrEqualTo(4));
  });
}
