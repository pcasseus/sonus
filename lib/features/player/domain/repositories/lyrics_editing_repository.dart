/// The listener's own changes to a song's lyrics (App Update 1.7, Track L).
///
/// Writes go through the provenance store as the listener's edits, so an
/// automatic source (a rescan, a restore of older data) never replaces
/// them. Nothing here touches the song's audio or lyrics files.
abstract interface class LyricsEditingRepository {
  /// Stores the listener's timing correction for the song's synchronised
  /// lyrics. A positive [offset] shows lines earlier.
  Future<void> setOffset(String songId, Duration offset);
}
