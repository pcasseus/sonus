// Sonus 1.7 Fusion beat matching: where the outgoing deck can be sped to
// the incoming tempo so their beats land together, and when it must not.
// Synthetic, labelled grids; real-song quality is measured offline
// (tool/fusion_eval) and by listening QA, never by these tests.
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/player/domain/transitions/beat_match.dart';
import 'package:sonus_next/features/player/domain/transitions/fusion_intelligence.dart';
import 'package:sonus_next/features/player/domain/transitions/transition_facts.dart';

import 'musical_test_support.dart';

const _matcher = BeatMatcher(FusionIntelligence.experimental());

BeatMatchBounds _bounds({
  double latestExit = 200,
  double earliestExit = 190,
  double entry = 0,
  double minimum = 6,
  double maximum = 12,
}) => BeatMatchBounds(
  earliestGlideStart: Duration.zero,
  earliestExit: seconds(earliestExit),
  latestExit: seconds(latestExit),
  entry: seconds(entry),
  minimumOverlap: seconds(minimum),
  maximumOverlap: seconds(maximum),
);

/// Beat times (seconds) of [incoming] heard during [m], placed on the
/// outgoing file's timeline.
List<double> _incomingOnOutgoing(
  BeatMatch m,
  TrackRhythmFacts incoming,
  double entry,
) => [
  for (final b in incoming.beats)
    if (b.inMicroseconds / 1e6 >= entry &&
        b.inMicroseconds / 1e6 - entry < m.overlap.inMicroseconds / 1e6)
      m.fadeStart.inMicroseconds / 1e6 +
          m.rate * (b.inMicroseconds / 1e6 - entry),
];

double _nearestGap(List<Duration> beats, double t) =>
    beats.map((b) => (b.inMicroseconds / 1e6 - t).abs()).reduce(math.min);

/// [rhythm] with every beat moved by a deterministic ±[jitterMs] wobble.
TrackRhythmFacts _jittered(TrackRhythmFacts rhythm, double jitterMs) {
  Duration move(Duration d, int i) =>
      d + seconds(jitterMs / 1000 * math.sin(i * 2.399));
  final beats = [
    for (var i = 0; i < rhythm.beats.length; i++) move(rhythm.beats[i], i),
  ];
  final downbeats = [
    for (final d in rhythm.downbeats) beats[rhythm.beats.indexOf(d)],
  ];
  return TrackRhythmFacts(
    tempoBpm: rhythm.tempoBpm,
    tempoConfidence: rhythm.tempoConfidence,
    beats: beats,
    beatConfidence: rhythm.beatConfidence,
    downbeats: downbeats,
    downbeatConfidence: rhythm.downbeatConfidence,
    phrases: rhythm.phrases,
  );
}

