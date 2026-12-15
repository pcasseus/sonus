// App Update 1.7 Audio Lab, F5-1/F5-2: Fusion planner v1 over synthetic
// analysis profiles. These prove the rules (kinds, bounds, guards,
// ceilings); musical quality is unverified until listening QA (F5-4).
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/player/domain/transitions/fusion_parameters.dart';
import 'package:sonus_next/features/player/domain/transitions/fusion_planner.dart';
import 'package:sonus_next/features/player/domain/transitions/fusion_sides.dart';
import 'package:sonus_next/features/player/domain/transitions/transition_facts.dart';
import 'package:sonus_next/features/player/domain/transitions/transition_plan.dart';
import 'package:sonus_next/features/player/domain/transitions/transition_protection.dart';

import 'transition_test_support.dart';

const _planner = FusionPlanner();

Duration _ms(int ms) => Duration(milliseconds: ms);

FusionDecision _decide(
  TrackTransitionFacts current,
  TrackTransitionFacts next, {
  FusionPersonality personality = FusionPersonality.balanced,
  bool consecutive = false,
  bool sameEntry = false,
  bool skipSilence = false,
}) => _planner.decide(
  TransitionPairFacts(
    current: current,
    next: next,
    consecutiveInAlbum: consecutive,
    sameEntry: sameEntry,
  ),
  FusionSettings(personality: personality, skipSilence: skipSilence),
);

/// One row of the evaluation matrix.
class _Row {
  const _Row(
    this.name,
    this.current,
    this.next, {
    required this.kind,
    required this.overlap,
    required this.exit,
    this.entry = Duration.zero,
    this.dropped = Duration.zero,
    this.personality = FusionPersonality.balanced,
    this.consecutive = false,
  });

  final String name;
  final TrackTransitionFacts Function() current;
  final TrackTransitionFacts Function() next;
  final TransitionKind kind;
  final Duration overlap;
  final Duration exit;
  final Duration entry;
  final Duration dropped;
  final FusionPersonality personality;
  final bool consecutive;
}

/// A FLAC whose last 0.2 s was not decoded (the S26 shortfall): partial,
/// untrusted, trailing silence unknown.
TrackTransitionFacts _incompleteTail(String id, List<Segment> decoded) {
  final total = _ms(
    (decoded.fold(0.0, (sum, s) => sum + s.seconds) * 1000).round(),
  );
  final declared = total + _ms(200);
  return trackOf(
    id,
    decoded,
    duration: declared,
    analysis: analysisOf(
      decoded,
      complete: false,
      trusted: false,
      flags: true,
      trailingKnown: false,
      declared: declared,
    ),
  );
}

final _quietSoft = softIntro(body: -26);

TrackTransitionFacts _quiet(
  String id,
  List<Segment> segments, {
  double gain = 0,
}) => trackOf(
  id,
  segments,
  gainDb: gain,
  analysis: analysisOf(segments, lufs: -28, truePeak: -15),
);

