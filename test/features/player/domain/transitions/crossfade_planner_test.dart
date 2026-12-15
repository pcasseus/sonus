// App Update 1.7 Audio Lab, F4-2: the conventional crossfade, and the
// crossover point C from the gain curves.
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/player/domain/transitions/crossfade_planner.dart';
import 'package:sonus_next/features/player/domain/transitions/transition_curves.dart';
import 'package:sonus_next/features/player/domain/transitions/transition_facts.dart';
import 'package:sonus_next/features/player/domain/transitions/transition_plan.dart';

import 'transition_test_support.dart';

const _planner = CrossfadePlanner();

Duration _ms(int ms) => Duration(milliseconds: ms);

/// 1.2 s silence, 180 s of music, 8 s silence: 189.2 s.
final _song = [
  const Segment.silence(1.2),
  const Segment(180, -12),
  const Segment.silence(8),
];

TransitionPairFacts _pair({
  List<Segment>? current,
  List<Segment>? next,
  bool consecutive = false,
  bool sameEntry = false,
  AlbumContinuity continuity = AlbumContinuity.notContinuous,
  bool withAnalysis = true,
}) => TransitionPairFacts(
  current: trackOf(
    'a',
    current ?? _song,
    continuity: continuity,
    withAnalysis: withAnalysis,
  ),
  next: trackOf(
    'b',
    next ?? _song,
    continuity: continuity,
    withAnalysis: withAnalysis,
  ),
  consecutiveInAlbum: consecutive,
  sameEntry: sameEntry,
);

TransitionPlan _plan(
  TransitionPairFacts pair, {
  int seconds = 6,
  bool skipSilence = false,
}) => _planner.plan(
  pair,
  CrossfadeSettings(
    duration: Duration(seconds: seconds),
    skipSilence: skipSilence,
  ),
);

