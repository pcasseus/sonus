import '../../../../core/lyrics/lyrics_provenance.dart';
import '../models/editable_lyrics.dart';

/// The listener's own changes to a song's lyrics (App Update 1.7, Track L).
///
/// Writes go through the provenance store as the listener's edits, so an
/// automatic source (a rescan, a restore of older data) never replaces
/// them. Nothing here touches the song's audio or lyrics files.
abstract interface class LyricsEditingRepository {
  /// The stored texts the listener may edit.
  Future<EditableLyrics> read(String songId);

  /// Stores [text] as the listener's own [kind] of lyrics. Blank text
  /// clears that kind, and it stays cleared until the listener adds text
  /// again. Throws an [ArgumentError] for text over
  /// [LyricsLimits.maxLength].
  Future<void> saveText(String songId, LyricsTextKind kind, String? text);

  /// Stores the listener's timing correction for the song's synchronised
  /// lyrics. A positive [offset] shows lines earlier.
  Future<void> setOffset(String songId, Duration offset);
}
