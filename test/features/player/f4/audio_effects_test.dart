// App Update 1.7 Audio Lab, F4-4 and F4-5: loudness normalisation, EQ
// presets, their preferences and how they reach the native engine.
import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:sonus_next/features/player/application/controllers/playback_coordinator.dart';
import 'package:sonus_next/features/player/application/controllers/playback_preferences_controller.dart';
import 'package:sonus_next/features/player/data/engines/native_mix/native_mix_audio_player.dart';
import 'package:sonus_next/features/player/data/services/playback_preferences_store.dart';
import 'package:sonus_next/features/player/domain/models/audio_effects.dart';
import 'package:sonus_next/features/player/domain/models/playback_preferences.dart';
import 'package:sonus_next/features/player/domain/models/playback_repeat_mode.dart';
import 'package:sonus_next/features/player/domain/models/playback_state.dart';
import 'package:sonus_next/features/player/domain/services/playback_audio_effects.dart';
import 'package:sonus_next/features/player/domain/services/playback_engine.dart';
import 'package:sonus_next/features/player/domain/services/playback_loudness_source.dart';

import '../data/engines/native_mix/simulated_mix_deck_platform.dart';

MeasuredLoudness _m(double lufs, [double? peak]) =>
    MeasuredLoudness(integratedLufs: lufs, truePeakDbtp: peak);

