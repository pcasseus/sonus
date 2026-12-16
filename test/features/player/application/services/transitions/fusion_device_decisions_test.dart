// Sonus 1.7 device QA, 2026-12-16 (Fusion Balanced, QA intelligence on, an
// album played in order with 7 of its 17 tracks analysed): every pair got
// a 3 s fade with no silence left out, and one pair (an abrupt ending) got
// no plan at all. Both are the approved policy (implementation plan §20.5
// and §20.6 item 2); these tests pin them with facts shaped like the
// device's, and pin the QA line that now explains each decision.
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/player/application/services/transitions/analysis_transition_planner.dart';
import 'package:sonus_next/features/player/domain/transitions/fusion_intelligence.dart';
import 'package:sonus_next/features/player/domain/transitions/fusion_parameters.dart';
import 'package:sonus_next/features/player/domain/transitions/fusion_planner.dart';
import 'package:sonus_next/features/player/domain/transitions/transition_facts.dart';
import 'package:sonus_next/features/player/domain/transitions/transition_plan.dart';

import '../../../domain/transitions/transition_test_support.dart';

/// Device-like: about 1 s of leading silence, a body near -15 dBFS, a
/// natural 3 s decay, then 2.5 s of trailing silence (like most of the
/// album's tracks).
List<Segment> _decaying() => const [
  Segment.silence(1),
  Segment(140, -15),
  Segment(3, -15, -70),
  Segment.silence(2.5),
];

/// Device-like abrupt ending: full level until 0.4 s before the last
/// sound, then 2.4 s of silence (the pair that got no plan).
List<Segment> _abrupt() => const [
  Segment.silence(1),
  Segment(115, -16),
  Segment(0.4, -16, -90),
  Segment.silence(2.4),
];

TransitionPairFacts _pair(
  List<Segment> outgoing,
  List<Segment> incoming,
  AlbumContinuity continuity,
) => TransitionPairFacts(
  current: trackOf('out', outgoing, continuity: continuity, edition: 'e'),
  next: trackOf('in', _decaying(), continuity: continuity, edition: 'e'),
  consecutiveInAlbum: true,
);

const _planner = FusionPlanner(intelligence: FusionIntelligence.experimental());

const _balanced = FusionSettings(personality: FusionPersonality.balanced);

String _line(FusionDecision decision, String silence) =>
    AnalysisTransitionPlanner.fusionDecisionQaLine(
      decision,
      outgoingSilence: silence,
      incomingSilence: silence,
    );

void main() {
  test('album continuity unknown: the windows stay whole, so nothing is '
      'trimmed and no content may be dropped (§20.6 item 2)', () {
    final decision = _planner.decide(
      _pair(_decaying(), _decaying(), AlbumContinuity.unknown),
      _balanced,
    );
    expect(decision.protection.name, 'none');
    expect(decision.plan.overlaps, isTrue);
    expect(decision.plan.trimmedTrailing, Duration.zero);
    expect(decision.plan.trimmedLeading, Duration.zero);
    expect(decision.plan.droppedContent, Duration.zero);
    expect(
      _line(decision, 'unknownAlbumContinuity'),
      contains('silence=unknownAlbumContinuity/unknownAlbumContinuity'),
    );
  });

  test('once the album is known not to be continuous, the same pair '
      'leaves out its trusted silence', () {
    final decision = _planner.decide(
      _pair(_decaying(), _decaying(), AlbumContinuity.notContinuous),
      _balanced,
    );
    expect(decision.plan.overlaps, isTrue);
    expect(decision.plan.trimmedTrailing, greaterThan(Duration.zero));
    expect(decision.plan.trimmedLeading, greaterThan(Duration.zero));
  });

  test('an abrupt ending is preserved: Fusion plays the pair gapless '
      '(§20.5 hard-ending guard), and the QA line says why', () {
    for (final continuity in AlbumContinuity.values.where(
      (c) => c != AlbumContinuity.continuous,
    )) {
      final decision = _planner.decide(
        _pair(_abrupt(), _decaying(), continuity),
        _balanced,
      );
      expect(decision.choice, FusionChoice.conservative, reason: '$continuity');
      expect(decision.plan.overlaps, isFalse);
      expect(
        decision.candidates
            .where((c) => c.plan.overlaps)
            .map((c) => c.rejection),
        everyElement(FusionRejection.hardEnding),
      );
    }
    final decision = _planner.decide(
      _pair(_abrupt(), _decaying(), AlbumContinuity.unknown),
      _balanced,
    );
    expect(
      _line(decision, 'unknownAlbumContinuity'),
      'SONUS_TRANSITION_DECISION origin=fusion choice=conservative '
      'kind=gapless overlapMs=0 protection=none '
      'confidence=trusted/trusted '
      'silence=unknownAlbumContinuity/unknownAlbumContinuity '
      'candidates=fade3000:hardEnding,blend6000:hardEnding,'
      'blend8000:hardEnding',
    );
  });

  test('a planner that gives no plan says why', () {
    expect(
      AnalysisTransitionPlanner.nullDecisionQaLine(
        TransitionOrigin.fusion,
        'noFacts',
      ),
      'SONUS_TRANSITION_DECISION origin=fusion planner=null:noFacts',
    );
  });
}
