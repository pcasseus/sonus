// Sonus 1.7 DP9: invariants of Fusion with musical intelligence over
// random (seeded) analysis profiles and musical facts. Above all: the
// owner's drop ceiling, and that intelligence only ever makes the v1 plan
// shorter or safer. Also a review audit of v1 itself (DP9 item 1).
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/player/domain/transitions/energy_profile.dart';
import 'package:sonus_next/features/player/domain/transitions/fusion_intelligence.dart';
import 'package:sonus_next/features/player/domain/transitions/fusion_parameters.dart';
import 'package:sonus_next/features/player/domain/transitions/fusion_planner.dart';
import 'package:sonus_next/features/player/domain/transitions/fusion_sides.dart';
import 'package:sonus_next/features/player/domain/transitions/playback_transition_planner.dart';
import 'package:sonus_next/features/player/domain/transitions/playback_transition_settings.dart';
import 'package:sonus_next/features/player/domain/transitions/silence_window_policy.dart';
import 'package:sonus_next/features/player/domain/transitions/transition_facts.dart';
import 'package:sonus_next/features/player/domain/transitions/transition_plan.dart';
import 'package:sonus_next/features/player/domain/transitions/transition_protection.dart';

import 'musical_test_support.dart';
import 'transition_test_support.dart';

const _iterations = 3000;
const _policy = SilenceWindowPolicy();
const _parameters = FusionParameters();
const _v1 = FusionPlanner();

double _between(math.Random r, double low, double high) =>
    low + r.nextDouble() * (high - low);

T _pick<T>(math.Random r, List<T> values) => values[r.nextInt(values.length)];

/// Mostly trusted songs with fade-out tails or decays (where blends
/// happen), plus hard endings, hidden tracks and short interludes.
List<Segment> _segments(math.Random r) {
  final body = _between(r, -24, -8);
  return [
    if (r.nextInt(3) > 0) Segment.silence(_between(r, 0.05, 4)),
    if (r.nextInt(3) == 0) Segment(_between(r, 1, 15), body - 30, body),
    Segment(_pick(r, [_between(r, 10, 30), _between(r, 40, 300)]), body),
    ...switch (r.nextInt(5)) {
      0 => <Segment>[],
      1 => [Segment(_between(r, 2, 4), body, -70)],
      2 => [
        Segment(_between(r, 1, 4), body, -70),
        Segment.silence(_between(r, 2, 30)),
        Segment(_between(r, 5, 40), body),
      ],
      _ => [Segment(_between(r, 3, 40), body, _between(r, body - 30, -90))],
    },
    if (r.nextInt(5) > 0) Segment.silence(_between(r, 0.3, 12)),
  ];
}

TrackRhythmFacts? _rhythm(math.Random r, double seconds) {
  if (r.nextInt(4) == 0) return null;
  return rhythmOf(
    bpm: _pick(r, [120.0, 120 * _between(r, 0.97, 1.03), 120.05]),
    start: _between(r, 0, 3),
    end: seconds - _between(r, 0, 4),
    // Mostly confident (the gates are exercised by the rest).
    tempoConfidence: _pick(r, [0.6, 0.9, 0.95, 0.99]),
    beatConfidence: _pick(r, [0.5, 0.8, 0.9]),
    downbeatConfidence: _pick(r, [0.4, 0.7, 0.8]),
    phraseBars: _pick(r, [4, 8, 16]),
    withPhrases: r.nextBool(),
  );
}

TrackTransitionFacts _track(math.Random r, String id) {
  final segments = _segments(r);
  final seconds = segments.fold(0.0, (s, x) => s + x.seconds);
  final base = trackOf(
    id,
    segments,
    analysis: analysisOf(
      segments,
      lufs: _between(r, -22, -8),
      truePeak: _between(r, -6, 0),
      trusted: r.nextInt(8) > 0,
    ),
    continuity: _pick(r, [
      AlbumContinuity.notContinuous,
      AlbumContinuity.notContinuous,
      AlbumContinuity.continuous,
      AlbumContinuity.unknown,
    ]),
    live: r.nextInt(10) == 0,
    gainDb: r.nextInt(3) == 0 ? _between(r, -8, 8) : 0,
  );
  return withMusic(
    base,
    rhythm: _rhythm(r, seconds),
    harmony: r.nextInt(3) == 0
        ? null
        : harmonyOf(
            r.nextInt(12),
            minor: r.nextBool(),
            confidence: _between(r, 0.3, 1),
          ),
    vocals: r.nextInt(3) == 0
        ? null
        : vocalsOf(seconds + 1, [
            for (var i = 0; i < 4; i++)
              (_between(r, 0, seconds), _between(r, 0, seconds)),
          ], confidence: _between(r, 0.3, 1)),
  );
}

