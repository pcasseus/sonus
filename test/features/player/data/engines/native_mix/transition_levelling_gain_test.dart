// Sonus 1.7 DP9: the native player tells the transition planner the
// levelling gain it applies to each song, and re-plans when a gain it did
// not know yet arrives or the levelling mode changes.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:sonus_next/features/player/data/engines/native_mix/native_mix_audio_player.dart';
import 'package:sonus_next/features/player/domain/models/audio_effects.dart';
import 'package:sonus_next/features/player/domain/services/playback_loudness_source.dart';
import 'package:sonus_next/features/player/domain/transitions/playback_transition_planner.dart';
import 'package:sonus_next/features/player/domain/transitions/playback_transition_settings.dart';
import 'package:sonus_next/features/player/domain/transitions/transition_plan.dart';

import 'simulated_mix_deck_platform.dart';

/// Records the gains it was asked with; plans nothing.
class _Planner implements PlaybackTransitionPlanner {
  final asked = <(double?, double?)>[];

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
    asked.add((outgoing.gainDb, incoming.gainDb));
    return null;
  }
}

class _Loudness implements PlaybackLoudnessSource {
  _Loudness(this.tracks);

  final Map<String, double> tracks;

  @override
  Future<MeasuredLoudness?> trackLoudness(String songId) async {
    final lufs = tracks[songId];
    return lufs == null ? null : MeasuredLoudness(integratedLufs: lufs);
  }

  @override
  Future<List<MeasuredLoudness>> albumLoudness(String songId) async =>
      const [];
}

void main() {
  late SimulatedMixDeckPlatform deck;
  late NativeMixAudioPlayer player;
  late _Planner planner;

  setUp(() async {
    deck = SimulatedMixDeckPlatform();
    player = NativeMixAudioPlayer(platform: deck)
      ..attachLoudnessSource(_Loudness({'a': -8, 'b': -20}))
      ..attachTransitionPlanner(planner = _Planner());
    await player.setTransitionSettings(
      const PlaybackTransitionSettings(fusionEnabled: true),
    );
  });
  tearDown(() => player.dispose());

  Future<void> load() => player
      .setAudioSources(
        [
          for (final id in ['a', 'b'])
            AudioSource.file('/music/$id.mp3', tag: id),
        ],
        initialIndex: 0,
        initialPosition: Duration.zero,
      )
      .then((_) => pumpEventQueue());

  test('levelling off: the planner is told both songs play at 0 dB', () async {
    await load();
    expect(planner.asked, isNotEmpty);
    expect(planner.asked.last, (0.0, 0.0));
  });

  test('track levelling: once the gains are known the planner is asked '
      'again with them', () async {
    await player.setLoudnessMode(LoudnessMode.track);
    await load();
    await pumpEventQueue();
    expect(planner.asked.last, (-6.0, 6.0));
  });

  test('switching levelling on re-plans with the new gains', () async {
    await load();
    planner.asked.clear();
    await player.setLoudnessMode(LoudnessMode.track);
    await pumpEventQueue();
    expect(planner.asked, isNotEmpty);
    expect(planner.asked.last, (-6.0, 6.0));
  });
}
