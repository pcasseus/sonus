import 'package:flutter/foundation.dart';

import '../transitions/playback_transition_settings.dart';
import '../transitions/transition_plan.dart';
import 'audio_effects.dart';
import 'playback_repeat_mode.dart';

/// Device-local playback preferences.
///
/// When [rememberShuffleAndRepeat] is on, [shuffleEnabled] and [repeatMode]
/// hold the last modes the listener chose and are restored at launch.
///
/// App Update 1.7 (F4) adds [loudnessMode] and [eqPreset], and (F4-2, F4-3,
/// F5) [transitions]; a file written before them reads them as their
/// defaults (everything off) without reporting an issue.
@immutable
class PlaybackPreferences {
  const PlaybackPreferences({
    this.rememberShuffleAndRepeat = false,
    this.shuffleEnabled = false,
    this.repeatMode = PlaybackRepeatMode.off,
    this.loudnessMode = LoudnessMode.off,
    this.eqPreset = EqPreset.flat,
    this.transitions = PlaybackTransitionSettings.off,
  });

  /// Stays 1: fields are only ever added, and older builds ignore fields
  /// they do not know, so files stay readable in both directions.
  static const int version = 1;

  final bool rememberShuffleAndRepeat;
  final bool shuffleEnabled;
  final PlaybackRepeatMode repeatMode;

  /// F4-4; applied by the native engine only.
  final LoudnessMode loudnessMode;

  /// F4-5; applied by the native engine only.
  final EqPreset eqPreset;

  /// F4-2 crossfade, F5 Fusion and F4-3 skip silence; all off by default
  /// and applied by the native engine only.
  final PlaybackTransitionSettings transitions;

  /// Persisted names; must never change once released.
  static const Map<FusionPersonality, String> fusionPersonalityKeys = {
    FusionPersonality.subtle: 'subtle',
    FusionPersonality.balanced: 'balanced',
    FusionPersonality.bold: 'bold',
  };

  /// Persisted names; must never change once released.
  static const Map<PlaybackRepeatMode, String> repeatModeKeys = {
    PlaybackRepeatMode.off: 'off',
    PlaybackRepeatMode.one: 'one',
    PlaybackRepeatMode.all: 'all',
  };

  PlaybackPreferences copyWith({
    bool? rememberShuffleAndRepeat,
    bool? shuffleEnabled,
    PlaybackRepeatMode? repeatMode,
    LoudnessMode? loudnessMode,
    EqPreset? eqPreset,
    PlaybackTransitionSettings? transitions,
  }) {
    return PlaybackPreferences(
      rememberShuffleAndRepeat:
          rememberShuffleAndRepeat ?? this.rememberShuffleAndRepeat,
      shuffleEnabled: shuffleEnabled ?? this.shuffleEnabled,
      repeatMode: repeatMode ?? this.repeatMode,
      loudnessMode: loudnessMode ?? this.loudnessMode,
      eqPreset: eqPreset ?? this.eqPreset,
      transitions: transitions ?? this.transitions,
    );
  }

  Map<String, Object> toJson() => {
    'version': version,
    'rememberShuffleAndRepeat': rememberShuffleAndRepeat,
    'shuffleEnabled': shuffleEnabled,
    'repeatMode': repeatModeKeys[repeatMode]!,
    'loudnessMode': AudioEffectKeys.loudness[loudnessMode]!,
    'eqPreset': AudioEffectKeys.eq[eqPreset]!,
    // Written only once the listener changes one, so a document of someone
    // who never does stays exactly as before 1.7.
    if (transitions != PlaybackTransitionSettings.off) ...{
      'crossfadeEnabled': transitions.crossfadeEnabled,
      'crossfadeSeconds': transitions.crossfadeDuration.inSeconds,
      'fusionEnabled': transitions.fusionEnabled,
      'fusionPersonality':
          fusionPersonalityKeys[transitions.fusionPersonality]!,
      'skipSilence': transitions.skipSilence,
    },
  };