void main() {
  group('crossover C from the curves', () {
    test('equal-power, linear and exponential pairs cross at the midpoint', () {
      for (final curve in TransitionCurve.values) {
        expect(
          TransitionCurves.crossoverOffset(
            const Duration(seconds: 8),
            outCurve: curve,
            inCurve: curve,
          ),
          const Duration(seconds: 4),
          reason: curve.name,
        );
      }
    });

    test('an asymmetric pair crosses where the gains first meet', () {
      const overlap = Duration(seconds: 10);
      final c = TransitionCurves.crossoverOffset(
        overlap,
        outCurve: TransitionCurve.linear,
        inCurve: TransitionCurve.equalPower,
      );
      double t(Duration d) => d.inMilliseconds / overlap.inMilliseconds;
      final atC = t(c);
      final before = t(c - _ms(1));
      expect(
        TransitionCurves.fadeInGain(TransitionCurve.equalPower, atC),
        greaterThanOrEqualTo(
          TransitionCurves.fadeOutGain(TransitionCurve.linear, atC) -
              TransitionCurves.gainTolerance,
        ),
      );
      expect(
        TransitionCurves.fadeInGain(TransitionCurve.equalPower, before),
        lessThan(TransitionCurves.fadeOutGain(TransitionCurve.linear, before)),
      );
      // sin rises faster than 1 - t falls: before the midpoint.
      expect(c, lessThan(const Duration(seconds: 5)));
    });

    test('equal-power sums to constant power, as the mixer does', () {
      for (var i = 0; i <= 10; i++) {
        final t = i / 10;
        final out = TransitionCurves.fadeOutGain(TransitionCurve.equalPower, t);
        final into = TransitionCurves.fadeInGain(TransitionCurve.equalPower, t);
        expect(out * out + into * into, closeTo(1, 1e-9));
      }
      expect(
        TransitionCurves.fadeOutGain(TransitionCurve.equalPower, 0.5),
        closeTo(math.sqrt1_2, 1e-9),
      );
    });

    test('no overlap: C is zero', () {
      expect(TransitionCurves.crossoverOffset(Duration.zero), Duration.zero);
    });
  });

  group('conventional crossfade', () {
    test('a fixed equal-power overlap at the end of the file', () {
      final plan = _plan(_pair());
      expect(plan.kind, TransitionKind.fade);
      expect(plan.origin, TransitionOrigin.crossfade);
      expect(plan.overlap, const Duration(seconds: 6));
      expect(plan.outgoingExit, _ms(189200));
      expect(plan.outgoingFadeStart, _ms(183200));
      expect(plan.incomingEntry, Duration.zero);
      expect(plan.crossoverOffset, const Duration(seconds: 3));
      expect(plan.outCurve, TransitionCurve.equalPower);
      expect(plan.inCurve, TransitionCurve.equalPower);
      expect(plan.droppedContent, Duration.zero);
      expect(plan.trimmedTrailing, Duration.zero);
      expect(plan.trimmedLeading, Duration.zero);
    });

    test('with silence handling on, it uses the effective windows', () {
      final plan = _plan(_pair(), skipSilence: true);
      // Window 1.0 s .. 181.7 s on both songs.
      expect(plan.outgoingExit, _ms(181700));
      expect(plan.outgoingFadeStart, _ms(175700));
      expect(plan.incomingEntry, _ms(1000));
      expect(plan.trimmedTrailing, _ms(189200 - 181700));
      expect(plan.trimmedLeading, _ms(1000));
      expect(plan.droppedContent, Duration.zero);
    });

    test('never overlaps a track shorter than 30 s (R-13)', () {
      for (final pair in [
        _pair(current: shortTrack()),
        _pair(next: shortTrack()),
      ]) {
        final plan = _plan(pair);
        expect(plan.overlaps, isFalse);
        expect(plan.kind, TransitionKind.gapless);
        expect(plan.crossoverOffset, Duration.zero);
      }
    });

    test('the overlap is at most a third of either track (R-13)', () {
      final short = [const Segment(45, -12)];
      final plan = _plan(_pair(next: short), seconds: 20);
      expect(plan.overlap, const Duration(seconds: 15));
      expect(plan.crossoverOffset, _ms(7500));
    });

    test('album-consecutive tracks of a continuous album play gapless', () {
      final plan = _plan(
        _pair(consecutive: true, continuity: AlbumContinuity.continuous),
        skipSilence: true,
      );
      expect(plan.kind, TransitionKind.gapless);
      expect(plan.overlaps, isFalse);
      expect(plan.outgoingExit, _ms(189200));
      expect(plan.incomingEntry, Duration.zero);
      expect(plan.trimmedTrailing, Duration.zero);
      expect(plan.trimmedLeading, Duration.zero);
    });

    test('the same album out of order (shuffle) still crossfades', () {
      final plan = _plan(_pair(continuity: AlbumContinuity.continuous));
      expect(plan.kind, TransitionKind.fade);
      // ...but the whole album stays untrimmed.
      final trimmed = _plan(
        _pair(continuity: AlbumContinuity.continuous),
        skipSilence: true,
      );
      expect(trimmed.trimmedTrailing, Duration.zero);
      expect(trimmed.outgoingExit, _ms(189200));
    });

    test('an unknown boundary does not stop a conventional crossfade', () {
      final plan = _plan(_pair(consecutive: true, withAnalysis: false));
      expect(plan.kind, TransitionKind.fade);
    });

    test('Repeat One never transitions into itself', () {
      final plan = _plan(_pair(sameEntry: true));
      expect(plan.overlaps, isFalse);
      expect(plan.kind, TransitionKind.gapless);
      final trimmed = _plan(_pair(sameEntry: true), skipSilence: true);
      expect(trimmed.overlaps, isFalse);
      expect(trimmed.kind, TransitionKind.cut);
    });

    test('a zero duration is gapless; without silence trims, not a cut', () {
      final plan = _plan(_pair(), seconds: 0);
      expect(plan.kind, TransitionKind.gapless);
      expect(plan.outgoingExit, _ms(189200));
      expect(
        _plan(_pair(), seconds: 0, skipSilence: true).kind,
        TransitionKind.cut,
      );
    });

    test('needs no analysis', () {
      final plan = _plan(_pair(withAnalysis: false), skipSilence: true);
      expect(plan.kind, TransitionKind.fade);
      expect(plan.outgoingExit, _ms(189200));
      expect(plan.trimmedTrailing, Duration.zero);
    });

    test('an Audio Edit crossfades out of its own end', () {
      final pair = TransitionPairFacts(
        current: trackOf(
          'a',
          _song,
          edit: const PlaybackBounds(
            start: Duration(seconds: 10),
            end: Duration(seconds: 100),
          ),
        ),
        next: trackOf('b', _song),
      );
      final plan = _plan(pair);
      expect(plan.outgoingExit, const Duration(seconds: 100));
      expect(plan.outgoingFadeStart, const Duration(seconds: 94));
      expect(plan.trimmedTrailing, Duration.zero);
    });
  });
}
