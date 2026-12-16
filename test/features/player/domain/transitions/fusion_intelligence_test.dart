// Sonus 1.7 DP9: Fusion musical intelligence in the planner. Synthetic,
// labelled facts; these prove the rules (off = v1, never longer, never
// more dropped, guards only make plans safer). Musical quality is
// unverified until listening QA (F6-7).
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/player/domain/transitions/fusion_intelligence.dart';
import 'package:sonus_next/features/player/domain/transitions/fusion_parameters.dart';
import 'package:sonus_next/features/player/domain/transitions/fusion_planner.dart';
import 'package:sonus_next/features/player/domain/transitions/phrase_alignment.dart';
import 'package:sonus_next/features/player/domain/transitions/playback_transition_planner.dart';
import 'package:sonus_next/features/player/domain/transitions/playback_transition_settings.dart';
import 'package:sonus_next/features/player/domain/transitions/transition_curves.dart';
import 'package:sonus_next/features/player/domain/transitions/transition_facts.dart';
import 'package:sonus_next/features/player/domain/transitions/transition_plan.dart';

import 'musical_test_support.dart';
import 'transition_test_support.dart';

const _v1 = FusionPlanner();
const _all = FusionPlanner(intelligence: FusionIntelligence.experimental());
const _alignOnly = FusionPlanner(
  intelligence: FusionIntelligence(phraseAlignment: true),
);

TrackRhythmFacts _out120() => rhythmOf(bpm: 120, start: 0.6, end: 200);
TrackRhythmFacts _in120() => rhythmOf(bpm: 120, end: 210);

/// Every facts-only profile of the v1 evaluation matrix, as (out, in).
List<(String, TrackTransitionFacts, TrackTransitionFacts)> _matrix() {
  final profiles = {
    'hard': hardEnding(),
    'fadeOut': longFadeOut(),
    'trailing': trailingSilence(),
    'hidden': hiddenTrack(),
    'soft': softIntro(),
    'punchy': punchyIntro(),
    'short': shortTrack(),
  };
  return [
    for (final a in profiles.entries)
      for (final b in profiles.entries)
        ('${a.key}→${b.key}', trackOf('a', a.value), trackOf('b', b.value)),
  ];
}

/// [track] with every kind of musical fact, all confident.
TrackTransitionFacts _musical(TrackTransitionFacts track, {int tonic = 0}) {
  final seconds = track.duration.inMilliseconds / 1000;
  return withMusic(
    track,
    rhythm: rhythmOf(bpm: 120, start: 0.6, end: seconds - 1),
    harmony: harmonyOf(tonic),
    vocals: vocalsOf(seconds + 1, [(0, seconds + 1)]),
  );
}

FusionDecision _decide(
  FusionPlanner planner,
  TrackTransitionFacts a,
  TrackTransitionFacts b, [
  FusionPersonality personality = FusionPersonality.balanced,
]) => planner.decide(
  TransitionPairFacts(current: a, next: b),
  FusionSettings(personality: personality),
);

