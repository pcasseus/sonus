import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';

import '../../data/services/playback_preferences_store.dart';
import '../../domain/models/audio_effects.dart';
import '../../domain/models/playback_preferences.dart';
import '../../domain/models/playback_repeat_mode.dart';
import '../../domain/models/playback_state.dart';
import '../../domain/services/playback_audio_effects.dart';
import '../../domain/services/playback_transitions.dart';
import '../../domain/transitions/playback_transition_settings.dart';
import 'playback_coordinator.dart';

typedef PlaybackPreferencesLogger = void Function(String message, {int level});

/// Owns device-local playback preferences.
///
/// With "remember shuffle and repeat" on, the listener's last shuffle and
/// repeat modes are recorded as they change and restored at launch. They
/// are only restored while the queue is empty: turning shuffle on reorders
/// the queue, and music the listener already started must never move.
class PlaybackPreferencesController extends ChangeNotifier {
  PlaybackPreferencesController({
    required this._store,
    required this._coordinator,
    this._effects,
    this._transitions,
    PlaybackPreferencesLogger? log,
  }) : _log = log ?? _developerLog {
    _subscription = _coordinator.states.listen(_handleState);
  }

  final PlaybackPreferencesStore _store;
  final PlaybackCoordinator _coordinator;
  final PlaybackPreferencesLogger _log;

  /// The engine's loudness and EQ, when it has them (F4).
  final PlaybackAudioEffects? _effects;

  /// Whether the engine can apply [setLoudnessMode] and [setEqPreset];
  /// Settings offers them only then.
  bool get supportsAudioEffects => _effects != null;

  /// The engine's crossfade, Fusion and skip silence (F4-2, F5, F4-3),
  /// when it has them (the native engine only).
  final PlaybackTransitions? _transitions;

  /// Whether the engine can apply [setTransitions]; Settings offers
  /// crossfade, Fusion and skip silence only then.
  bool get supportsTransitions => _transitions != null;

  late final StreamSubscription<PlaybackState> _subscription;
  PlaybackPreferences _preferences = const PlaybackPreferences();
  bool _isLoaded = false;
  bool _restoreSkipped = false;
  Object? _saveError;
  Future<void> _pendingSave = Future<void>.value();
  bool _disposed = false;

  PlaybackPreferences get preferences => _preferences;
  bool get isLoaded => _isLoaded;

  /// True when saved modes were not applied because music was already
  /// queued at launch.
  bool get restoreSkipped => _restoreSkipped;

  /// The most recent save failure, until a later save succeeds.
  Object? get saveError => _saveError;

  /// Reads the stored preferences and, if remembering is on, restores the
  /// saved modes. If storage cannot be read, defaults are used and nothing
  /// is overwritten.
  Future<void> load() async {
    try {
      final snapshot = await _store.load();

      if (snapshot.issues.isNotEmpty) {
        _log(
          'Playback preferences partly unreadable; defaults used for: '
          '${snapshot.issues.join(', ')}',
          level: 900,
        );
      }

      _preferences = snapshot.preferences;
    } catch (error, stackTrace) {
      _log(
        'Playback preferences could not be read; using defaults. '
        'error=${error.runtimeType}\n$stackTrace',
        level: 1000,
      );
    }

    if (_disposed) {
      return;
    }

    if (_preferences.rememberShuffleAndRepeat) {
      await _restoreSavedModes();
    }

    if (_disposed) {
      return;
    }

    await _applyEffects();
    await _applyTransitions();

    if (_disposed) {
      return;
    }

    _isLoaded = true;
    notifyListeners();
  }

  /// Turns remembering on (capturing the current modes) or off (forgetting
  /// the saved modes). The player's current modes never change here.
  Future<void> setRememberShuffleAndRepeat(bool enabled) {
    if (enabled == _preferences.rememberShuffleAndRepeat) {
      return Future<void>.value();
    }

    final current = _coordinator.currentState;
    // Only the remembered modes change; loudness and EQ are kept.
    _preferences = enabled
        ? _preferences.copyWith(
            rememberShuffleAndRepeat: true,
            shuffleEnabled: current.shuffleEnabled,
            repeatMode: current.repeatMode,
          )
        : _preferences.copyWith(
            rememberShuffleAndRepeat: false,
            shuffleEnabled: false,
            repeatMode: PlaybackRepeatMode.off,
          );

    notifyListeners();
    return _save();
  }

