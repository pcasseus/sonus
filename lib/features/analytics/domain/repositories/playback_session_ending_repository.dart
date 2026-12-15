import '../entities/playback_session_ending.dart';

/// Sonus 1.7 D3: the device-local ending records.
abstract interface class PlaybackSessionEndingRepository {
  /// Writes [ending] once. A session that already has a record keeps it:
  /// history is never rewritten (R-11).
  Future<void> record(PlaybackSessionEnding ending);

  Future<PlaybackSessionEnding?> getBySessionId(String playbackSessionId);

  /// The kinds recorded for [playbackSessionIds]; sessions without a
  /// record are absent (they keep their legacy meaning).
  Future<Map<String, PlaybackEndingKind>> kindsFor(
    Iterable<String> playbackSessionIds,
  );
}