void main() {
  test(
    'the default planner and the build default are v1: intelligence off',
    () {
      expect(const FusionPlanner().intelligence.anyEnabled, isFalse);
      expect(fusionIntelligenceActivated, isFalse);
      expect(FusionIntelligence.forBuild.anyEnabled, isFalse);
    },
  );

  group('off means v1, exactly', () {
    test('musical facts are ignored with intelligence off (49 pairs × 3 '
        'personalities)', () {
      for (final (name, a, b) in _matrix()) {
        for (final p in FusionPersonality.values) {
          final plain = _decide(_v1, a, b, p);
          final rich = _decide(_v1, _musical(a), _musical(b, tonic: 6), p);
          expect(rich.plan, plain.plan, reason: '$name $p');
          expect(rich.choice, plain.choice, reason: '$name $p');
          expect(rich.alignment, isNull);
          expect(rich.harmony, isNull);
        }
      }
    });

    test('with intelligence on but no musical facts, plans equal v1', () {
      for (final (name, a, b) in _matrix()) {
        for (final p in FusionPersonality.values) {
          expect(
            _decide(_all, a, b, p).plan,
            _decide(_v1, a, b, p).plan,
            reason: '$name $p',
          );
        }
      }
    });
  });

  group('F6-4 phrase alignment', () {
    test('confident 120/120 BPM: the v1 blend starts later on a phrase, '
        'same exit, entry and drop', () {
      for (final p in [FusionPersonality.balanced, FusionPersonality.bold]) {
        final a = withMusic(trackOf('a', longFadeOut()), rhythm: _out120());
        final b = withMusic(trackOf('b', punchyIntro()), rhythm: _in120());
        final v1 = _decide(_v1, a, b, p).plan;
        final d = _decide(_alignOnly, a, b, p);
        expect(d.choice, FusionChoice.alignedBlend, reason: '$p');
        expect(d.plan.kind, TransitionKind.blend);
        expect(d.plan.outgoingFadeStart, seconds(192.6));
        expect(d.plan.outgoingExit, v1.outgoingExit);
        expect(d.plan.incomingEntry, v1.incomingEntry);
        expect(d.plan.droppedContent, v1.droppedContent);
        expect(d.plan.trimmedTrailing, v1.trimmedTrailing);
        expect(d.plan.overlap, lessThan(v1.overlap));
        expect(
          d.plan.crossoverOffset,
          TransitionCurves.crossoverOffset(d.plan.overlap),
        );
        expect(d.alignment!.alignment!.onPhrase, isTrue);
        // The engine's own D3 checks accept it.
        expect(
          TransitionPlanGuard.rejection(
            d.plan,
            settings: PlaybackTransitionSettings(
              fusionEnabled: true,
              fusionPersonality: p,
            ),
            outgoingDuration: a.duration,
            incomingDuration: b.duration,
          ),
          isNull,
        );
      }
    });

    test('refused alignment keeps the v1 plan exactly', () {
      final a = withMusic(trackOf('a', longFadeOut()), rhythm: _out120());
      final cases = {
        'tempo 2.5 % apart': rhythmOf(bpm: 123, end: 210),
        'drifting 1.5 %': rhythmOf(bpm: 121.8, end: 210),
        'low tempo confidence': rhythmOf(
          bpm: 120,
          end: 210,
          tempoConfidence: 0.6,
        ),
        'free-time intro': rhythmOf(bpm: 120, start: 12, end: 210),
      };
      final v1 = _decide(_v1, a, trackOf('b', punchyIntro())).plan;
      for (final entry in cases.entries) {
        final b = withMusic(trackOf('b', punchyIntro()), rhythm: entry.value);
        final d = _decide(_alignOnly, a, b);
        expect(d.plan, v1, reason: entry.key);
        expect(d.choice, FusionChoice.blend, reason: entry.key);
        expect(d.alignment!.refusal, isNotNull, reason: entry.key);
      }
    });

    test('alignment is only tried on a v1 blend: fades, cuts and protected '
        'pairs are untouched', () {
      final rhythmA = _out120();
      final rhythmB = _in120();
      for (final (name, a, b) in _matrix()) {
        for (final p in FusionPersonality.values) {
          final plain = _decide(_v1, a, b, p);
          if (plain.choice == FusionChoice.blend) continue;
          final d = _decide(
            _alignOnly,
            withMusic(a, rhythm: rhythmA),
            withMusic(b, rhythm: rhythmB),
            p,
          );
          expect(d.plan, plain.plan, reason: '$name $p');
          expect(d.alignment, isNull, reason: '$name $p');
        }
      }
      final album = _alignOnly.decide(
        TransitionPairFacts(
          current: withMusic(
            trackOf('a', longFadeOut(), continuity: AlbumContinuity.continuous),
            rhythm: rhythmA,
          ),
          next: withMusic(
            trackOf('b', punchyIntro(), continuity: AlbumContinuity.continuous),
            rhythm: rhythmB,
          ),
          consecutiveInAlbum: true,
        ),
        const FusionSettings(),
      );
      expect(album.choice, FusionChoice.protectedPair);
      expect(album.plan.overlaps, isFalse);
    });

    test('Subtle never blends, so it is never aligned', () {
      final d = _decide(
        _all,
        withMusic(trackOf('a', longFadeOut()), rhythm: _out120()),
        withMusic(trackOf('b', punchyIntro()), rhythm: _in120()),
        FusionPersonality.subtle,
      );
      expect(d.plan.kind, isNot(TransitionKind.blend));
      expect(d.alignment, isNull);
    });
  });

  group('harmonic guard', () {
    final a = trackOf('a', longFadeOut());
    final b = trackOf('b', punchyIntro());

    test('a confident clash (C major → F# major) caps the blend; '
        'Balanced falls back to the fade (the 6 s blend drops too much)', () {
      final d = _decide(
        _all,
        withMusic(a, harmony: harmonyOf(0)),
        withMusic(b, harmony: harmonyOf(6)),
      );
      expect(d.harmony!.verdict.name, 'clash');
      expect(d.choice, FusionChoice.fade);
      expect(d.plan, _decide(_v1, a, b).candidates[1].plan);
    });

    test('Bold: no blend longer than 6 s and nothing more dropped', () {
      final v1 = _decide(_v1, a, b, FusionPersonality.bold).plan;
      final d = _decide(
        _all,
        withMusic(a, harmony: harmonyOf(0)),
        withMusic(b, harmony: harmonyOf(1)),
        FusionPersonality.bold,
      );
      expect(d.plan.overlap, lessThanOrEqualTo(const Duration(seconds: 6)));
      expect(d.plan.droppedContent, lessThanOrEqualTo(v1.droppedContent));
    });

    test('compatible keys or low confidence: v1', () {
      for (final (harmonyA, harmonyB) in [
        (harmonyOf(0), harmonyOf(7)),
        (harmonyOf(0), harmonyOf(9, minor: true)),
        (harmonyOf(0), harmonyOf(6, confidence: 0.5)),
      ]) {
        expect(
          _decide(
            _all,
            withMusic(a, harmony: harmonyA),
            withMusic(b, harmony: harmonyB),
          ).plan,
          _decide(_v1, a, b).plan,
        );
      }
    });
  });

  group('energy guard', () {
    // A tail held at -30 dBFS over a -50 dBFS intro: after C the outgoing
    // song would bury the incoming one.
    final a = trackOf('a', [
      const Segment.silence(0.6),
      const Segment(180, -12),
      const Segment(20, -12, -30),
      const Segment(3, -30, -75),
      const Segment.silence(1.5),
    ]);
    TrackTransitionFacts intro(double db) => trackOf('b', [
      Segment(12, db),
      const Segment(190, -12),
      const Segment(10, -12, -70),
      const Segment.silence(1.2),
    ]);
    const energy = FusionPlanner(
      intelligence: FusionIntelligence(energyGuard: true),
    );

    test('a loud tail over a quiet intro: the blend is shortened', () {
      final v1 = _decide(_v1, a, intro(-50));
      final d = _decide(energy, a, intro(-50));
      expect(v1.plan.overlap, const Duration(seconds: 8));
      expect(d.plan.kind, TransitionKind.blend);
      expect(d.plan.overlap, const Duration(seconds: 6));
      expect(d.plan.outgoingExit, v1.plan.outgoingExit);
      expect(d.plan.droppedContent, Duration.zero);
      expect(
        d.candidates.map((c) => c.rejection),
        contains(FusionRejection.energyStep),
      );
    });

    test('a loud intro over a faded tail (the usual blend) is kept', () {
      final a = trackOf('a', longFadeOut());
      final b = trackOf('b', punchyIntro());
      expect(_decide(energy, a, b).plan, _decide(_v1, a, b).plan);
    });

    test('a moderately quiet intro is kept', () {
      expect(
        _decide(energy, a, intro(-40)).plan,
        _decide(_v1, a, intro(-40)).plan,
      );
    });
  });

  group('vocal guard (F6-6)', () {
    final a = trackOf('a', longFadeOut());
    final b = trackOf('b', punchyIntro());
    const vocal = FusionPlanner(
      intelligence: FusionIntelligence(vocalGuard: true),
    );

    test('both singing through the overlap: no blend, the fade instead', () {
      final d = _decide(
        vocal,
        withMusic(a, vocals: vocalsOf(203, [(100, 200)])),
        withMusic(b, vocals: vocalsOf(212, [(0, 40)])),
      );
      expect(d.choice, FusionChoice.fade);
      expect(
        d.candidates.map((c) => c.rejection),
        contains(FusionRejection.vocalClash),
      );
    });

    test('an instrumental intro, an unsure curve, or one side unknown: v1', () {
      final v1 = _decide(_v1, a, b).plan;
      final outSinging = withMusic(a, vocals: vocalsOf(203, [(100, 200)]));
      expect(
        _decide(
          vocal,
          outSinging,
          withMusic(b, vocals: vocalsOf(212, [(20, 60)])),
        ).plan,
        v1,
      );
      expect(
        _decide(
          vocal,
          outSinging,
          withMusic(b, vocals: vocalsOf(212, [(0, 40)], confidence: 0.4)),
        ).plan,
        v1,
      );
      expect(_decide(vocal, outSinging, b).plan, v1);
    });

    test('at most 1.5 s of both singing is allowed', () {
      // v1 overlap: outgoing 188.9 → 196.9 over incoming 0 → 8.
      final out = withMusic(a, vocals: vocalsOf(203, [(100, 190.3)]));
      final fits = _decide(
        vocal,
        out,
        withMusic(b, vocals: vocalsOf(212, [(0, 40)])),
      );
      expect(fits.plan, _decide(_v1, a, b).plan);
      final over = _decide(
        vocal,
        withMusic(a, vocals: vocalsOf(203, [(100, 190.6)])),
        withMusic(b, vocals: vocalsOf(212, [(0, 40)])),
      );
      expect(over.plan.kind, isNot(TransitionKind.blend));
    });
  });

  test('every feature on, confident everything: still within the ceiling '
      'and no longer than v1', () {
    for (final p in FusionPersonality.values) {
      final a = _musical(trackOf('a', longFadeOut()));
      final b = _musical(trackOf('b', punchyIntro()));
      final v1 = _decide(_v1, a, b, p).plan;
      final d = _decide(_all, a, b, p);
      expect(d.plan.overlap, lessThanOrEqualTo(v1.overlap));
      expect(d.plan.droppedContent, lessThanOrEqualTo(v1.droppedContent));
      expect(
        d.plan.droppedContent,
        lessThanOrEqualTo(fusionDropCeiling(p, a.duration)),
      );
    }
  });

  test('AlignmentRefusal names are stable diagnostics', () {
    expect(AlignmentRefusal.values.map((r) => r.name), [
      'noRhythm',
      'lowConfidence',
      'tempoMismatch',
      'noIncomingDownbeat',
      'noOutgoingDownbeat',
      'beatsDrift',
    ]);
  });
}
