// F6-2 evaluation: tempo, beats, downbeats and phrases against labelled
// synthetic click tracks and beat patterns at 60-200 BPM, with swing,
// tempo drift, silence gaps, syncopation and noise; and the calibration of
// the confidences on a separately seeded random set.
//
// The floors below are regression guards set a little under the measured
// values recorded in docs/sonus-1.7/SONUS_1_7_F6_ANALYSIS.md. To print the
// tables:
//   flutter test -j 1 --dart-define=F6_REPORT=true <this file>
@Timeout(Duration(minutes: 10))
library;

import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/audio/analysis/rhythm/rhythm_models.dart';

import 'rhythm_test_signals.dart';
import 'rhythm_test_support.dart';

const bool _report = bool.fromEnvironment('F6_REPORT');

void _print(String line) {
  // ignore: avoid_print
  if (_report) print(line); // The evaluation report, on request only.
}

class _Case {
  _Case(this.category, this.track, this.result);

  final String category;
  final SyntheticTrack track;
  final RhythmAnalysis result;

  double get truth => track.spec.bpm;
  double? get bpm => result.tempo?.bpm;
  bool get exact => bpm != null && tempoExact(bpm!, truth);
  bool get octave => bpm != null && tempoOctave(bpm!, truth);
  double get beatF =>
      result.beats == null ? 0 : fMeasure(result.beats!.times, track.beats);
  List<double> get offsets => result.beats == null
      ? const []
      : beatOffsets(result.beats!.times, track.beats);
  double? get downbeatF => result.downbeats == null
      ? null
      : fMeasure(result.downbeats!.times, track.downbeats);
}

List<TrackSpec> _grid() {
  final specs = <TrackSpec>[];
  for (var bpm = 60.0; bpm <= 200; bpm += 10) {
    final seed = bpm.round();
    specs.addAll([
      TrackSpec(bpm: bpm, style: RhythmStyle.click, seed: seed),
      TrackSpec(bpm: bpm, style: RhythmStyle.click, accent: true, seed: seed),
      TrackSpec(bpm: bpm, seed: seed),
      TrackSpec(bpm: bpm, style: RhythmStyle.swing, seed: seed),
      TrackSpec(bpm: bpm, style: RhythmStyle.syncopated, seed: seed),
      TrackSpec(bpm: bpm, drift: 0.03, seed: seed),
      TrackSpec(bpm: bpm, gaps: const [(15, 3)], seed: seed),
      TrackSpec(bpm: bpm, snrDb: 6, seed: seed),
      TrackSpec(bpm: bpm, snrDb: 0, seed: seed),
      TrackSpec(bpm: bpm, style: RhythmStyle.waltz, seed: seed),
    ]);
  }
  return specs;
}

String _category(TrackSpec s) {
  if (s.snrDb != null) return 'rock, white noise ${s.snrDb!.round()} dB SNR';
  if (s.drift > 0) return 'rock, drift ±${(s.drift * 100).round()} %';
  if (s.gaps.isNotEmpty) return 'rock, 3 s silence gap';
  if (s.accent) return 'click, accented bar';
  return switch (s.style) {
    RhythmStyle.click => 'click',
    RhythmStyle.rock => 'rock (kick/snare/8th hats/chords)',
    RhythmStyle.swing => 'swing (8ths at 2:1)',
    RhythmStyle.syncopated => 'syncopated (16ths, pushed chords)',
    RhythmStyle.waltz => 'waltz (3/4)',
  };
}

double _median(List<double> v) {
  if (v.isEmpty) return double.nan;
  final s = [...v]..sort();
  return s[s.length ~/ 2];
}

double _percentile(List<double> v, double p) {
  if (v.isEmpty) return double.nan;
  final s = [...v]..sort();
  return s[((s.length - 1) * p).round()];
}

String _pct(num a, num b) => b == 0 ? '-' : '${(100 * a / b).round()} %';

