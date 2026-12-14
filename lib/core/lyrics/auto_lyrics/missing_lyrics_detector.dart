import '../lyrics_provenance.dart';
import 'auto_lyrics_status.dart';

/// Sonus 1.7 AutoLyrics, AL1: which songs miss usable synchronised lyrics,
/// read from a `track_lyrics` row alone (no audio is decoded).
///
/// - Synchronised text with at least one LRC timestamp, from any source but
///   [LyricsSource.generated], is usable: nothing to do.
/// - Otherwise, trusted plain text (the listener's, embedded, a sidecar or
///   legacy text) needs only timing ([AutoLyricsNeed.timing], AL2).
/// - Otherwise the song needs transcription ([AutoLyricsNeed.transcription],
///   AL3).
///
/// Conservative exceptions, where nothing is to be done:
/// - The listener cleared a text (a user edit with no text): their choice
///   is the highest authority, so AutoLyrics does not fill it again.
/// - Provider text: aligning a provider's text would store a derivative of
///   licensed text; that waits for the provider decision (D5).
///
/// Generated text never counts as usable or trusted: it is what AutoLyrics
/// itself made, so the status row, not detection, says what happened.
abstract final class MissingLyricsDetector {
  /// An LRC line timestamp, `[mm:ss]`, `[mm:ss.xx]` or `[mm:ss:xx]`, as
  /// `LrcParser` reads them.
  static final RegExp _lrcTimestamp = RegExp(r'\[\d+:\d{2}(?:[.:]\d{1,3})?\]');

  /// Sources whose plain text may be timed (AL2).
  static bool isTrustedPlainSource(LyricsSource? source) => switch (source) {
    LyricsSource.user ||
    LyricsSource.embedded ||
    LyricsSource.sidecarLrc ||
    LyricsSource.sidecarTxt ||
    null => true,
    LyricsSource.provider || LyricsSource.generated => false,
  };

  /// What [row] (a `track_lyrics` row, or null when the song has none)
  /// misses; null when AutoLyrics has nothing to do.
  static AutoLyricsNeed? needFor(Map<String, Object?>? row) {
    if (row == null) return AutoLyricsNeed.transcription;
    final synced = LyricsText.fromRow(row, LyricsTextKind.synced);
    final plain = LyricsText.fromRow(row, LyricsTextKind.plain);

    // The listener's own synchronised text, or their clearing of a text,
    // is final.
    if (synced.isUserEdit) return null;
    if (plain.isUserEdit && !plain.hasText) return null;
    if (synced.hasText) {
      if (synced.source == LyricsSource.provider) return null;
      if (synced.source != LyricsSource.generated &&
          _lrcTimestamp.hasMatch(synced.text!)) {
        return null;
      }
    }
    if (plain.hasText) {
      if (plain.source == LyricsSource.provider) return null;
      if (isTrustedPlainSource(plain.source)) return AutoLyricsNeed.timing;
    }
    return AutoLyricsNeed.transcription;
  }

  /// The plain text AL2 may time for [row], or null.
  static String? trustedPlainText(Map<String, Object?>? row) {
    if (row == null) return null;
    final plain = LyricsText.fromRow(row, LyricsTextKind.plain);
    return plain.hasText && isTrustedPlainSource(plain.source)
        ? plain.text
        : null;
  }
}