void main() {
  group('loudness rules', () {
    test('track gain brings a song to -14 LUFS', () {
      expect(LoudnessNormalisation.trackGainDb(_m(-8, -0.1)), -6);
      expect(LoudnessNormalisation.trackGainDb(_m(-14)), 0);
    });

    test('a boost never pushes the true peak past -1 dBTP', () {
      // Needs +6 dB, but the peak at -4 dBTP leaves only 3 dB.
      expect(LoudnessNormalisation.trackGainDb(_m(-20, -4)), 3);
      // A song already peaking at the ceiling is not boosted at all.
      expect(LoudnessNormalisation.trackGainDb(_m(-20, 0.5)), 0);
    });

    test('gains are bounded and silence is not levelled', () {
      expect(LoudnessNormalisation.trackGainDb(_m(-40)), 6);
      expect(LoudnessNormalisation.trackGainDb(_m(10)), -15);
      expect(LoudnessNormalisation.trackGainDb(_m(-90)), isNull);
      expect(LoudnessNormalisation.trackGainDb(null), isNull);
    });

    test('album gain combines songs by energy and keeps their differences', () {
      // -10 and -20 LUFS: the energy mean is about -12.6 LUFS.
      final gain = LoudnessNormalisation.albumGainDb([_m(-10), _m(-20)])!;
      expect(gain, closeTo(-1.4, 0.05));
      expect(LoudnessNormalisation.albumGainDb([_m(-14), _m(-14)]), 0);
      expect(LoudnessNormalisation.albumGainDb(const []), isNull);
    });

    test('the loudest true peak of the album limits its boost', () {
      expect(LoudnessNormalisation.albumGainDb([_m(-20, -6), _m(-20, -2)]), 1);
    });
  });

  group('EQ presets', () {
    test('flat is identity and presets stay within the mixer limits', () {
      expect(EqPreset.flat.isFlat, isTrue);
      for (final preset in EqPreset.values) {
        for (final db in [preset.lowDb, preset.midDb, preset.highDb]) {
          expect(db.abs(), lessThanOrEqualTo(6), reason: preset.name);
        }
      }
    });

    test('every preset and mode has a permanent key', () {
      expect(AudioEffectKeys.eq.keys, unorderedEquals(EqPreset.values));
      expect(
        AudioEffectKeys.loudness.keys,
        unorderedEquals(LoudnessMode.values),
      );
      expect(
        AudioEffectKeys.eq.values.toSet(),
        hasLength(EqPreset.values.length),
      );
    });
  });

  group('preferences', () {
    test('a file written before 1.7 reads the new fields as defaults, '
        'without issues', () {
      final issues = <String>[];
      final read = PlaybackPreferences.fromJson({
        'version': 1,
        'rememberShuffleAndRepeat': true,
        'shuffleEnabled': true,
        'repeatMode': 'all',
      }, issues);
      expect(issues, isEmpty);
      expect(read.loudnessMode, LoudnessMode.off);
      expect(read.eqPreset, EqPreset.flat);
      expect(read.repeatMode, PlaybackRepeatMode.all);
    });

    test('the new fields round-trip; unknown values fall back', () {
      const prefs = PlaybackPreferences(
        loudnessMode: LoudnessMode.album,
        eqPreset: EqPreset.vocal,
      );
      final issues = <String>[];
      expect(PlaybackPreferences.fromJson(prefs.toJson(), issues), prefs);
      expect(issues, isEmpty);
      expect(PlaybackPreferences.version, 1);

      final bad = PlaybackPreferences.fromJson({
        ...prefs.toJson(),
        'loudnessMode': 'loud',
        'eqPreset': 7,
      }, issues);
      expect(issues, ['loudnessMode', 'eqPreset']);
      expect(bad.loudnessMode, LoudnessMode.off);
      expect(bad.eqPreset, EqPreset.flat);
    });
  });

  group('controller', () {
    late Map<String, String> storage;
    late _Effects effects;
    late _Engine engine;

    PlaybackPreferencesController build({PlaybackAudioEffects? fx}) {
      final controller = PlaybackPreferencesController(
        store: PlaybackPreferencesStore.forTesting(
          getString: (key) async => storage[key],
          setString: (key, value) async => storage[key] = value,
        ),
        coordinator: PlaybackCoordinator(engine: engine),
        effects: fx,
        log: (_, {level = 800}) {},
      );
      addTearDown(controller.dispose);
      return controller;
    }

    Map<String, Object?> stored() =>
        jsonDecode(storage[PlaybackPreferencesStore.preferencesKey]!)
            as Map<String, Object?>;

    setUp(() {
      storage = {};
      effects = _Effects();
      engine = _Engine();
    });
    tearDown(() => engine.dispose());

    test('loaded settings are applied to the engine', () async {
      storage[PlaybackPreferencesStore.preferencesKey] = jsonEncode(
        const PlaybackPreferences(
          loudnessMode: LoudnessMode.track,
          eqPreset: EqPreset.warm,
        ).toJson(),
      );
      final controller = build(fx: effects);
      await controller.load();
      expect(controller.supportsAudioEffects, isTrue);
      expect(effects.calls, ['loudness track', 'eq warm']);
    });

    test('changes are applied and saved', () async {
      final controller = build(fx: effects);
      await controller.load();
      effects.calls.clear();
      await controller.setLoudnessMode(LoudnessMode.album);
      await controller.setEqPreset(EqPreset.treble);
      expect(effects.calls, [
        'loudness album',
        'eq flat',
        'loudness album',
        'eq treble',
      ]);
      expect(stored()['loudnessMode'], 'album');
      expect(stored()['eqPreset'], 'treble');
    });

    test('without the native engine they are not offered', () async {
      final controller = build();
      await controller.load();
      expect(controller.supportsAudioEffects, isFalse);
      await controller.setLoudnessMode(LoudnessMode.track);
      expect(stored()['loudnessMode'], 'track');
    });

    test('turning remember shuffle and repeat on or off keeps loudness '
        'and EQ', () async {
      final controller = build(fx: effects);
      await controller.load();
      await controller.setLoudnessMode(LoudnessMode.track);
      await controller.setEqPreset(EqPreset.bassBoost);
      await controller.setRememberShuffleAndRepeat(true);
      await controller.setRememberShuffleAndRepeat(false);
      expect(controller.preferences.loudnessMode, LoudnessMode.track);
      expect(controller.preferences.eqPreset, EqPreset.bassBoost);
      expect(stored()['eqPreset'], 'bassBoost');
    });
  });

  group('native player', () {
    late SimulatedMixDeckPlatform deck;
    late NativeMixAudioPlayer player;
    late _Loudness source;

    List<AudioSource> songs(List<String> ids) => [
      for (final id in ids) AudioSource.file('/music/$id.mp3', tag: id),
    ];

    setUp(() {
      deck = SimulatedMixDeckPlatform();
      player = NativeMixAudioPlayer(platform: deck);
      source = _Loudness({'a': _m(-8), 'b': _m(-20, -10), 'c': _m(-14)});
      player.attachLoudnessSource(source);
    });
    tearDown(() => player.dispose());

    Future<void> load(List<String> ids, {int at = 0}) => player
        .setAudioSources(
          songs(ids),
          initialIndex: at,
          initialPosition: Duration.zero,
        )
        .then((_) => pumpEventQueue());

    test('levelling off: every song plays at its own level', () async {
      await load(['a', 'b']);
      expect(deck.appliedGainDb, 0);
      expect(source.lookups, isEmpty);
    });

    test('track mode: the playing and the next song get their gains, '
        'and the next one carries it into the gapless advance', () async {
      await player.setLoudnessMode(LoudnessMode.track);
      await load(['a', 'b', 'c']);
      expect(deck.appliedGainDb, -6);
      expect(deck.gains[deck.next!.token], 6);
      deck.finishCurrent();
      await pumpEventQueue();
      expect(deck.appliedGainDb, 6);
      // The song after it was measured ahead of time too.
      expect(deck.gains[deck.next!.token], 0);
    });

    test('album mode gives every song of the album one gain', () async {
      source.album = [_m(-10), _m(-20)];
      await player.setLoudnessMode(LoudnessMode.album);
      await load(['a', 'b']);
      expect(deck.appliedGainDb, closeTo(-1.4, 0.05));
      expect(deck.gains[deck.next!.token], closeTo(-1.4, 0.05));
    });

    test('a song that is not measured plays at its own level', () async {
      await player.setLoudnessMode(LoudnessMode.track);
      await load(['unknown']);
      expect(deck.appliedGainDb, 0);
    });

    test('switching levelling off resets the gains at once', () async {
      await player.setLoudnessMode(LoudnessMode.track);
      await load(['a', 'b']);
      await player.setLoudnessMode(LoudnessMode.off);
      await pumpEventQueue();
      expect(deck.appliedGainDb, 0);
      expect(deck.gains[deck.next!.token], 0);
    });

    test('a failing lookup plays the song at its own level', () async {
      source.fail = true;
      await player.setLoudnessMode(LoudnessMode.track);
      await load(['a']);
      expect(deck.appliedGainDb, 0);
    });

    test('EQ presets reach the deck', () async {
      await player.setEqPreset(EqPreset.vocal);
      expect(deck.eq, [
        EqPreset.vocal.lowDb,
        EqPreset.vocal.midDb,
        EqPreset.vocal.highDb,
      ]);
    });
  });
}

