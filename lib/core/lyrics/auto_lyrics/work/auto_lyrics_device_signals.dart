import 'dart:async';

import 'auto_lyrics_work_policy.dart';
import 'device_work_signals.dart';

/// Sonus 1.7 AutoLyrics AL5: [DeviceWorkSignals] assembled from separate
/// reports (the setting, power from the device, the app's lifecycle and
/// playback). Each source calls [update]; [changes] delivers every change.
///
/// Until a source reports, its condition is the safe one
/// ([AutoLyricsWorkConditions.unknown]: not enabled, not charging, not
/// idle), so nothing runs on a guess.
class AutoLyricsDeviceSignals implements DeviceWorkSignals {
  AutoLyricsWorkConditions _current = AutoLyricsWorkConditions.unknown;
  final _changes = StreamController<AutoLyricsWorkConditions>.broadcast();

  @override
  AutoLyricsWorkConditions get current => _current;

  @override
  Stream<AutoLyricsWorkConditions> get changes => _changes.stream;

  void update({
    bool? enabled,
    bool? charging,
    bool? idle,
    bool? batterySaver,
    bool? playing,
    bool? thermalThrottled,
  }) {
    final next = _current.copyWith(
      enabled: enabled,
      charging: charging,
      idle: idle,
      batterySaver: batterySaver,
      playing: playing,
      thermalThrottled: thermalThrottled,
    );
    if (next == _current) return;
    _current = next;
    if (!_changes.isClosed) _changes.add(next);
  }

  Future<void> dispose() => _changes.close();
}
