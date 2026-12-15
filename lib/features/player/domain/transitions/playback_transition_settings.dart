import 'transition_plan.dart';

/// Sonus 1.7 F4-2, F4-3 and F5: what the listener turned on. Every feature
/// is off by default, and with all of them off the engine receives no
/// windows and no plans, so playback and listening records are exactly
/// today's (D3 R-12).
class PlaybackTransitionSettings {
  const PlaybackTransitionSettings({
    this.crossfadeEnabled = false,
    this.crossfadeDuration = defaultCrossfadeDuration,
    this.fusionEnabled = false,
    this.fusionPersonality = FusionPersonality.balanced,
    this.skipSilence = false,
  });

  static const PlaybackTransitionSettings off = PlaybackTransitionSettings();

  static const Duration defaultCrossfadeDuration = Duration(seconds: 6);
  static const Duration minCrossfadeDuration = Duration(seconds: 1);
  static const Duration maxCrossfadeDuration = Duration(seconds: 12);

  /// F4-2: a conventional crossfade when Fusion is off.
  final bool crossfadeEnabled;
  final Duration crossfadeDuration;

  /// F5: Fusion chooses each transition; it takes precedence over crossfade.
  final bool fusionEnabled;
  final FusionPersonality fusionPersonality;

  /// F4-3 / S-A6: leading and trailing silence is not played.
  final bool skipSilence;

  /// Whether any transition or window may differ from plain gapless
  /// playback of the whole file.
  bool get anyEnabled => crossfadeEnabled || fusionEnabled || skipSilence;

  /// Who chooses overlapping transitions now, if anyone.
  TransitionOrigin? get origin => fusionEnabled
      ? TransitionOrigin.fusion
      : crossfadeEnabled
      ? TransitionOrigin.crossfade
      : null;

  PlaybackTransitionSettings copyWith({
    bool? crossfadeEnabled,
    Duration? crossfadeDuration,
    bool? fusionEnabled,
    FusionPersonality? fusionPersonality,
    bool? skipSilence,
  }) => PlaybackTransitionSettings(
    crossfadeEnabled: crossfadeEnabled ?? this.crossfadeEnabled,
    crossfadeDuration: crossfadeDuration ?? this.crossfadeDuration,
    fusionEnabled: fusionEnabled ?? this.fusionEnabled,
    fusionPersonality: fusionPersonality ?? this.fusionPersonality,
    skipSilence: skipSilence ?? this.skipSilence,
  );

  @override
  bool operator ==(Object other) =>
      other is PlaybackTransitionSettings &&
      other.crossfadeEnabled == crossfadeEnabled &&
      other.crossfadeDuration == crossfadeDuration &&
      other.fusionEnabled == fusionEnabled &&
      other.fusionPersonality == fusionPersonality &&
      other.skipSilence == skipSilence;

  @override
  int get hashCode => Object.hash(
    crossfadeEnabled,
    crossfadeDuration,
    fusionEnabled,
    fusionPersonality,
    skipSilence,
  );

  @override
  String toString() =>
      'PlaybackTransitionSettings(crossfade $crossfadeEnabled '
      '${crossfadeDuration.inMilliseconds} ms, fusion $fusionEnabled '
      '${fusionPersonality.name}, skipSilence $skipSilence)';
}