class _Loudness implements PlaybackLoudnessSource {
  _Loudness(this.tracks);

  final Map<String, MeasuredLoudness> tracks;
  List<MeasuredLoudness> album = const [];
  bool fail = false;
  final lookups = <String>[];

  @override
  Future<MeasuredLoudness?> trackLoudness(String songId) async {
    lookups.add(songId);
    if (fail) throw StateError('database closed');
    return tracks[songId];
  }

  @override
  Future<List<MeasuredLoudness>> albumLoudness(String songId) async {
    lookups.add(songId);
    if (fail) throw StateError('database closed');
    return album;
  }
}

class _Effects implements PlaybackAudioEffects {
  final calls = <String>[];

  @override
  Future<void> setLoudnessMode(LoudnessMode mode) async =>
      calls.add('loudness ${mode.name}');

  @override
  Future<void> setEqPreset(EqPreset preset) async =>
      calls.add('eq ${preset.name}');

  @override
  void attachLoudnessSource(PlaybackLoudnessSource source) {}
}

class _Engine implements PlaybackEngine {
  final _states = StreamController<PlaybackState>.broadcast();

  @override
  PlaybackState get currentState => const PlaybackState();

  @override
  Stream<PlaybackState> get states => _states.stream;

  @override
  Future<void> dispose() async {
    if (!_states.isClosed) await _states.close();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
