import 'package:flutter/foundation.dart';

import 'audio_effects.dart';
import 'playback_repeat_mode.dart';

/// Device-local playback preferences.
///
/// When [rememberShuffleAndRepeat] is on, [shuffleEnabled] and [repeatMode]
/// hold the last modes the listener chose and are restored at launch.
///
/// App Update 1.7 (F4) adds [loudnessMode] and [eqPreset]; a file written
/// before them reads them as their defaults without reporting an issue.
@immutable
class PlaybackPreferences {
  const PlaybackPreferences({
    this.rememberShuffleAndRepeat = false,
    this.shuffleEnabled = false,
    this.repeatMode = PlaybackRepeatMode.off,
    this.loudnessMode = LoudnessMode.off,
    this.eqPreset = EqPreset.flat,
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
  }) {
    return PlaybackPreferences(
      rememberShuffleAndRepeat:
          rememberShuffleAndRepeat ?? this.rememberShuffleAndRepeat,
      shuffleEnabled: shuffleEnabled ?? this.shuffleEnabled,
      repeatMode: repeatMode ?? this.repeatMode,
      loudnessMode: loudnessMode ?? this.loudnessMode,
      eqPreset: eqPreset ?? this.eqPreset,
    );
  }

  Map<String, Object> toJson() => {
    'version': version,
    'rememberShuffleAndRepeat': rememberShuffleAndRepeat,
    'shuffleEnabled': shuffleEnabled,
    'repeatMode': repeatModeKeys[repeatMode]!,
    'loudnessMode': AudioEffectKeys.loudness[loudnessMode]!,
    'eqPreset': AudioEffectKeys.eq[eqPreset]!,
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

    return PlaybackPreferences(
      rememberShuffleAndRepeat: remember is bool
          ? remember
          : defaults.rememberShuffleAndRepeat,
      shuffleEnabled: shuffle is bool ? shuffle : defaults.shuffleEnabled,
      repeatMode: repeat ?? defaults.repeatMode,
      loudnessMode: loudness ?? defaults.loudnessMode,
      eqPreset: eq ?? defaults.eqPreset,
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
      other.eqPreset == eqPreset;

  @override
  int get hashCode => Object.hash(
    rememberShuffleAndRepeat,
    shuffleEnabled,
    repeatMode,
    loudnessMode,
    eqPreset,
  );
}