void main() {
  final cases = <_Case>[];

  setUpAll(() {
    for (final spec in _grid()) {
      final track = renderTrack(spec);
      cases.add(_Case(_category(spec), track, rhythmOf(track.samples)));
    }
  });

  test('tempo and beats across 60-200 BPM', () {
    final beatCases = cases.where(
      (c) => c.track.spec.style != RhythmStyle.waltz,
    );
    final byCategory = <String, List<_Case>>{};
    for (final c in beatCases) {
      byCategory.putIfAbsent(c.category, () => []).add(c);
    }
    _print(
      '| Category | n | Tempo ±2 % | Octave-tolerant | Beat F (±70 ms) '
      '| median abs offset | p95 abs offset |',
    );
    _print('|---|---|---|---|---|---|---|');
    void row(String name, List<_Case> group) {
      final offsets = [for (final c in group) ...c.offsets.map((o) => o.abs())];
      final meanF = group.fold(0.0, (a, c) => a + c.beatF) / group.length;
      _print(
        '| $name | ${group.length} '
        '| ${_pct(group.where((c) => c.exact).length, group.length)} '
        '| ${_pct(group.where((c) => c.octave).length, group.length)} '
        '| ${meanF.toStringAsFixed(3)} '
        '| ${(_median(offsets) * 1000).toStringAsFixed(1)} ms '
        '| ${(_percentile(offsets, 0.95) * 1000).toStringAsFixed(1)} ms |',
      );
    }

    byCategory.forEach(row);
    final all = beatCases.toList();
    row('**all**', all);

    double share(bool Function(_Case) f, List<_Case> g) =>
        g.where(f).length / g.length;
    double meanF(List<_Case> g) =>
        g.fold(0.0, (a, c) => a + c.beatF) / g.length;

    expect(share((c) => c.exact, all), greaterThanOrEqualTo(0.90));
    expect(share((c) => c.octave, all), greaterThanOrEqualTo(0.98));
    expect(meanF(all), greaterThanOrEqualTo(0.94));
    for (final name in [
      'click',
      'click, accented bar',
      'rock (kick/snare/8th hats/chords)',
      'swing (8ths at 2:1)',
      'rock, drift ±3 %',
      'rock, 3 s silence gap',
    ]) {
      final group = byCategory[name]!;
      expect(share((c) => c.octave, group), 1, reason: name);
      expect(meanF(group), greaterThanOrEqualTo(0.95), reason: name);
    }
    final noisy = byCategory['rock, white noise 6 dB SNR']!;
    expect(share((c) => c.octave, noisy), 1);
    expect(meanF(noisy), greaterThanOrEqualTo(0.9));
    final offsets = [
      for (final c in all)
        if (c.track.spec.snrDb == null) ...c.offsets.map((o) => o.abs()),
    ];
    expect(_median(offsets), lessThan(0.010));
    expect(_percentile(offsets, 0.95), lessThan(0.030));
  });

  test('downbeats: right when reported, unknown otherwise', () {
    final byCategory = <String, List<_Case>>{};
    for (final c in cases) {
      byCategory.putIfAbsent(c.category, () => []).add(c);
    }
    _print(
      '\n| Category | n | Downbeats reported | Right (F ≥ 0.8) '
      '| Wrong (F < 0.5) | Unknown reasons |',
    );
    _print('|---|---|---|---|---|---|');
    var reported = 0, right = 0, wrong = 0;
    byCategory.forEach((name, group) {
      final r = group.where((c) => c.downbeatF != null).toList();
      final ok = r.where((c) => c.downbeatF! >= 0.8).length;
      final bad = r.where((c) => c.downbeatF! < 0.5).length;
      final reasons = <String, int>{};
      for (final c in group.where((c) => c.downbeatF == null)) {
        final key = c.result.downbeatsUnknown?.key ?? 'none';
        reasons[key] = (reasons[key] ?? 0) + 1;
      }
      _print(
        '| $name | ${group.length} | ${r.length} | $ok | $bad '
        '| ${reasons.entries.map((e) => '${e.key} ${e.value}').join(', ')} |',
      );
      if (!name.startsWith('waltz')) {
        reported += r.length;
        right += ok;
        wrong += bad;
      }
    });
    _print('| **4/4 total** | | $reported | $right | $wrong | |');

    expect(wrong, lessThanOrEqualTo(math.max(1, reported ~/ 50)));
    expect(right / reported, greaterThanOrEqualTo(0.95));
    expect(reported, greaterThanOrEqualTo(60));
    final waltz = cases.where((c) => c.track.spec.style == RhythmStyle.waltz);
    expect(waltz.every((c) => c.result.downbeats == null), isTrue);
    final rock = byCategory['rock (kick/snare/8th hats/chords)']!;
    expect(
      rock.where((c) => (c.downbeatF ?? 0) >= 0.8).length,
      greaterThanOrEqualTo(12),
    );
  });

  test('phrases: 8- and 16-bar sections', () {
    var truth = 0, found = 0, hits = 0, regular = 0;
    for (var bpm = 60.0; bpm <= 200; bpm += 20) {
      for (final (style, bars) in const [
        (RhythmStyle.rock, 8),
        (RhythmStyle.swing, 16),
      ]) {
        final spec = TrackSpec(
          bpm: bpm,
          style: style,
          sectionBars: bars,
          seconds: 60 * bars * 4 * 4 / bpm + 1,
          seed: bpm.round(),
        );
        final track = renderTrack(spec);
        final r = rhythmOf(track.samples);
        final times = [for (final p in r.phrases) p.time];
        truth += track.sectionStarts.length;
        found += times.length;
        hits +=
            (fMeasure(times, track.sectionStarts) *
                    (times.length + track.sectionStarts.length) /
                    2)
                .round();
        regular += r.phrases.where((p) => p.barsSincePrevious == bars).length;
      }
    }
    _print(
      '\nPhrases: $truth true boundaries, $found reported, $hits right '
      '(precision ${_pct(hits, found)}, recall ${_pct(hits, truth)}); '
      '$regular tagged with their section length.',
    );
    expect(hits / found, greaterThanOrEqualTo(0.95));
    expect(hits / truth, greaterThanOrEqualTo(0.9));
  });

  test('confidence calibration on a separately seeded random set', () {
    final random = math.Random(33);
    final tempo = <(double, bool)>[];
    final beats = <(double, bool)>[];
    for (var i = 0; i < 150; i++) {
      final bpm = 60 + random.nextDouble() * 140;
      final spec = TrackSpec(
        bpm: bpm,
        style: RhythmStyle.values[random.nextInt(4)],
        drift: const [0.0, 0.0, 0.02, 0.05, 0.08][random.nextInt(5)],
        snrDb: const [null, null, 10.0, 3.0, 0.0, -3.0][random.nextInt(6)],
        gaps: random.nextInt(4) == 0
            ? [(8 + random.nextDouble() * 6, 1 + random.nextDouble() * 3)]
            : const [],
        seconds: const [12.0, 20.0, 30.0][random.nextInt(3)],
        accent: random.nextBool(),
        seed: random.nextInt(1 << 20),
        start: random.nextDouble(),
      );
      final track = renderTrack(spec);
      final r = rhythmOf(track.samples);
      if (r.tempo == null) continue;
      tempo.add((r.tempo!.confidence, tempoOctave(r.tempo!.bpm, bpm)));
      beats.add((
        r.beats!.confidence,
        fMeasure(r.beats!.times, track.beats) >= 0.8,
      ));
    }
    final negatives = <double>[];
    for (var s = 0; s < 6; s++) {
      for (final samples in [
        noiseOnly(20, seed: s),
        arrhythmicPad(20, seed: s),
        randomClicks(20, seed: s),
        polyrhythm(70 + 10.0 * s, 20),
      ]) {
        negatives.add(rhythmOf(samples).tempo?.confidence ?? 0);
      }
    }

    void table(String name, List<(double, bool)> pairs) {
      _print(
        '\n$name (n = ${pairs.length})\n'
        '| Confidence | n | mean confidence | observed accuracy |\n'
        '|---|---|---|---|',
      );
      for (final (lo, hi) in const [
        (0.0, 0.2),
        (0.2, 0.4),
        (0.4, 0.6),
        (0.6, 0.8),
        (0.8, 0.9),
        (0.9, 1.01),
      ]) {
        final bin = pairs.where((p) => p.$1 >= lo && p.$1 < hi).toList();
        if (bin.isEmpty) continue;
        final mean = bin.fold(0.0, (a, p) => a + p.$1) / bin.length;
        final acc = bin.where((p) => p.$2).length / bin.length;
        _print(
          '| $lo-${hi > 1 ? 1.0 : hi} | ${bin.length} '
          '| ${mean.toStringAsFixed(2)} | ${acc.toStringAsFixed(2)} |',
        );
      }
    }

    double brier(List<(double, bool)> pairs) =>
        pairs.fold(0.0, (a, p) => a + math.pow(p.$1 - (p.$2 ? 1 : 0), 2)) /
        pairs.length;
    double accuracyAbove(List<(double, bool)> pairs, double t) {
      final high = pairs.where((p) => p.$1 >= t).toList();
      return high.where((p) => p.$2).length / high.length;
    }

    table('Tempo confidence vs octave-tolerant accuracy', tempo);
    table('Beat confidence vs F-measure ≥ 0.8', beats);
    _print(
      '\nTempo Brier ${brier(tempo).toStringAsFixed(3)}, beat Brier '
      '${brier(beats).toStringAsFixed(3)}; arrhythmic and polyrhythmic '
      'inputs: mean tempo confidence '
      '${(negatives.reduce((a, b) => a + b) / negatives.length).toStringAsFixed(2)}, '
      'max ${negatives.reduce(math.max).toStringAsFixed(2)}',
    );

    expect(brier(tempo), lessThan(0.15));
    expect(brier(beats), lessThan(0.22));
    expect(accuracyAbove(tempo, 0.9), greaterThanOrEqualTo(0.95));
    expect(accuracyAbove(beats, 0.8), greaterThanOrEqualTo(0.85));
    expect(negatives.reduce((a, b) => a + b) / negatives.length, lessThan(0.5));
  });
}
