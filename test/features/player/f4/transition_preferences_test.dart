// Sonus 1.7 F4-2, F5, F4-3: crossfade, Fusion and skip silence are
// additive, device-local playback preferences, all off by default.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/player/application/controllers/playback_coordinator.dart';
import 'package:sonus_next/features/player/application/controllers/playback_preferences_controller.dart';
import 'package:sonus_next/features/player/data/services/playback_preferences_store.dart';
import 'package:sonus_next/features/player/domain/models/playback_preferences.dart';
import 'package:sonus_next/features/player/domain/services/playback_transitions.dart';
import 'package:sonus_next/features/player/domain/transitions/playback_handoff.dart';
import 'package:sonus_next/features/player/domain/transitions/playback_transition_planner.dart';
import 'package:sonus_next/features/player/domain/transitions/playback_transition_settings.dart';
import 'package:sonus_next/features/player/domain/transitions/transition_plan.dart';

import '../../../support/settings_test_fakes.dart';

class _Transitions implements PlaybackTransitions {
  final applied = <PlaybackTransitionSettings>[];

  @override
  void attachTransitionPlanner(PlaybackTransitionPlanner planner) {}

  @override
  void attachQueueDurations(Duration? Function(int index) durationAt) {}

  @override
  Future<void> setTransitionSettings(
    PlaybackTransitionSettings settings,
  ) async => applied.add(settings);

  @override
  bool get transitionAccounting => false;

  @override
  PlaybackWindow? windowAt(int index) => null;

  @override
  PlaybackHandoff? takeHandoff(int index) => null;
}

const _on = PlaybackTransitionSettings(
  crossfadeEnabled: true,
  crossfadeDuration: Duration(seconds: 9),
  fusionEnabled: true,
  fusionPersonality: FusionPersonality.subtle,
  skipSilence: true,
);

void main() {
  group('the stored document', () {
    test('a document written before 1.7 reads as everything off, with no '
        'issue', () {
      final issues = <String>[];
      final read = PlaybackPreferences.fromJson({
        'version': 1,
        'rememberShuffleAndRepeat': false,
        'shuffleEnabled': false,
        'repeatMode': 'off',
      }, issues);
      expect(read.transitions, PlaybackTransitionSettings.off);
      expect(issues, isEmpty);
    });

    test('with everything off the document is exactly as before 1.7', () {
      expect(const PlaybackPreferences().toJson().keys, [
        'version',
        'rememberShuffleAndRepeat',
        'shuffleEnabled',
        'repeatMode',
        'loudnessMode',
        'eqPreset',
      ]);
    });

    test('settings round-trip under permanent keys', () {
      const preferences = PlaybackPreferences(transitions: _on);
      final json = preferences.toJson();
      expect(json['crossfadeEnabled'], isTrue);
      expect(json['crossfadeSeconds'], 9);
      expect(json['fusionEnabled'], isTrue);
      expect(json['fusionPersonality'], 'subtle');
      expect(json['skipSilence'], isTrue);
      final issues = <String>[];
      expect(
        PlaybackPreferences.fromJson(
          jsonDecode(jsonEncode(json)) as Map<String, Object?>,
          issues,
        ),
        preferences,
      );
      expect(issues, isEmpty);
    });

    test('invalid fields fall back to off and are reported', () {
      final issues = <String>[];
      final read = PlaybackPreferences.fromJson({
        'version': 1,
        'rememberShuffleAndRepeat': false,
        'shuffleEnabled': false,
        'repeatMode': 'off',
        'crossfadeEnabled': 'yes',
        'crossfadeSeconds': 40,
        'fusionEnabled': 1,
        'fusionPersonality': 'wild',
        'skipSilence': null,
      }, issues);
      expect(read.transitions, PlaybackTransitionSettings.off);
      expect(issues, [
        'crossfadeSeconds',
        'crossfadeEnabled',
        'fusionEnabled',
        'fusionPersonality',
        'skipSilence',
      ]);
    });
  });

  group('the controller', () {
    late Map<String, String> storage;
    late FakeModeEngine engine;

    PlaybackPreferencesController build({PlaybackTransitions? transitions}) {
      final controller = PlaybackPreferencesController(
        store: PlaybackPreferencesStore.forTesting(
          getString: (key) async => storage[key],
          setString: (key, value) async => storage[key] = value,
        ),
        coordinator: PlaybackCoordinator(engine: engine),
        transitions: transitions,
        log: (message, {level = 800}) {},
      );
      addTearDown(controller.dispose);
      return controller;
    }

    setUp(() {
      storage = {};
      engine = FakeModeEngine();
      addTearDown(engine.dispose);
    });

    test('the default engine offers no transitions', () async {
      final controller = build();
      await controller.load();
      expect(controller.supportsTransitions, isFalse);
    });

    test('loading applies the stored settings to the engine; a change is '
        'applied and saved', () async {
      storage[PlaybackPreferencesStore.preferencesKey] = jsonEncode(
        const PlaybackPreferences(
          transitions: PlaybackTransitionSettings(skipSilence: true),
        ).toJson(),
      );
      final transitions = _Transitions();
      final controller = build(transitions: transitions);
      await controller.load();
      expect(controller.supportsTransitions, isTrue);
      expect(transitions.applied, [
        const PlaybackTransitionSettings(skipSilence: true),
      ]);

      await controller.setTransitions(_on);
      expect(transitions.applied.last, _on);
      final saved =
          jsonDecode(storage[PlaybackPreferencesStore.preferencesKey]!)
              as Map<String, Object?>;
      expect(saved['fusionPersonality'], 'subtle');
      expect(controller.preferences.transitions, _on);

      // The same settings again change nothing.
      await controller.setTransitions(_on);
      expect(transitions.applied, hasLength(2));
    });

    test('with nothing stored, everything is off and applied as off', () async {
      final transitions = _Transitions();
      final controller = build(transitions: transitions);
      await controller.load();
      expect(transitions.applied, [PlaybackTransitionSettings.off]);
      expect(storage, isEmpty, reason: 'loading never writes');
    });
  });
}
