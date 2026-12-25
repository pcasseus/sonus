import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/player/domain/transitions/transition_plan.dart';

void main() {
  group('fusionDropCeiling (owner decision 2026-12-15 §7.2)', () {
    test('Subtle never omits musical content', () {
      expect(
        fusionDropCeiling(FusionPersonality.subtle, const Duration(minutes: 5)),
        Duration.zero,
      );
    });

    test('Balanced is the smaller of 5 s and 2 %', () {
      // 3 min: 2 % = 3.6 s.
      expect(
        fusionDropCeiling(
          FusionPersonality.balanced,
          const Duration(minutes: 3),
        ),
        const Duration(milliseconds: 3600),
      );
      // 10 min: 2 % = 12 s, capped at 5 s.
      expect(
        fusionDropCeiling(
          FusionPersonality.balanced,
          const Duration(minutes: 10),
        ),
        const Duration(seconds: 5),
      );
    });

    test('Bold is the smaller of 10 s and 5 %', () {
      // 3 min: 5 % = 9 s.
      expect(
        fusionDropCeiling(FusionPersonality.bold, const Duration(minutes: 3)),
        const Duration(seconds: 9),
      );
      // 4 min: 5 % = 12 s, capped at 10 s.
      expect(
        fusionDropCeiling(FusionPersonality.bold, const Duration(minutes: 4)),
        const Duration(seconds: 10),
      );
    });

    test('an unknown or empty duration allows nothing', () {
      for (final p in FusionPersonality.values) {
        expect(fusionDropCeiling(p, null), Duration.zero);
        expect(fusionDropCeiling(p, Duration.zero), Duration.zero);
      }
    });
  });

  test('plan geometry: overlap and crossover in both files', () {
    const plan = TransitionPlan(
      kind: TransitionKind.fade,
      origin: TransitionOrigin.crossfade,
      outgoingFadeStart: Duration(seconds: 172),
      outgoingExit: Duration(seconds: 180),
      incomingEntry: Duration(milliseconds: 300),
      crossoverOffset: Duration(seconds: 4),
    );
    expect(plan.overlap, const Duration(seconds: 8));
    expect(plan.overlaps, isTrue);
    expect(plan.crossoverInOutgoing, const Duration(seconds: 176));
    expect(plan.crossoverInIncoming, const Duration(milliseconds: 4300));
  });

  test('beat-matched geometry: the overlap is heard time, the outgoing '
      'file advances by the rate', () {
    const plan = TransitionPlan(
      kind: TransitionKind.blend,
      origin: TransitionOrigin.fusion,
      outgoingFadeStart: Duration(seconds: 172),
      outgoingExit: Duration(milliseconds: 180160),
      incomingEntry: Duration.zero,
      crossoverOffset: Duration(seconds: 4),
      planVersion: 2,
      outgoingRate: 1.02,
      rateGlide: Duration(seconds: 4),
    );
    expect(plan.beatMatched, isTrue);
    expect(plan.outgoingSpan, const Duration(milliseconds: 8160));
    expect(plan.overlap, const Duration(seconds: 8));
    expect(
      plan.outgoingAt(const Duration(seconds: 4)),
      const Duration(milliseconds: 176080),
    );
    expect(plan.crossoverInOutgoing, const Duration(milliseconds: 176080));
  });

  test('stored enum names are permanent', () {
    expect(TransitionKind.values.map((k) => k.name), [
      'gapless',
      'cut',
      'fade',
      'blend',
    ]);
    expect(TransitionCurve.values.map((c) => c.name), [
      'linear',
      'equalPower',
      'exponential',
    ]);
    expect(TransitionOrigin.values.map((o) => o.name), ['crossfade', 'fusion']);
  });

  test('a full-file window trims nothing', () {
    const w = PlaybackWindow.full();
    expect(w.isFullFile, isTrue);
    expect(w.trimmedLeading, Duration.zero);
  });
}
