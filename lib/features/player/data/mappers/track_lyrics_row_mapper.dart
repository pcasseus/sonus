import '../../../../core/lyrics/lyrics_provenance.dart';
import '../../domain/models/track_lyrics.dart';
import '../../domain/services/lrc_parser.dart';

class TrackLyricsRowMapper {
  const TrackLyricsRowMapper._();

  /// The largest correction the schema stores (10 minutes).
  static const _maxOffsetMs = 600000;

  static TrackLyrics fromRow(Map<String, Object?> row) {
    final syncedText = row['synced_text'] as String?;
    // The listener's correction (`offset_ms`) is applied here, on read, and
    // never written into the text (schema version 48).
    final offset = _offset(row[LyricsColumns.offsetMs]);

    return TrackLyrics(
      songId: row['song_id']! as String,
      plainText: row['plain_text'] as String?,
      syncedLines: syncedText == null || syncedText.trim().isEmpty
          ? const []
          : LrcParser.parse(syncedText, offset: offset),
      offset: offset,
    );
  }

  static Duration _offset(Object? value) =>
      value is int && value.abs() <= _maxOffsetMs
      ? Duration(milliseconds: value)
      : Duration.zero;
}