/// A trusted, unprotected song with a fade-out tail (where v1 blends),
/// with a confident grid at [bpm] most of the time.
TrackTransitionFacts _blendProne(math.Random r, String id, double bpm) {
  final body = _between(r, -20, -8);
  final segments = [
    Segment.silence(_between(r, 0.3, 2)),
    Segment(_between(r, 40, 300), body),
    Segment(_between(r, 4, 40), body, _between(r, -90, -50)),
    Segment.silence(_between(r, 1, 8)),
  ];
  final seconds = segments.fold(0.0, (s, x) => s + x.seconds);
  return withMusic(
    trackOf(
      id,
      segments,
      analysis: analysisOf(
        segments,
        lufs: body - _between(r, 0, 3),
        truePeak: _between(r, -6, -0.5),
      ),
    ),
    rhythm: r.nextInt(5) == 0
        ? _rhythm(r, seconds)
        : rhythmOf(
            bpm: bpm,
            start: _between(r, 0, 2.5),
            end: seconds - _between(r, 0, 3),
            phraseBars: _pick(r, [4, 8, 16]),
            withPhrases: r.nextBool(),
          ),
    harmony: r.nextBool()
        ? null
        : harmonyOf(r.nextInt(12), confidence: _between(r, 0.3, 1)),
    vocals: r.nextBool()
        ? null
        : vocalsOf(seconds + 1, [
            (_between(r, 0, seconds), _between(r, 0, seconds)),
          ], confidence: _between(r, 0.3, 1)),
  );
}

FusionIntelligence _intelligence(math.Random r) => FusionIntelligence(
  phraseAlignment: r.nextInt(4) > 0,
  harmonicGuard: r.nextBool(),
  energyGuard: r.nextBool(),
  vocalGuard: r.nextBool(),
);

/// DP9 item 1 (review of v1): content Fusion drops is only audio already
/// below body − audibleDb, at the very end of the outgoing song.
void _expectDropInaudible(TransitionPairFacts pair, TransitionPlan plan) {
  if (plan.droppedContent == Duration.zero) return;
  final analysis = pair.current.analysis!;
  final profile = EnergyProfile(analysis.energyDbfs!);
  final threshold = profile.bodyDbfs - _parameters.audibleDb;
  final last = analysis.lastSound!;
  expect(plan.outgoingExit + plan.droppedContent, last);
  final from = (plan.outgoingExit.inMilliseconds + 99) ~/ 100;
  for (var i = from; i * 100 < last.inMilliseconds; i++) {
    expect(
      profile.levelAt(Duration(milliseconds: i * 100)),
      lessThanOrEqualTo(threshold + 1e-9),
      reason: 'audible content dropped at ${i * 100} ms: $plan',
    );
  }
}

void _expectProtections(TransitionPairFacts pair, TransitionPlan plan) {
  final protection = PairProtectionClassifier.classify(
    pair,
    unknownIsProtected: true,
  );
  if (protection != PairProtection.none || pair.sameEntry) {
    expect(plan.overlaps, isFalse);
    expect(plan.droppedContent, Duration.zero);
    return;
  }
  final out = FusionOutgoingSide.of(
    pair.current,
    windowEnd: plan.outgoingExit + plan.droppedContent,
    policy: _policy,
    parameters: _parameters,
  );
  if (out.hardEnding || out.hiddenTrack) {
    expect(plan.overlaps, isFalse, reason: 'ending not preserved: $plan');
  }
}