final _rows = <_Row>[
  _Row(
    'hard ending: preserved, trailing silence cut',
    () => trackOf('a', hardEnding()),
    () => trackOf('b', softIntro()),
    kind: TransitionKind.cut,
    overlap: Duration.zero,
    // Last sound 200.3 s + 0.5 s margin.
    exit: _ms(200800),
    entry: _ms(600),
  ),
  _Row(
    'long fade-out, Subtle: short fade at the window end, nothing dropped',
    () => trackOf('a', longFadeOut()),
    () => trackOf('b', punchyIntro()),
    personality: FusionPersonality.subtle,
    kind: TransitionKind.fade,
    overlap: const Duration(seconds: 2),
    exit: _ms(201100),
  ),
  _Row(
    'long fade-out, Balanced: 8 s blend into the tail, within 2 %',
    () => trackOf('a', longFadeOut()),
    () => trackOf('b', punchyIntro()),
    kind: TransitionKind.blend,
    overlap: const Duration(seconds: 8),
    exit: _ms(196900),
    dropped: _ms(3700),
  ),
  _Row(
    'long fade-out, Bold: 12 s blend, less dropped',
    () => trackOf('a', longFadeOut()),
    () => trackOf('b', punchyIntro()),
    personality: FusionPersonality.bold,
    kind: TransitionKind.blend,
    overlap: const Duration(seconds: 12),
    exit: _ms(199900),
    dropped: _ms(700),
  ),
  _Row(
    'trailing silence after a short decay: fade over the decay',
    () => trackOf('a', trailingSilence()),
    () => trackOf('b', softIntro()),
    kind: TransitionKind.fade,
    overlap: const Duration(seconds: 3),
    // Last sound 194.2 s + 0.5 s; 7.5 s of trusted silence not played.
    exit: _ms(194700),
    entry: _ms(600),
  ),
  _Row(
    'hidden track: never overlapped',
    () => trackOf('a', hiddenTrack()),
    () => trackOf('b', softIntro()),
    personality: FusionPersonality.bold,
    kind: TransitionKind.cut,
    overlap: Duration.zero,
    exit: _ms(254800),
    entry: _ms(600),
  ),
  _Row(
    'continuous album in order: gapless, nothing trimmed',
    () =>
        trackOf('a', trailingSilence(), continuity: AlbumContinuity.continuous),
    () => trackOf('b', softIntro(), continuity: AlbumContinuity.continuous),
    personality: FusionPersonality.bold,
    consecutive: true,
    kind: TransitionKind.gapless,
    overlap: Duration.zero,
    exit: _ms(202200),
  ),
  _Row(
    'live album in order: gapless, nothing trimmed',
    () => trackOf('a', longFadeOut(), live: true),
    () => trackOf('b', softIntro(), live: true),
    personality: FusionPersonality.bold,
    consecutive: true,
    kind: TransitionKind.gapless,
    overlap: Duration.zero,
    exit: _ms(202100),
  ),
  _Row(
    'live recording out of order: conservative 2 s fade, nothing trimmed',
    () => trackOf('a', longFadeOut(), live: true),
    () => trackOf('b', punchyIntro()),
    personality: FusionPersonality.bold,
    kind: TransitionKind.fade,
    overlap: const Duration(seconds: 2),
    exit: _ms(202100),
  ),
  _Row(
    'short outgoing track: no overlap, no trim',
    () => trackOf('a', shortTrack()),
    () => trackOf('b', punchyIntro()),
    personality: FusionPersonality.bold,
    kind: TransitionKind.gapless,
    overlap: Duration.zero,
    exit: _ms(24800),
  ),
  _Row(
    'short incoming track: no overlap',
    () => trackOf('a', longFadeOut()),
    () => trackOf('b', shortTrack()),
    personality: FusionPersonality.bold,
    kind: TransitionKind.cut,
    overlap: Duration.zero,
    exit: _ms(201100),
  ),
  _Row(
    'incomplete FLAC tail on a fade-out: conservative fade at the file end',
    () => _incompleteTail('a', [
      const Segment.silence(0.6),
      const Segment(180, -12),
      const Segment(20, -12, -70),
    ]),
    () => trackOf('b', punchyIntro()),
    personality: FusionPersonality.bold,
    kind: TransitionKind.fade,
    overlap: const Duration(seconds: 4),
    exit: _ms(200800),
  ),
  _Row(
    'incomplete FLAC tail still loud: gapless at the file end',
    () => _incompleteTail('a', [
      const Segment.silence(0.6),
      const Segment(200, -12),
    ]),
    () => trackOf('b', punchyIntro()),
    personality: FusionPersonality.bold,
    kind: TransitionKind.gapless,
    overlap: Duration.zero,
    exit: _ms(200800),
  ),
  _Row(
    'missing outgoing analysis: gapless, nothing trimmed',
    () => trackOf('a', longFadeOut(), withAnalysis: false),
    () => trackOf('b', softIntro()),
    personality: FusionPersonality.bold,
    kind: TransitionKind.cut,
    overlap: Duration.zero,
    exit: _ms(202100),
    // The incoming song's own trusted silence is still left out.
    entry: _ms(600),
  ),
  _Row(
    'missing incoming analysis: at most a fade, entry at 0',
    () => trackOf('a', longFadeOut()),
    () => trackOf('b', softIntro(), withAnalysis: false),
    personality: FusionPersonality.bold,
    kind: TransitionKind.fade,
    overlap: const Duration(seconds: 4),
    exit: _ms(201100),
  ),
  _Row(
    'loud into quiet: loudness too far apart for a blend',
    () => trackOf('a', longFadeOut()),
    () => _quiet('b', _quietSoft),
    kind: TransitionKind.fade,
    overlap: const Duration(seconds: 3),
    exit: _ms(201100),
    entry: _ms(600),
  ),
  _Row(
    'quiet into loud: loudness too far apart for a blend',
    () => _quiet('a', longFadeOut(body: -26)),
    () => trackOf('b', punchyIntro()),
    kind: TransitionKind.fade,
    overlap: const Duration(seconds: 3),
    exit: _ms(201100),
  ),
  _Row(
    'quiet into loud with loudness levelling: a blend',
    () => _quiet('a', longFadeOut(body: -26), gain: 14),
    () => trackOf('b', punchyIntro()),
    kind: TransitionKind.blend,
    overlap: const Duration(seconds: 8),
    // Its tail falls 44 dB below its body, not 58: less to drop.
    exit: _ms(200200),
    dropped: _ms(400),
  ),
];

