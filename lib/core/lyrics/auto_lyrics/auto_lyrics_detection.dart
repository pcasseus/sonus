/// Sonus 1.7 AutoLyrics, AL1: missing-lyrics detection as the import
/// pipeline sees it (implemented by `SqliteAutoLyricsStatusStore`).
abstract interface class MissingLyricsDetection {
  /// Records which of [songIds] miss usable synchronised lyrics. Returns
  /// nothing the caller must act on.
  Future<void> detect(Iterable<String> songIds);
}
