// CHART-ADMIN PHASE 1: synthetic library rows and listening (never real
// data) for the correction guard, impact preview and review renders.
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:sonus_next/core/database/database_tables.dart';

/// Writes a library song (with its artist, album and edition, once each)
/// and [count] qualified plays of it, a minute apart from [fromLocal].
/// Ids: `song-<song>`, `artist-<artist>`, `album-<album>`; plays and
/// sessions are numbered from [next] (returns the play ids).
class SyntheticListening {
  SyntheticListening(this.db);

  final DatabaseExecutor db;
  int _number = 0;
  final Set<String> _made = {};

  Future<List<String>> listen({
    required String song,
    required String artist,
    required String album,
    required DateTime fromLocal,
    required int count,
    String? songTitle,
    String? artistName,
    String? albumTitle,
  }) async {
    final made = DateTime.utc(2026, 9, 1).toIso8601String();
    final title = songTitle ?? 'Synthetic $song';
    final name = artistName ?? 'Synthetic Artist $artist';
    final release = albumTitle ?? 'Synthetic Album $album';
    Future<void> once(String key, String table, Map<String, Object?> row) async {
      if (!_made.add(key)) return;
      await db.insert(table, row);
    }

    await once('artist-$artist', DatabaseTables.artists, {
      'id': 'artist-$artist',
      'name': name,
      'canonical_name': name.toLowerCase(),
      'created_at': made,
      'updated_at': made,
    });
    await once('album-$album', DatabaseTables.albums, {
      'id': 'album-$album',
      'artist_id': 'artist-$artist',
      'title': release,
      'canonical_title': release.toLowerCase(),
      'created_at': made,
      'updated_at': made,
    });
    await once('edition-$album', DatabaseTables.albumEditions, {
      'id': 'edition-$album',
      'album_id': 'album-$album',
      'title': release,
      'type': 'standard',
      'is_primary': 1,
      'created_at': made,
      'updated_at': made,
    });
    await once('song-$song', DatabaseTables.songs, {
      'id': 'song-$song',
      'artist_id': 'artist-$artist',
      'album_id': 'album-$album',
      'album_edition_id': 'edition-$album',
      'title': title,
      'canonical_title': title.toLowerCase(),
      'track_number': 1,
      'duration_seconds': 180,
      'is_single': 0,
      'featured_artists': '[]',
      'created_at': made,
      'updated_at': made,
    });
    final ids = <String>[];
    for (var i = 0; i < count; i++) {
      final n = ++_number;
      final at = fromLocal.add(Duration(minutes: i)).toUtc().toIso8601String();
      await db.insert(DatabaseTables.playbackSessions, {
        'id': 'session-$n',
        'song_id': 'song-$song',
        'artist_id': 'artist-$artist',
        'album_id': 'album-$album',
        'album_edition_id': 'edition-$album',
        'song_title': title,
        'artist_name': name,
        'album_title': release,
        'album_edition_title': release,
        'started_at': at,
        'ended_at': at,
        'listened_duration_ms': 60000,
        'track_duration_ms': 180000,
        'final_position_ms': 60000,
        'end_reason': 'completed',
        'source_context': 'library',
        'created_at': at,
        'updated_at': at,
      });
      await db.insert(DatabaseTables.qualifiedPlays, {
        'id': 'play-$n',
        'playback_session_id': 'session-$n',
        'song_id': 'song-$song',
        'artist_id': 'artist-$artist',
        'album_id': 'album-$album',
        'album_edition_id': 'edition-$album',
        'qualified_at': at,
        'listened_duration_ms': 60000,
        'track_duration_ms': 180000,
        'created_at': at,
      });
      ids.add('play-$n');
    }
    return ids;
  }
}