void main() {
  group('evaluation matrix', () {
    for (final row in _rows) {
      test(row.name, () {
        final current = row.current();
        final decision = _decide(
          current,
          row.next(),
          personality: row.personality,
          consecutive: row.consecutive,
        );
        final plan = decision.plan;
        expect(plan.kind, row.kind, reason: '$plan');
        expect(plan.origin, TransitionOrigin.fusion);
        expect(plan.overlap, row.overlap, reason: '$plan');
        expect(plan.outgoingExit, row.exit, reason: '$plan');
        expect(plan.incomingEntry, row.entry, reason: '$plan');
        expect(plan.droppedContent, row.dropped, reason: '$plan');
        expect(
          plan.droppedContent,
          lessThanOrEqualTo(
            fusionDropCeiling(row.personality, current.duration),
          ),
        );
        // C: the midpoint of an equal-power overlap; zero without one.
        expect(plan.crossoverOffset, row.overlap ~/ 2);
      });
    }
  });

  group('guards and records', () {
    test('Fusion leaves out trusted silence with "Skip silence" off', () {
      final plan = _decide(
        trackOf('a', trailingSilence()),
        trackOf('b', softIntro()),
        skipSilence: false,
      ).plan;
      expect(plan.trimmedTrailing, _ms(202200 - 194700));
      expect(plan.trimmedLeading, _ms(600));
    });

    test('a blend that exits early records the silence it did not play', () {
      final plan = _decide(
        trackOf('a', longFadeOut()),
        trackOf('b', punchyIntro()),
      ).plan;
      // Exit 196.9 s, last sound 200.6 s, file 202.1 s.
      expect(plan.droppedContent, _ms(3700));
      expect(plan.trimmedTrailing, _ms(1500));
    });

    test('Repeat One: no self-transition, the user switch decides trims', () {
      final song = trackOf('a', trailingSilence());
      final off = _decide(song, song, sameEntry: true).plan;
      expect(off.kind, TransitionKind.gapless);
      expect(off.overlaps, isFalse);
      expect(off.outgoingExit, _ms(202200));
      final on = _decide(song, song, sameEntry: true, skipSilence: true).plan;
      expect(on.kind, TransitionKind.cut);
      expect(on.overlaps, isFalse);
    });

    test('"Keep silence" on the outgoing song: no trim and no drop', () {
      final decision = _decide(
        trackOf('a', longFadeOut(), keepSilence: true),
        trackOf('b', punchyIntro()),
        personality: FusionPersonality.bold,
      );
      expect(decision.plan.droppedContent, Duration.zero);
      expect(decision.plan.trimmedTrailing, Duration.zero);
      expect(decision.plan.outgoingExit, _ms(202100));
      expect(
        decision.candidates
            .where((c) => c.plan.kind == TransitionKind.blend)
            .every(
              (c) => c.plan.droppedContent == Duration.zero || !c.accepted,
            ),
        isTrue,
      );
    });

    test('an Audio Edit ending at full level is preserved', () {
      final plan = _decide(
        trackOf(
          'a',
          longFadeOut(),
          edit: const PlaybackBounds(
            start: Duration.zero,
            end: Duration(seconds: 150),
          ),
        ),
        trackOf('b', punchyIntro()),
        personality: FusionPersonality.bold,
      ).plan;
      expect(plan.overlaps, isFalse);
      expect(plan.outgoingExit, const Duration(seconds: 150));
      expect(plan.droppedContent, Duration.zero);
    });

    test('an unknown album boundary in order is protected (gapless)', () {
      final decision = _decide(
        trackOf('a', longFadeOut(), continuity: AlbumContinuity.unknown),
        trackOf('b', softIntro(), withAnalysis: false),
        consecutive: true,
      );
      expect(decision.choice, FusionChoice.protectedPair);
      expect(decision.protection, PairProtection.unknownContinuity);
      expect(decision.plan.kind, TransitionKind.gapless);
    });

    test('Subtle never blends and never drops', () {
      final decision = _decide(
        trackOf('a', longFadeOut()),
        trackOf('b', punchyIntro()),
        personality: FusionPersonality.subtle,
      );
      expect(
        decision.candidates.map((c) => c.plan.kind),
        isNot(contains(TransitionKind.blend)),
      );
      expect(decision.plan.droppedContent, Duration.zero);
    });

    test('conservative candidates are always generated', () {
      final decision = _decide(
        trackOf('a', longFadeOut()),
        trackOf('b', punchyIntro()),
      );
      final kinds = decision.candidates.map((c) => c.plan.kind).toList();
      expect(kinds.first, TransitionKind.cut);
      expect(kinds, contains(TransitionKind.fade));
      expect(decision.outgoingConfidence, AnalysisConfidence.trusted);
    });

    test('the same inputs always give the same plan', () {
      TransitionPlan run() => _decide(
        trackOf('a', longFadeOut()),
        trackOf('b', punchyIntro()),
        personality: FusionPersonality.bold,
      ).plan;
      expect(run(), run());
    });

    test('the incoming song never starts after its first sound', () {
      final next = trackOf('b', [
        const Segment.silence(3),
        const Segment(180, -12),
        const Segment.silence(2),
      ]);
      final plan = _decide(trackOf('a', longFadeOut()), next).plan;
      expect(plan.incomingEntry, _ms(2800));
      expect(plan.incomingEntry, lessThanOrEqualTo(next.analysis!.firstSound!));
    });
  });
}
