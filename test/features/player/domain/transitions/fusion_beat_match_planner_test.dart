// Sonus 1.7 Fusion: beat-matched blends in the planner. Synthetic,
// labelled facts; these prove the rules (only for close tempos and
// confident beats, never past the drop ceiling, never instead of a safer
// plan). Musical quality is unverified until listening QA.
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/player/domain/transitions/beat_match.dart';
import 'package:sonus_next/features/player/domain/transitions/fusion_intelligence.dart';
import 'package:sonus_next/features/player/domain/transitions/fusion_parameters.dart';
import 'package:sonus_next/features/player/domain/transitions/fusion_planner.dart';
import 'package:sonus_next/features/player/domain/transitions/transition_facts.dart';
import 'package:sonus_next/features/player/domain/transitions/transition_plan.dart';

import 'musical_test_support.dart';
import 'transition_test_support.dart';

const _all = FusionPlanner(intelligence: FusionIntelligence.experimental());
const _dp9 = FusionPlanner(
  intelligence: FusionIntelligence(
    phraseAlignment: true,
    harmonicGuard: true,
    energyGuard: true,
    vocalGuard: true,
  ),
);
const _noSwap = FusionPlanner(
  intelligence: FusionIntelligence(beatMatching: true),
);

const _mixing = [FusionPersonality.balanced, FusionPersonality.bold];

(TrackTransitionFacts, TrackTransitionFacts) _pair({
  double inBpm = 121,
  double tempoConfidence = 0.95,
}) => (
  withMusic(
    trackOf('a', longFadeOut()),
    rhythm: rhythmOf(bpm: 120, start: 0.6, end: 200),
  ),
  withMusic(
    trackOf('b', punchyIntro()),
    rhythm: rhythmOf(bpm: inBpm, end: 210, tempoConfidence: tempoConfidence),
  ),
);

FusionDecision _decide(
  FusionPlanner planner,
  (TrackTransitionFacts, TrackTransitionFacts) pair,
  FusionPersonality personality,
) => planner.decide(
  TransitionPairFacts(current: pair.$1, next: pair.$2),
  FusionSettings(personality: personality),
);

double _s(Duration d) => d.inMicroseconds / 1e6;

void main() {
  group('close tempo, confident beats', () {
    for (final p in _mixing) {
      test('$p, 120 → 121 BPM: a beat-matched blend, its incoming beats '
          'on the outgoing beats as heard', () {
        final pair = _pair();
        final d = _decide(_all, pair, p);
        expect(d.choice, FusionChoice.beatMatchedBlend);
        final plan = d.plan;
        expect(plan.planVersion, 2);
        expect(plan.kind, TransitionKind.blend);
        expect(plan.outgoingRate, closeTo(121 / 120, 1e-4));
        expect(plan.rateGlide, greaterThan(Duration.zero));
        // The glide finishes before the fade, inside the outgoing file.
        expect(plan.rateGlide, lessThanOrEqualTo(plan.outgoingFadeStart));
        // Heard overlap and outgoing file span agree through the rate.
        expect(
          _s(plan.outgoingSpan),
          closeTo(_s(plan.overlap) * plan.outgoingRate, 0.002),
        );
        // The exit is in whole milliseconds.
        expect(
          _s(plan.outgoingAt(plan.overlap)),
          closeTo(_s(plan.outgoingExit), 0.001),
        );
        expect(plan.crossoverOffset, lessThan(plan.overlap));
        // Each incoming beat lands on an outgoing beat.
        final out = pair.$1.analysis!.rhythm!.beats;
        for (final b in pair.$2.analysis!.rhythm!.beats) {
          final heard = b - plan.incomingEntry;
          if (heard.isNegative || heard >= plan.overlap) continue;
          final at = _s(plan.outgoingAt(heard));
          final gap = out
              .map((o) => (_s(o) - at).abs())
              .reduce((a, b) => a < b ? a : b);
          expect(gap, lessThan(0.004), reason: 'incoming beat at $heard');
        }
      });

      test('$p: never drops more than the ceiling', () {
        final pair = _pair();
        final d = _decide(_all, pair, p);
        expect(
          d.plan.droppedContent,
          lessThanOrEqualTo(fusionDropCeiling(p, pair.$1.duration)),
        );
      });
    }

    test('the bass swap is an incoming downbeat inside the overlap', () {
      final pair = _pair();
      final plan = _decide(_all, pair, FusionPersonality.bold).plan;
      final swap = plan.bassSwapOffset!;
      expect(swap, greaterThan(Duration.zero));
      expect(swap, lessThan(plan.overlap));
      expect(
        pair.$2.analysis!.rhythm!.downbeats,
        contains(plan.incomingEntry + swap),
      );
    });

    test('with the bass swap off, a beat-matched blend has none', () {
      final plan = _decide(_noSwap, _pair(), FusionPersonality.bold).plan;
      expect(plan.outgoingRate, isNot(1));
      expect(plan.bassSwapOffset, isNull);
    });

    test('equal tempo plays at native speed with no glide', () {
      final d = _decide(_all, _pair(inBpm: 120), FusionPersonality.bold);
      expect(d.choice, FusionChoice.beatMatchedBlend);
      expect(d.plan.outgoingRate, 1);
      expect(d.plan.rateGlide, Duration.zero);
      expect(d.plan.overlap, d.plan.outgoingSpan);
    });
  });

  group('no beat match: exactly the plan without it', () {
    void expectUnmatched(
      (TrackTransitionFacts, TrackTransitionFacts) pair,
      FusionPersonality p,
      BeatMatchRefusal refusal,
    ) {
      final d = _decide(_all, pair, p);
      expect(d.choice, isNot(FusionChoice.beatMatchedBlend));
      expect(d.beatMatch?.refusal, refusal);
      expect(d.plan, _decide(_dp9, pair, p).plan);
      expect(d.plan.outgoingRate, 1);
      expect(d.plan.bassSwapOffset, isNull);
    }

    for (final p in _mixing) {
      test('$p: 120 → 126 BPM is beyond the 2 % rate limit', () {
        expectUnmatched(_pair(inBpm: 126), p, BeatMatchRefusal.tempoMismatch);
      });

      test('$p: unconfident incoming tempo', () {
        expectUnmatched(
          _pair(tempoConfidence: 0.7),
          p,
          BeatMatchRefusal.lowConfidence,
        );
      });
    }

    test('Subtle drops no music, so it never beat-matches', () {
      final d = _decide(_all, _pair(), FusionPersonality.subtle);
      expect(d.choice, isNot(FusionChoice.beatMatchedBlend));
      expect(d.plan.outgoingRate, 1);
      expect(d.plan.droppedContent, Duration.zero);
    });

    test('a hard ending stays conservative', () {
      final pair = (
        withMusic(
          trackOf('a', hardEnding()),
          rhythm: rhythmOf(bpm: 120, start: 0.6, end: 199),
        ),
        _pair().$2,
      );
      for (final p in FusionPersonality.values) {
        final d = _decide(_all, pair, p);
        expect(d.choice, isNot(FusionChoice.beatMatchedBlend));
        expect(d.plan.outgoingRate, 1);
      }
    });
  });
}
