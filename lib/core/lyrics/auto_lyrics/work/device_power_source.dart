import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// What the device reports about power, for the O6 work policy.
@immutable
class DevicePowerState {
  const DevicePowerState({
    required this.charging,
    required this.batterySaver,
    required this.thermalThrottled,
  });

  /// Null when [map] is not a report of this shape.
  static DevicePowerState? fromMap(Object? map) {
    if (map is! Map) return null;
    final charging = map['charging'];
    final saver = map['powerSave'];
    final thermal = map['thermalThrottled'];
    if (charging is! bool || saver is! bool || thermal is! bool) return null;
    return DevicePowerState(
      charging: charging,
      batterySaver: saver,
      thermalThrottled: thermal,
    );
  }

  final bool charging;
  final bool batterySaver;
  final bool thermalThrottled;
}

/// Reports [DevicePowerState] as it changes.
abstract interface class DevicePowerSource {
  Stream<DevicePowerState> watch();
}

/// Android: `sonus/device_power` (DevicePowerChannel.kt): charging (any
/// power source), power save mode and thermal throttling (moderate or
/// worse, Android 10+). A platform without it reports nothing, so the
/// conditions stay "not charging" and AutoLyrics does not run.
///
/// Whether these reports arrive while Sonus is in the background on a
/// phone is **not verified** (no device QA yet).
class PlatformDevicePowerSource implements DevicePowerSource {
  const PlatformDevicePowerSource({
    this.channel = const EventChannel(channelName),
  });

  static const String channelName = 'sonus/device_power';

  final EventChannel channel;

  @override
  Stream<DevicePowerState> watch() => channel
      .receiveBroadcastStream()
      .map(DevicePowerState.fromMap)
      .where((state) => state != null)
      .cast<DevicePowerState>()
      .handleError((Object error, StackTrace stackTrace) {
        developer.log(
          'Device power reports unavailable (${error.runtimeType})',
          name: 'sonus.lyrics.auto_lyrics.work',
          level: 900,
          stackTrace: stackTrace,
        );
      });
}
