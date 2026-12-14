import 'package:sonus_next/features/player/data/mappers/track_lyrics_row_mapper.dart';
import 'package:sonus_next/features/player/domain/models/track_lyrics.dart';
import 'package:sonus_next/features/player/domain/repositories/lyrics_editing_repository.dart';
import 'package:sonus_next/features/player/domain/repositories/track_lyrics_repository.dart';

/// Stored lyrics rows read through the real row mapper, so a saved offset
/// or text reaches the page exactly as it would from the database.
class LyricsRowStore implements TrackLyricsRepository, LyricsEditingRepository {
  final rows = <String, Map<String, Object?>>{};
  final offsets = <Duration>[];
  bool failOffsets = false;

  @override
  Future<TrackLyrics?> getBySongId(String songId) async {
    final row = rows[songId];
    return row == null ? null : TrackLyricsRowMapper.fromRow(row);
  }

  @override
  Future<void> setOffset(String songId, Duration offset) async {
    if (failOffsets) throw StateError('write failed');
    offsets.add(offset);
    rows.putIfAbsent(songId, () => {'song_id': songId})['offset_ms'] =
        offset.inMilliseconds;
  }
}