  /// Reads [json] field by field. A missing or invalid field falls back to
  /// its default and is reported in [issues]; the rest are kept.
  static PlaybackPreferences fromJson(
    Map<String, Object?> json,
    List<String> issues,
  ) {
    const defaults = PlaybackPreferences();

    final remember = json['rememberShuffleAndRepeat'];
    final shuffle = json['shuffleEnabled'];
    final repeatKey = json['repeatMode'];
    PlaybackRepeatMode? repeat;
    for (final entry in repeatModeKeys.entries) {
      if (entry.value == repeatKey) {
        repeat = entry.key;
      }
    }

    if (remember is! bool) issues.add('rememberShuffleAndRepeat');
    if (shuffle is! bool) issues.add('shuffleEnabled');
    if (repeat == null) issues.add('repeatMode');

    // Added in 1.7: absent is the default, not an issue.
    final loudness = _optionalKey(
      json,
      'loudnessMode',
      AudioEffectKeys.loudness,
      issues,
    );
    final eq = _optionalKey(json, 'eqPreset', AudioEffectKeys.eq, issues);
    final transitions = _transitionsFromJson(json, issues);

    return PlaybackPreferences(
      rememberShuffleAndRepeat: remember is bool
          ? remember
          : defaults.rememberShuffleAndRepeat,
      shuffleEnabled: shuffle is bool ? shuffle : defaults.shuffleEnabled,
      repeatMode: repeat ?? defaults.repeatMode,
      loudnessMode: loudness ?? defaults.loudnessMode,
      eqPreset: eq ?? defaults.eqPreset,
      transitions: transitions,
    );
  }

  /// The 1.7 transition fields, each optional: absent is the default (off),
  /// invalid is reported and falls back to its default.
  static PlaybackTransitionSettings _transitionsFromJson(
    Map<String, Object?> json,
    List<String> issues,
  ) {
    const off = PlaybackTransitionSettings.off;
    bool flag(String field, bool fallback) {
      if (!json.containsKey(field)) return fallback;
      final raw = json[field];
      if (raw is bool) return raw;
      issues.add(field);
      return fallback;
    }

    var crossfade = off.crossfadeDuration;
    if (json.containsKey('crossfadeSeconds')) {
      final raw = json['crossfadeSeconds'];
      final duration = raw is int ? Duration(seconds: raw) : null;
      if (duration != null &&
          duration >= PlaybackTransitionSettings.minCrossfadeDuration &&
          duration <= PlaybackTransitionSettings.maxCrossfadeDuration) {
        crossfade = duration;
      } else {
        issues.add('crossfadeSeconds');
      }
    }

    return PlaybackTransitionSettings(
      crossfadeEnabled: flag('crossfadeEnabled', off.crossfadeEnabled),
      crossfadeDuration: crossfade,
      fusionEnabled: flag('fusionEnabled', off.fusionEnabled),
      fusionPersonality:
          _optionalKey(
            json,
            'fusionPersonality',
            fusionPersonalityKeys,
            issues,
          ) ??
          off.fusionPersonality,
      skipSilence: flag('skipSilence', off.skipSilence),
    );
  }

  static T? _optionalKey<T>(
    Map<String, Object?> json,
    String field,
    Map<T, String> keys,
    List<String> issues,
  ) {
    if (!json.containsKey(field)) return null;
    final raw = json[field];
    for (final entry in keys.entries) {
      if (entry.value == raw) return entry.key;
    }
    issues.add(field);
    return null;
  }

  @override
  bool operator ==(Object other) =>
      other is PlaybackPreferences &&
      other.rememberShuffleAndRepeat == rememberShuffleAndRepeat &&
      other.shuffleEnabled == shuffleEnabled &&
      other.repeatMode == repeatMode &&
      other.loudnessMode == loudnessMode &&
      other.eqPreset == eqPreset &&
      other.transitions == transitions;

  @override
  int get hashCode => Object.hash(
    rememberShuffleAndRepeat,
    shuffleEnabled,
    repeatMode,
    loudnessMode,
    eqPreset,
    transitions,
  );
}