void main() {
  test('v1 audit: drops are inaudible tails within the ceiling; hard '
      'endings, hidden tracks and protected pairs are never overlapped', () {
    final random = math.Random(20261216);
    var drops = 0;
    for (var i = 0; i < _iterations; i++) {
      final pair = TransitionPairFacts(
        current: _track(random, 'a'),
        next: _track(random, 'b'),
        consecutiveInAlbum: random.nextInt(3) == 0,
      );
      final personality = _pick(random, FusionPersonality.values);
      final plan = _v1.plan(pair, FusionSettings(personality: personality));
      expect(
        plan.droppedContent,
        lessThanOrEqualTo(
          fusionDropCeiling(personality, pair.current.duration),
        ),
      );
      _expectDropInaudible(pair, plan);
      _expectProtections(pair, plan);
      if (plan.droppedContent > Duration.zero) drops++;
    }
    expect(drops, greaterThan(5));
  });

  test('intelligence never lengthens, never drops more, never touches '
      'non-blend plans, keeps every ceiling and passes the engine guard', () {
    final random = math.Random(9);
    final counts = <FusionChoice, int>{};
    var shortened = 0;
    for (var i = 0; i < _iterations; i++) {
      final bpm = _between(random, 70, 170);
      final pair = i.isEven
          ? TransitionPairFacts(
              current: _track(random, 'a'),
              next: _track(random, 'b'),
              consecutiveInAlbum: random.nextInt(4) == 0,
              sameEntry: random.nextInt(30) == 0,
            )
          : TransitionPairFacts(
              current: _blendProne(random, 'a', bpm),
              next: _blendProne(
                random,
                'b',
                bpm * _pick(random, [1.0, 1.0005, 1.01, 1.03]),
              ),
            );
      final personality = _pick(random, FusionPersonality.values);
      final settings = FusionSettings(personality: personality);
      final planner = FusionPlanner(intelligence: _intelligence(random));
      final v1 = _v1.decide(pair, settings);
      final d = planner.decide(pair, settings);
      final plan = d.plan;
      final context = 'iteration $i: v1 ${v1.plan} → $plan';
      counts[d.choice] = (counts[d.choice] ?? 0) + 1;

      // Ceilings (§7.2), as for v1.
      final ceiling = fusionDropCeiling(personality, pair.current.duration);
      expect(plan.droppedContent, lessThanOrEqualTo(ceiling), reason: context);
      if (personality == FusionPersonality.subtle ||
          !_policy.mayTrim(pair.current)) {
        expect(plan.droppedContent, Duration.zero, reason: context);
      }
      // Only ever safer than v1.
      expect(plan.overlap, lessThanOrEqualTo(v1.plan.overlap), reason: context);
      expect(
        plan.droppedContent,
        lessThanOrEqualTo(v1.plan.droppedContent),
        reason: context,
      );
      if (v1.choice != FusionChoice.blend) {
        expect(plan, v1.plan, reason: context);
      }
      if (plan.kind == TransitionKind.blend) {
        expect(v1.plan.kind, TransitionKind.blend, reason: context);
      }
      if (plan.overlap < v1.plan.overlap) shortened++;
      _expectDropInaudible(pair, plan);
      _expectProtections(pair, plan);
      expect(
        TransitionPlanGuard.rejection(
          plan,
          settings: PlaybackTransitionSettings(
            fusionEnabled: true,
            fusionPersonality: personality,
          ),
          outgoingDuration: pair.current.duration,
          incomingDuration: pair.next.duration,
        ),
        isNull,
        reason: context,
      );
      // Deterministic.
      expect(planner.plan(pair, settings), plan);
    }
    if (const bool.fromEnvironment('F6_REPORT')) {
      // ignore: avoid_print
      print('DP9 property: choices $counts; shortened vs v1: $shortened');
    }
    // The random facts do exercise every path.
    expect(
      counts[FusionChoice.alignedBlend] ?? 0,
      greaterThan(5),
      reason: "$counts $shortened",
    );
    expect(counts[FusionChoice.blend] ?? 0, greaterThan(5));
    expect(shortened, greaterThan(10));
  });
}
