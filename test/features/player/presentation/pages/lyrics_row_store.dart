import 'package:sonus_next/core/lyrics/lyrics_provenance.dart';
import 'package:sonus_next/features/player/data/mappers/track_lyrics_row_mapper.dart';
import 'package:sonus_next/features/player/domain/models/editable_lyrics.dart';
import 'package:sonus_next/features/player/domain/models/track_lyrics.dart';
import 'package:sonus_next/features/player/domain/repositories/lyrics_editing_repository.dart';
import 'package:sonus_next/features/player/domain/repositories/track_lyrics_repository.dart';

/// Stored lyrics rows read through the real row mapper, so a saved offset
/// or text reaches the page exactly as it would from the database.
class LyricsRowStore implements TrackLyricsRepository, LyricsEditingRepository {
  final rows = <String, Map<String, Object?>>{};
  final offsets = <Duration>[];
  final saved = <(LyricsTextKind, String?)>[];
  bool failOffsets = false;
  bool failSaves = false;

  @override
  Future<TrackLyrics?> getBySongId(String songId) async {
    final row = rows[songId];
    return row == null ? null : TrackLyricsRowMapper.fromRow(row);
  }

  @override
  Future<EditableLyrics> read(String songId) async {
    final row = rows[songId] ?? const {};
    return EditableLyrics(
      plain: row['plain_text'] as String?,
      synced: row['synced_text'] as String?,
    );
  }

  @override
  Future<void> saveText(
    String songId,
    LyricsTextKind kind,
    String? text,
  ) async {
    if (failSaves) throw StateError('write failed');
    saved.add((kind, text));
    rows.putIfAbsent(songId, () => {'song_id': songId})
      ..[kind.textColumn] = text
      ..[kind.sourceColumn] = LyricsSource.user.name;
  }

  @override
  Future<void> setOffset(String songId, Duration offset) async {
    if (failOffsets) throw StateError('write failed');
    offsets.add(offset);
    rows.putIfAbsent(songId, () => {'song_id': songId})['offset_ms'] =
        offset.inMilliseconds;
  }
}