void main() {
  group('equal tempo', () {
    test('plays at native speed and lands every incoming beat on an '
        'outgoing beat, ending at the latest exit', () {
      final out = rhythmOf(bpm: 120, start: 0.3, end: 200);
      final into = rhythmOf(bpm: 120, start: 0.2, end: 200);
      final r = _matcher.match(
        outgoing: out,
        incoming: into,
        bounds: _bounds(),
      );
      expect(r.refusal, isNull);
      final m = r.matches.first;
      expect(m.rate, closeTo(1, 1e-9));
      expect(m.glide, Duration.zero);
      expect(m.exit, lessThanOrEqualTo(seconds(200)));
      expect(m.overlap, greaterThanOrEqualTo(seconds(6)));
      expect(m.overlap, lessThanOrEqualTo(seconds(12)));
      // The incoming downbeat falls on the chosen outgoing downbeat.
      final anchor = m.fadeStart.inMicroseconds / 1e6 + m.rate * 0.2;
      expect(
        (anchor - m.outgoingDownbeat.inMicroseconds / 1e6).abs(),
        lessThan(0.002),
      );
      for (final t in _incomingOnOutgoing(m, into, 0)) {
        expect(_nearestGap(out.beats, t), lessThan(0.002));
      }
      expect(m.p95Offset, lessThanOrEqualTo(const Duration(milliseconds: 2)));
    });

    test('prefers an outgoing phrase start, then the latest exit', () {
      final out = rhythmOf(bpm: 120, start: 0.3, end: 200);
      final into = rhythmOf(bpm: 120, end: 200);
      final r = _matcher.match(
        outgoing: out,
        incoming: into,
        bounds: _bounds(earliestExit: 150),
      );
      expect(r.matches.first.onPhrase, isTrue);
      final onPhrase = r.matches.where((m) => m.onPhrase).toList();
      for (var i = 1; i < onPhrase.length; i++) {
        expect(onPhrase[i].exit, lessThanOrEqualTo(onPhrase[i - 1].exit));
      }
    });
  });

  group('close tempo', () {
    for (final bpm in [117.8, 122.2]) {
      test('outgoing 120 → incoming $bpm BPM: the outgoing deck plays at '
          'the incoming tempo and the beats stay together', () {
        final out = rhythmOf(bpm: 120, start: 0.3, end: 200);
        final into = rhythmOf(bpm: bpm, start: 0.1, end: 200);
        final r = _matcher.match(
          outgoing: out,
          incoming: into,
          bounds: _bounds(),
        );
        expect(r.refusal, isNull);
        final m = r.matches.first;
        expect(m.rate, closeTo(bpm / 120, 1e-4));
        // Glide: |r−1|·200 s heard, clamped to 2..6 s, in file time.
        final heard = ((m.rate - 1).abs() * 200).clamp(2.0, 6.0);
        expect(
          m.glide.inMicroseconds / 1e6,
          closeTo(heard * (1 + m.rate) / 2, 0.002),
        );
        expect(
          m.exit.inMicroseconds,
          closeTo(
            m.fadeStart.inMicroseconds + m.rate * m.overlap.inMicroseconds,
            1500,
          ),
        );
        for (final t in _incomingOnOutgoing(m, into, 0)) {
          expect(_nearestGap(out.beats, t), lessThan(0.003));
        }
      });
    }

    test('a bass swap point is an incoming downbeat inside the overlap, '
        'nearest its middle', () {
      final out = rhythmOf(bpm: 120, start: 0.3, end: 200);
      final into = rhythmOf(bpm: 121, end: 200);
      final m = _matcher
          .match(outgoing: out, incoming: into, bounds: _bounds())
          .matches
          .first;
      final swap = m.swapOffset!;
      expect(into.downbeats, contains(swap));
      expect(swap, lessThan(m.overlap));
      final middle = m.overlap ~/ 2;
      for (final d in into.downbeats.where((d) => d < m.overlap)) {
        expect((swap - middle).abs(), lessThanOrEqualTo((d - middle).abs()));
      }
    });

    test('the phase comes from every beat: a downbeat tracked 15 ms late '
        'does not shift the blend', () {
      final out = rhythmOf(bpm: 120, start: 0.3, end: 200);
      final grid = rhythmOf(bpm: 120, start: 0.2, end: 200);
      final late = grid.downbeats.first + const Duration(milliseconds: 15);
      final into = TrackRhythmFacts(
        tempoBpm: grid.tempoBpm,
        tempoConfidence: grid.tempoConfidence,
        beats: [late, ...grid.beats.skip(1)],
        beatConfidence: grid.beatConfidence,
        downbeats: [late, ...grid.downbeats.skip(1)],
        downbeatConfidence: grid.downbeatConfidence,
        phrases: grid.phrases,
      );
      final m = _matcher
          .match(outgoing: out, incoming: into, bounds: _bounds())
          .matches
          .first;
      for (final t in _incomingOnOutgoing(m, grid, 0)) {
        expect(_nearestGap(out.beats, t), lessThan(0.002));
      }
    });

    test('tracker-like 5 ms jitter still matches; 25 ms does not', () {
      final out = rhythmOf(bpm: 120, start: 0.3, end: 200);
      final into = rhythmOf(bpm: 120, end: 200);
      expect(
        _matcher
            .match(
              outgoing: _jittered(out, 5),
              incoming: _jittered(into, 5),
              bounds: _bounds(),
            )
            .refusal,
        isNull,
      );
      expect(
        _matcher
            .match(
              outgoing: _jittered(out, 25),
              incoming: into,
              bounds: _bounds(),
            )
            .refusal,
        BeatMatchRefusal.beatsDrift,
      );
    });
  });

  group('refusals: no beat match, the planner keeps its v1 choice', () {
    test('no rhythm, or low confidence on either side', () {
      final grid = rhythmOf(bpm: 120, end: 200);
      expect(
        _matcher
            .match(outgoing: null, incoming: grid, bounds: _bounds())
            .refusal,
        BeatMatchRefusal.noRhythm,
      );
      expect(
        _matcher
            .match(
              outgoing: grid,
              incoming: rhythmOf(bpm: 120, end: 200, tempoConfidence: 0.7),
              bounds: _bounds(),
            )
            .refusal,
        BeatMatchRefusal.lowConfidence,
      );
      expect(
        _matcher
            .match(
              outgoing: rhythmOf(bpm: 120, end: 200, downbeatConfidence: 0.5),
              incoming: grid,
              bounds: _bounds(),
            )
            .refusal,
        BeatMatchRefusal.lowConfidence,
      );
    });

    test('tempos further apart than 2 % are never stretched', () {
      final r = _matcher.match(
        outgoing: rhythmOf(bpm: 120, start: 0.3, end: 200),
        incoming: rhythmOf(bpm: 126, end: 200),
        bounds: _bounds(),
      );
      expect(r.refusal, BeatMatchRefusal.tempoMismatch);
    });

    test('no incoming downbeat within 4 s of its entry', () {
      final r = _matcher.match(
        outgoing: rhythmOf(bpm: 120, start: 0.3, end: 200),
        incoming: rhythmOf(bpm: 120, start: 5, end: 200),
        bounds: _bounds(),
      );
      expect(r.refusal, BeatMatchRefusal.noIncomingDownbeat);
    });

    test('an incoming tempo that wanders', () {
      final beats = <Duration>[];
      var t = 0.0;
      for (var i = 0; i < 400; i++) {
        beats.add(seconds(t));
        t += 0.5 + 0.08 * math.sin(i / 2);
      }
      final wandering = TrackRhythmFacts(
        tempoBpm: 120,
        tempoConfidence: 0.95,
        beats: beats,
        beatConfidence: 0.9,
        downbeats: [for (var i = 0; i < beats.length; i += 4) beats[i]],
        downbeatConfidence: 0.8,
        phrases: const [],
      );
      final r = _matcher.match(
        outgoing: rhythmOf(bpm: 120, start: 0.3, end: 200),
        incoming: wandering,
        bounds: _bounds(),
      );
      expect(r.refusal, BeatMatchRefusal.incomingIrregular);
    });

    test('no placement: outgoing beats end long before the window', () {
      final r = _matcher.match(
        outgoing: rhythmOf(bpm: 120, start: 0.3, end: 120),
        incoming: rhythmOf(bpm: 120, end: 200),
        bounds: _bounds(),
      );
      expect(r.refusal, BeatMatchRefusal.noPlacement);
    });

    test('one stray beat before the first incoming downbeat does not '
        'make its tempo irregular', () {
      final grid = rhythmOf(bpm: 120, start: 3, end: 200);
      final into = TrackRhythmFacts(
        tempoBpm: 120,
        tempoConfidence: 0.95,
        beats: [seconds(1.3), ...grid.beats],
        beatConfidence: 0.9,
        downbeats: grid.downbeats,
        downbeatConfidence: 0.8,
        phrases: grid.phrases,
      );
      final r = _matcher.match(
        outgoing: rhythmOf(bpm: 120, start: 0.3, end: 200),
        incoming: into,
        bounds: _bounds(entry: 1),
      );
      expect(r.refusal, isNull);
    });

    test('outgoing beats that wander near the window', () {
      final steady = rhythmOf(bpm: 120, start: 0.3, end: 200);
      final beats = [
        for (final (i, b) in steady.beats.indexed)
          b.inMilliseconds < 170000 ? b : b + seconds(0.09 * math.sin(i / 1.7)),
      ];
      final out = TrackRhythmFacts(
        tempoBpm: 120,
        tempoConfidence: 0.95,
        beats: beats,
        beatConfidence: 0.9,
        downbeats: [for (var i = 0; i < beats.length; i += 4) beats[i]],
        downbeatConfidence: 0.8,
        phrases: const [],
      );
      final r = _matcher.match(
        outgoing: out,
        incoming: rhythmOf(bpm: 120, end: 200),
        bounds: _bounds(),
      );
      expect(r.refusal, BeatMatchRefusal.outgoingIrregular);
    });

    test('outgoing beats that stop part way through the overlap', () {
      // Beats end at 190 s; the song (and the window) runs to 200 s.
      final r = _matcher.match(
        outgoing: rhythmOf(bpm: 120, start: 0.3, end: 190),
        incoming: rhythmOf(bpm: 120, end: 200),
        bounds: _bounds(earliestExit: 197),
      );
      expect(r.refusal, BeatMatchRefusal.outgoingBeatsEnd);
    });

    test('never exits before the earliest exit or after the latest', () {
      final out = rhythmOf(bpm: 120, start: 0.3, end: 200);
      final into = rhythmOf(bpm: 121, end: 200);
      final r = _matcher.match(
        outgoing: out,
        incoming: into,
        bounds: _bounds(earliestExit: 196, latestExit: 198.5),
      );
      for (final m in r.matches) {
        expect(
          m.exit,
          greaterThanOrEqualTo(seconds(196) - const Duration(milliseconds: 5)),
        );
        expect(m.exit, lessThanOrEqualTo(seconds(198.5)));
      }
    });
  });
}
