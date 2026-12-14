import 'auto_lyrics_work_policy.dart';

/// Sonus 1.7 AutoLyrics: what the device and the AutoLyrics setting report
/// for the work policy (O6), as [AutoLyricsWorkConditions].
///
/// The platform binding (charging, idle, battery saver, thermal status,
/// playback and the setting) is a separate, later ticket; it has to be
/// proven on the device in the authorised QA session before background
/// work is relied on. Until then nothing in the app implements this
/// interface, so no AutoLyrics work runs.
abstract interface class DeviceWorkSignals {
  /// The conditions now. Read before every job and at every step a job
  /// offers, so a change is seen even before [changes] delivers it.
  AutoLyricsWorkConditions get current;

  /// Every change of [current], in order.
  Stream<AutoLyricsWorkConditions> get changes;
}
