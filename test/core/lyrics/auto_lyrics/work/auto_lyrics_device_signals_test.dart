// Sonus 1.7 AutoLyrics AL5: the O6 conditions assembled from the setting,
// device power, the app's lifecycle and playback.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:sonus_next/core/lyrics/auto_lyrics/work/auto_lyrics_device_signals.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/work/auto_lyrics_work_policy.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/work/device_power_source.dart';
import 'package:sonus_next/features/player/application/services/auto_lyrics/device_auto_lyrics.dart';
import 'package:sonus_next/features/player/domain/models/playback_state.dart';

class _Power implements DevicePowerSource {
  final controller = StreamController<DevicePowerState>.broadcast();

  @override
  Stream<DevicePowerState> watch() => controller.stream;
}

void main() {
  test('nothing is allowed before every source reported', () {
    final signals = AutoLyricsDeviceSignals();
    expect(signals.current, AutoLyricsWorkConditions.unknown);
    expect(
      const AutoLyricsWorkPolicy().decide(signals.current).isAllowed,
      isFalse,
    );
  });

  test('each change is delivered once; a repeat is not', () async {
    final signals = AutoLyricsDeviceSignals();
    final seen = <AutoLyricsWorkConditions>[];
    final sub = signals.changes.listen(seen.add);
    signals.update(enabled: true);
    signals.update(enabled: true);
    signals.update(charging: true, idle: true);
    await pumpEventQueue();
    expect(seen, hasLength(2));
    expect(
      const AutoLyricsWorkPolicy().decide(signals.current).isAllowed,
      isTrue,
    );
    await sub.cancel();
    await signals.dispose();
  });

  test('a power report is read only when complete', () {
    expect(
      DevicePowerState.fromMap({
        'charging': true,
        'powerSave': false,
        'thermalThrottled': true,
      })?.thermalThrottled,
      isTrue,
    );
    expect(DevicePowerState.fromMap({'charging': true}), isNull);
    expect(DevicePowerState.fromMap('charging'), isNull);
  });

  testWidgets('the binding reports power, idle (not in the foreground) and '
      'playing (loading counts)', (tester) async {
    final signals = AutoLyricsDeviceSignals();
    final playback = StreamController<PlaybackState>.broadcast();
    final power = _Power();
    final binding = AutoLyricsConditionsBinding(
      signals: signals,
      playback: playback.stream,
      currentPlayback: const PlaybackState(status: PlaybackStatus.playing),
      power: power,
    );
    expect(signals.current.playing, isTrue);
    expect(signals.current.idle, isFalse, reason: 'Sonus is on screen');

    power.controller.add(
      const DevicePowerState(
        charging: true,
        batterySaver: true,
        thermalThrottled: false,
      ),
    );
    playback.add(const PlaybackState(status: PlaybackStatus.paused));
    await tester.pump();
    expect(signals.current.charging, isTrue);
    expect(signals.current.batterySaver, isTrue);
    expect(signals.current.playing, isFalse);

    playback.add(const PlaybackState(status: PlaybackStatus.loading));
    await tester.pump();
    expect(signals.current.playing, isTrue);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    expect(signals.current.idle, isTrue);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(signals.current.idle, isFalse);

    binding.dispose();
    await playback.close();
    await power.controller.close();
    await signals.dispose();
  });
}
