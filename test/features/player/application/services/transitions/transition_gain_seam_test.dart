// Sonus 1.7 DP9: the loudness-levelling gain reaches Fusion through the
// planner seam, so its loudness and peak checks use heard levels.
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/player/application/services/transitions/analysis_transition_planner.dart';
import 'package:sonus_next/features/player/application/services/transitions/transition_facts_resolver.dart';
import 'package:sonus_next/features/player/domain/transitions/playback_transition_planner.dart';
import 'package:sonus_next/features/player/domain/transitions/playback_transition_settings.dart';
import 'package:sonus_next/features/player/domain/transitions/transition_facts.dart';
import 'package:sonus_next/features/player/domain/transitions/transition_plan.dart';

import '../../../domain/transitions/transition_test_support.dart';

/// Resolves like the real resolver: the facts carry the ref's gain.
class _Facts implements TransitionFactsResolver {
  _Facts(this.tracks);

  final Map<String, List<Segment>> tracks;
  final Map<String, double> lufs = {};
  final List<double> gainsAsked = [];

  TrackTransitionFacts? _track(TransitionTrackRef ref) {
    final segments = tracks[ref.songId];
    if (segments == null) return null;
    gainsAsked.add(ref.playbackGainDb);
    return trackOf(
      ref.songId,
      segments,
      gainDb: ref.playbackGainDb,
      analysis: analysisOf(segments, lufs: lufs[ref.songId] ?? -14),
    );
  }

  @override
  Future<TrackTransitionFacts?> resolveTrack(TransitionTrackRef ref) async =>
      _track(ref);

  @override
  Future<TransitionPairFacts?> resolvePair(
    TransitionTrackRef current,
    TransitionTrackRef next, {
    bool sameEntry = false,
  }) async {
    final a = _track(current);
    final b = _track(next);
    if (a == null || b == null) return null;
    return TransitionPairFacts(current: a, next: b, sameEntry: sameEntry);
  }

  @override
  void invalidate() {}
}

const _fusion = PlaybackTransitionSettings(fusionEnabled: true);

Future<TransitionPlan?> _plan(
  AnalysisTransitionPlanner planner,
  TransitionSong outgoing,
  TransitionSong incoming,
) => planner.planFor(
  outgoing: outgoing,
  outgoingWindow: const PlaybackWindow.full(),
  incoming: incoming,
  incomingWindow: const PlaybackWindow.full(),
  settings: _fusion,
);

void main() {
  late _Facts facts;
  late AnalysisTransitionPlanner planner;

  setUp(() {
    // A trusted fade-out tail into a song mastered 14 LU quieter: too far
    // apart to blend unless levelling brings them together.
    facts = _Facts({'a': longFadeOut(), 'b': punchyIntro()})
      ..lufs['b'] = -28;
    planner = AnalysisTransitionPlanner(facts: facts);
  });

  test('the engine gain of each song reaches the facts', () async {
    await _plan(
      planner,
      const TransitionSong(songId: 'a', source: '/a.mp3', gainDb: -3),
      const TransitionSong(songId: 'b', source: '/b.mp3', gainDb: 11),
    );
    expect(facts.gainsAsked, [-3, 11]);
  });

  test('an unknown gain (lookup pending) is planned as unlevelled', () async {
    await _plan(
      planner,
      const TransitionSong(songId: 'a', source: '/a.mp3'),
      const TransitionSong(songId: 'b', source: '/b.mp3'),
    );
    expect(facts.gainsAsked, [0, 0]);
  });

  test('levelling decides the plan: without it the loudness gap rules out '
      'a blend; with it the heard levels match and Fusion blends', () async {
    final unlevelled = await _plan(
      planner,
      const TransitionSong(songId: 'a', source: '/a.mp3', gainDb: 0),
      const TransitionSong(songId: 'b', source: '/b.mp3', gainDb: 0),
    );
    final levelled = await _plan(
      planner,
      const TransitionSong(songId: 'a', source: '/a.mp3', gainDb: 0),
      const TransitionSong(songId: 'b', source: '/b.mp3', gainDb: 14),
    );
    expect(unlevelled!.kind, isNot(TransitionKind.blend));
    expect(levelled!.kind, TransitionKind.blend);
    // The ceiling is unchanged by levelling.
    expect(
      levelled.droppedContent,
      lessThanOrEqualTo(
        fusionDropCeiling(
          FusionPersonality.balanced,
          trackOf('a', longFadeOut()).duration,
        ),
      ),
    );
  });
}