  /// F4-4: levels loudness by track or album, or not at all.
  Future<void> setLoudnessMode(LoudnessMode mode) async {
    if (mode == _preferences.loudnessMode) return;
    _preferences = _preferences.copyWith(loudnessMode: mode);
    notifyListeners();
    await _applyEffects();
    await _save();
  }

  /// F4-5: the EQ preset.
  Future<void> setEqPreset(EqPreset preset) async {
    if (preset == _preferences.eqPreset) return;
    _preferences = _preferences.copyWith(eqPreset: preset);
    notifyListeners();
    await _applyEffects();
    await _save();
  }

  /// F4-2, F5, F4-3: crossfade, Fusion and skip silence. A change applies
  /// from the next transition; one already playing keeps its plan (R-14).
  Future<void> setTransitions(PlaybackTransitionSettings settings) async {
    if (settings == _preferences.transitions) return;
    _preferences = _preferences.copyWith(transitions: settings);
    notifyListeners();
    await _applyTransitions();
    await _save();
  }

  Future<void> _applyTransitions() async {
    final transitions = _transitions;
    if (transitions == null) return;
    try {
      await transitions.setTransitionSettings(_preferences.transitions);
    } catch (error, stackTrace) {
      _log(
        'Crossfade, Fusion or skip silence could not be applied. '
        'error=${error.runtimeType}\n$stackTrace',
        level: 1000,
      );
    }
  }

  Future<void> _applyEffects() async {
    final effects = _effects;
    if (effects == null) return;
    try {
      await effects.setLoudnessMode(_preferences.loudnessMode);
      await effects.setEqPreset(_preferences.eqPreset);
    } catch (error, stackTrace) {
      _log(
        'Loudness or EQ could not be applied. '
        'error=${error.runtimeType}\n$stackTrace',
        level: 1000,
      );
    }
  }

  Future<void> _restoreSavedModes() async {
    final current = _coordinator.currentState;

    if (current.queue.isNotEmpty) {
      _restoreSkipped = true;
      _log(
        'Saved shuffle and repeat not restored: music was already queued.',
        level: 800,
      );
      return;
    }

    try {
      if (current.shuffleEnabled != _preferences.shuffleEnabled) {
        await _coordinator.setShuffleEnabled(_preferences.shuffleEnabled);
      }
      if (current.repeatMode != _preferences.repeatMode) {
        await _coordinator.setRepeatMode(_preferences.repeatMode);
      }
    } catch (error, stackTrace) {
      _log(
        'Saved shuffle and repeat could not be restored. '
        'error=${error.runtimeType}\n$stackTrace',
        level: 1000,
      );
    }
  }

  void _handleState(PlaybackState state) {
    if (!_isLoaded || _disposed || !_preferences.rememberShuffleAndRepeat) {
      return;
    }

    if (state.shuffleEnabled == _preferences.shuffleEnabled &&
        state.repeatMode == _preferences.repeatMode) {
      return;
    }

    _preferences = _preferences.copyWith(
      shuffleEnabled: state.shuffleEnabled,
      repeatMode: state.repeatMode,
    );
    notifyListeners();
    unawaited(_save());
  }

  /// Saves in order, so the last change always wins.
  Future<void> _save() {
    final snapshot = _preferences;

    final save = _pendingSave.then((_) async {
      try {
        await _store.save(snapshot);

        if (_saveError != null) {
          _saveError = null;
          if (!_disposed) notifyListeners();
        }
      } catch (error, stackTrace) {
        _log(
          'Playback preferences could not be saved; the change applies '
          'until Sonus restarts. error=${error.runtimeType}\n$stackTrace',
          level: 1000,
        );
        _saveError = error;
        if (!_disposed) notifyListeners();
      }
    });

    _pendingSave = save;
    return save;
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_subscription.cancel());
    super.dispose();
  }

  static void _developerLog(String message, {int level = 800}) {
    developer.log(message, name: 'sonus.playback', level: level);
  }
}
