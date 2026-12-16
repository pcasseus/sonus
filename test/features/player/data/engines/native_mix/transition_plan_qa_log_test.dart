// Sonus 1.7 device QA (2026-12-16): a Fusion pair that gets no plan (the
// planner declined to overlap, returned nothing, or the engine's guard
// rejected its plan) must still leave a `SONUS_TRANSITION_PLAN` line with
// the reason, so a declined transition is never silent in the log. Before
// this, Fusion's gapless plan for a hard ending printed nothing at all.

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:sonus_next/features/player/data/engines/native_mix/native_mix_audio_player.dart';
import 'package:sonus_next/features/player/domain/models/audio_effects.dart';
import 'package:sonus_next/features/player/domain/transitions/playback_transition_planner.dart';
import 'package:sonus_next/features/player/domain/transitions/playback_transition_settings.dart';
import 'package:sonus_next/features/player/domain/transitions/transition_plan.dart';

import 'simulated_mix_deck_platform.dart';

/// Answers every pair with [answer] (or throws when [fails]).
class _Planner implements PlaybackTransitionPlanner {
  TransitionPlan? answer;
  bool fails = false;

  @override
  Future<PlaybackWindow> windowFor(
    TransitionSong song,
    PlaybackTransitionSettings settings,
  ) async => const PlaybackWindow.full();

  @override
  Future<TransitionPlan?> planFor({
    required TransitionSong outgoing,
    required PlaybackWindow outgoingWindow,
    required TransitionSong incoming,
    required PlaybackWindow incomingWindow,
    required PlaybackTransitionSettings settings,
  }) async {
    if (fails) throw StateError('planner fault');
    return answer;
  }
}

const _end = Duration(seconds: 180);

TransitionPlan _plan(TransitionKind kind, Duration overlap) => TransitionPlan(
  kind: kind,
  origin: TransitionOrigin.fusion,
  outgoingFadeStart: _end - overlap,
  outgoingExit: _end,
  incomingEntry: Duration.zero,
  crossoverOffset: overlap ~/ 2,
);

void main() {
  late SimulatedMixDeckPlatform deck;
  late NativeMixAudioPlayer player;
  late _Planner planner;
  late List<String> lines;
  late DebugPrintCallback original;

  setUp(() async {
    lines = [];
    original = debugPrint;
    debugPrint = (String? message, {int? wrapWidth}) {
      if (message != null && message.startsWith('SONUS_TRANSITION_PLAN')) {
        lines.add(message);
      }
    };
    deck = SimulatedMixDeckPlatform();
    player = NativeMixAudioPlayer(platform: deck)
      ..attachTransitionPlanner(planner = _Planner());
    await player.setTransitionSettings(
      const PlaybackTransitionSettings(fusionEnabled: true),
    );
  });
  tearDown(() async {
    await player.dispose();
    debugPrint = original;
  });

  Future<void> load(List<String> ids) => player
      .setAudioSources(
        [for (final id in ids) AudioSource.file('/music/$id.mp3', tag: id)],
        initialIndex: 0,
        initialPosition: Duration.zero,
      )
      .then((_) => pumpEventQueue());

  test('Fusion declining to overlap (gapless) is logged with why', () async {
    planner.answer = _plan(TransitionKind.gapless, Duration.zero);
    await load(['a', 'b']);
    expect(lines, [
      'SONUS_TRANSITION_PLAN kind=none origin=fusion '
          'reason=notOverlapping:gapless',
    ]);
    expect(deck.plan, isNull);
  });

  test('a null plan from the planner is logged', () async {
    await load(['a', 'b']);
    expect(lines, [
      'SONUS_TRANSITION_PLAN kind=none origin=fusion reason=planner=null',
    ]);
  });

  test('a planner fault is logged', () async {
    planner.fails = true;
    await load(['a', 'b']);
    expect(lines, [
      'SONUS_TRANSITION_PLAN kind=none origin=fusion reason=planner=threw',
    ]);
  });

  test('a plan the engine guard rejects is logged with the rule', () async {
    // 70 s of overlap is above a third of a 180 s song (R-13).
    planner.answer = _plan(TransitionKind.blend, const Duration(seconds: 70));
    player.attachQueueDurations((_) => _end);
    await load(['a', 'b']);
    expect(lines, [
      'SONUS_TRANSITION_PLAN kind=none origin=fusion '
          'reason=guardRejected:overlap_above_a_third',
    ]);
    expect(deck.plan, isNull);
  });

  test('declined after an advance too, once per item', () async {
    planner.answer = _plan(TransitionKind.fade, const Duration(seconds: 3));
    await load(['a', 'b', 'c']);
    expect(lines.single, startsWith('SONUS_TRANSITION_PLAN kind=fade'));
    planner.answer = _plan(TransitionKind.gapless, Duration.zero);
    deck.finishCurrent();
    await pumpEventQueue();
    expect(lines, hasLength(2));
    expect(
      lines.last,
      'SONUS_TRANSITION_PLAN kind=none origin=fusion '
      'reason=notOverlapping:gapless',
    );
    // Re-planning the same pair (a gain arriving) does not repeat it.
    await player.setLoudnessMode(LoudnessMode.track);
    await pumpEventQueue();
    expect(lines, hasLength(2));
  });

  test('a played plan is logged as before, with no reason', () {
    expect(
      transitionPlanQaLine(
        _plan(TransitionKind.fade, const Duration(seconds: 3)),
        null,
        origin: TransitionOrigin.fusion,
      ),
      'SONUS_TRANSITION_PLAN kind=fade origin=fusion overlapMs=3000 '
      'crossoverMs=1500 droppedMs=0 trimTrailMs=0 trimLeadMs=0',
    );
    expect(
      transitionPlanQaLine(null, null, declined: 'planner=null', origin: null),
      isNull,
      reason: 'with no transition asked for there is nothing to say',
    );
  });
}
