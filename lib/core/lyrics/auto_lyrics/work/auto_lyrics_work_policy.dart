/// Sonus 1.7 AutoLyrics: when background work may run (owner decision O6,
/// approved conditionally on 2026-12-14). AutoLyrics works only while it is
/// enabled, the device is charging and idle, nothing plays in Sonus, battery
/// saver is off and the device is not thermally throttled.
///
/// Pure Dart: what the device reports arrives through `DeviceWorkSignals`.
library;

import 'package:flutter/foundation.dart';

/// Everything the policy looks at, at one moment.
@immutable
class AutoLyricsWorkConditions {
  const AutoLyricsWorkConditions({
    required this.enabled,
    required this.charging,
    required this.idle,
    this.batterySaver = false,
    this.playing = false,
    this.thermalThrottled = false,
  });

  /// Nothing allowed: the state before anything was reported.
  static const AutoLyricsWorkConditions unknown = AutoLyricsWorkConditions(
    enabled: false,
    charging: false,
    idle: false,
  );

  /// The listener turned AutoLyrics on.
  final bool enabled;

  /// The device is connected to power.
  final bool charging;

  /// The device is idle (for example the screen is off, or Sonus is not in
  /// the foreground).
  final bool idle;

  /// Battery saver (power save mode) is on.
  final bool batterySaver;

  /// Sonus is playing: AutoLyrics never competes with playback.
  final bool playing;

  /// The device reports thermal throttling.
  final bool thermalThrottled;

  AutoLyricsWorkConditions copyWith({
    bool? enabled,
    bool? charging,
    bool? idle,
    bool? batterySaver,
    bool? playing,
    bool? thermalThrottled,
  }) => AutoLyricsWorkConditions(
    enabled: enabled ?? this.enabled,
    charging: charging ?? this.charging,
    idle: idle ?? this.idle,
    batterySaver: batterySaver ?? this.batterySaver,
    playing: playing ?? this.playing,
    thermalThrottled: thermalThrottled ?? this.thermalThrottled,
  );

  @override
  bool operator ==(Object other) =>
      other is AutoLyricsWorkConditions &&
      other.enabled == enabled &&
      other.charging == charging &&
      other.idle == idle &&
      other.batterySaver == batterySaver &&
      other.playing == playing &&
      other.thermalThrottled == thermalThrottled;

  @override
  int get hashCode => Object.hash(
    enabled,
    charging,
    idle,
    batterySaver,
    playing,
    thermalThrottled,
  );

  @override
  String toString() =>
      'AutoLyricsWorkConditions(enabled: $enabled, charging: $charging, '
      'idle: $idle, batterySaver: $batterySaver, playing: $playing, '
      'thermalThrottled: $thermalThrottled)';
}

/// Why work may not run. Data only: no wording is attached (AL5 wording is
/// not approved).
enum AutoLyricsWorkBlock {
  notEnabled,
  notCharging,
  notIdle,
  batterySaver,
  playing,
  thermalThrottled,
}

/// The policy's answer: allowed when [block] is null.
@immutable
class AutoLyricsWorkDecision {
  const AutoLyricsWorkDecision.allowed() : block = null;

  const AutoLyricsWorkDecision.blocked(AutoLyricsWorkBlock this.block);

  final AutoLyricsWorkBlock? block;

  bool get isAllowed => block == null;

  @override
  bool operator ==(Object other) =>
      other is AutoLyricsWorkDecision && other.block == block;

  @override
  int get hashCode => block.hashCode;

  @override
  String toString() => isAllowed
      ? 'AutoLyricsWorkDecision.allowed()'
      : 'AutoLyricsWorkDecision.blocked(${block!.name})';
}

/// O6: decides whether AutoLyrics may work under given conditions. Every
/// condition must hold; the first that fails is the reason, in the order
/// of [AutoLyricsWorkBlock].
class AutoLyricsWorkPolicy {
  const AutoLyricsWorkPolicy();

  AutoLyricsWorkDecision decide(AutoLyricsWorkConditions conditions) {
    final block = switch (conditions) {
      AutoLyricsWorkConditions(enabled: false) =>
        AutoLyricsWorkBlock.notEnabled,
      AutoLyricsWorkConditions(charging: false) =>
        AutoLyricsWorkBlock.notCharging,
      AutoLyricsWorkConditions(idle: false) => AutoLyricsWorkBlock.notIdle,
      AutoLyricsWorkConditions(batterySaver: true) =>
        AutoLyricsWorkBlock.batterySaver,
      AutoLyricsWorkConditions(playing: true) => AutoLyricsWorkBlock.playing,
      AutoLyricsWorkConditions(thermalThrottled: true) =>
        AutoLyricsWorkBlock.thermalThrottled,
      _ => null,
    };
    return block == null
        ? const AutoLyricsWorkDecision.allowed()
        : AutoLyricsWorkDecision.blocked(block);
  }
}
