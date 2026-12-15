import '../../../../core/lyrics/auto_lyrics/alignment/aligned_lyrics_text.dart';
import '../../../../core/lyrics/auto_lyrics/transcription/transcribed_lyrics_text.dart';
import '../../../../core/lyrics/lyrics_provenance.dart';
import '../../domain/models/lyric_line.dart';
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

    final plainText = row['plain_text'] as String?;
    final syncedLines = syncedText == null || syncedText.trim().isEmpty
        ? const <LyricLine>[]
        : LrcParser.parse(syncedText, offset: offset);

    final syncedSource = LyricsText.fromRow(row, LyricsTextKind.synced).source;
    return TrackLyrics(
      songId: row['song_id']! as String,
      plainSource: LyricsText.fromRow(row, LyricsTextKind.plain).source,
      syncedSource: syncedSource,
      syncedIsTranscribed:
          syncedSource == LyricsSource.generated &&
          TranscribedLyricsText.isTranscribed(syncedText),
      plainText: plainText,
      syncedLines: syncedLines,
      offset: offset,
      // Generated timing only: the plain text it was aligned to is shown
      // with it, so uncertain lines, section labels and repeat markers stay
      // visible without a time (owner decision, 2026-12-14).
      alignedText:
          row[LyricsTextKind.synced.sourceColumn] == LyricsSource.generated.name
          ? AlignedLyricsText.merge(
              plainText: plainText,
              syncedText: syncedText,
              syncedLineCount: syncedLines.length,
            )
          : null,
    );
  }

  static Duration _offset(Object? value) =>
      value is int && value.abs() <= _maxOffsetMs
      ? Duration(milliseconds: value)
      : Duration.zero;
}
