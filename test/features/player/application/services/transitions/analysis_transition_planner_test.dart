import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/player/application/services/transitions/analysis_transition_planner.dart';
import 'package:sonus_next/features/player/application/services/transitions/transition_facts_resolver.dart';
import 'package:sonus_next/features/player/domain/transitions/playback_transition_planner.dart';
import 'package:sonus_next/features/player/domain/transitions/playback_transition_settings.dart';
import 'package:sonus_next/features/player/domain/transitions/transition_facts.dart';
import 'package:sonus_next/features/player/domain/transitions/transition_plan.dart';

import '../../../domain/transitions/transition_test_support.dart';

/// Answers from fixed facts and records what it was asked.
class _Facts implements TransitionFactsResolver {
  _Facts(this.tracks);

  final Map<String, TrackTransitionFacts> tracks;
  final List<bool> sameEntryAsked = [];
  final List<String> pathsAsked = [];

  @override
  Future<TrackTransitionFacts?> resolveTrack(TransitionTrackRef ref) async {
    pathsAsked.add(ref.filePath);
    return tracks[ref.songId];
  }

  @override
  Future<TransitionPairFacts?> resolvePair(
    TransitionTrackRef current,
    TransitionTrackRef next, {
    bool sameEntry = false,
  }) async {
    sameEntryAsked.add(sameEntry);
    final a = tracks[current.songId];
    final b = tracks[next.songId];
    if (a == null || b == null) return null;
    return TransitionPairFacts(current: a, next: b, sameEntry: sameEntry);
  }

  @override
  void invalidate() {}
}

const _a = TransitionSong(songId: 'a', source: '/music/a.mp3', entry: 1);
const _b = TransitionSong(songId: 'b', source: '/music/b.mp3', entry: 2);

Future<TransitionPlan?> _plan(
  AnalysisTransitionPlanner planner,
  PlaybackTransitionSettings settings, {
  TransitionSong outgoing = _a,
  TransitionSong incoming = _b,
}) => planner.planFor(
  outgoing: outgoing,
  outgoingWindow: const PlaybackWindow.full(),
  incoming: incoming,
  incomingWindow: const PlaybackWindow.full(),
  settings: settings,
);

void main() {
  late _Facts facts;
  late AnalysisTransitionPlanner planner;

  setUp(() {
    facts = _Facts({
      'a': trackOf('a', longFadeOut()),
      'b': trackOf('b', softIntro()),
    });
    planner = AnalysisTransitionPlanner(facts: facts);
  });

  test('with every setting off it asks nothing and plans nothing', () async {
    expect(await _plan(planner, PlaybackTransitionSettings.off), isNull);
    expect(
      await planner.windowFor(_a, PlaybackTransitionSettings.off),
      const PlaybackWindow.full(),
    );
    expect(facts.sameEntryAsked, isEmpty);
    expect(facts.pathsAsked, isEmpty);
  });

  test('crossfade plans come from the crossfade planner and pass the '
      'engine guard', () async {
    const settings = PlaybackTransitionSettings(crossfadeEnabled: true);
    final plan = await _plan(planner, settings);
    expect(plan, isNotNull);
    expect(plan!.origin, TransitionOrigin.crossfade);
    expect(plan.droppedContent, Duration.zero);
    expect(
      TransitionPlanGuard.rejection(
        plan,
        settings: settings,
        outgoingDuration: facts.tracks['a']!.duration,
        incomingDuration: facts.tracks['b']!.duration,
      ),
      isNull,
    );
  });

  test(
    'Fusion plans respect the personality ceiling and pass the guard',
    () async {
      for (final personality in FusionPersonality.values) {
        final settings = PlaybackTransitionSettings(
          fusionEnabled: true,
          fusionPersonality: personality,
        );
        final plan = await _plan(planner, settings);
        expect(plan, isNotNull, reason: personality.name);
        expect(plan!.origin, TransitionOrigin.fusion);
        expect(
          plan.droppedContent,
          lessThanOrEqualTo(
            fusionDropCeiling(personality, facts.tracks['a']!.duration),
          ),
        );
        expect(
          TransitionPlanGuard.rejection(
            plan,
            settings: settings,
            outgoingDuration: facts.tracks['a']!.duration,
            incomingDuration: facts.tracks['b']!.duration,
          ),
          isNull,
          reason: personality.name,
        );
      }
    },
  );

  test('an unknown song means no plan (gapless) and a full window', () async {
    const unknown = TransitionSong(songId: 'x', source: '/music/x.mp3');
    const settings = PlaybackTransitionSettings(
      fusionEnabled: true,
      skipSilence: true,
    );
    expect(await _plan(planner, settings, incoming: unknown), isNull);
    expect(
      await planner.windowFor(unknown, settings),
      const PlaybackWindow.full(),
    );
  });

  test('a song without a known file is never resolved', () async {
    const noSource = TransitionSong(songId: 'a');
    const settings = PlaybackTransitionSettings(
      crossfadeEnabled: true,
      skipSilence: true,
    );
    expect(await _plan(planner, settings, outgoing: noSource), isNull);
    expect(
      await planner.windowFor(noSource, settings),
      const PlaybackWindow.full(),
    );
    expect(facts.pathsAsked, isEmpty);
    expect(facts.sameEntryAsked, isEmpty);
  });

  test('skip silence trims a trailing silence under S-A6', () async {
    facts.tracks['t'] = trackOf('t', trailingSilence());
    final window = await planner.windowFor(
      const TransitionSong(songId: 't', source: '/music/t.mp3'),
      const PlaybackTransitionSettings(skipSilence: true),
    );
    expect(window.reason, PlaybackWindowReason.trimmed);
    expect(window.end, isNotNull);
    expect(facts.pathsAsked, ['/music/t.mp3']);
  });

  test('one entry repeating is passed on as the same entry', () async {
    await _plan(
      planner,
      const PlaybackTransitionSettings(crossfadeEnabled: true),
      incoming: const TransitionSong(
        songId: 'a',
        source: '/music/a.mp3',
        entry: 1,
      ),
    );
    await _plan(
      planner,
      const PlaybackTransitionSettings(crossfadeEnabled: true),
    );
    expect(facts.sameEntryAsked, [true, false]);
  });
}
