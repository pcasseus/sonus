import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:sonus_next/core/database/database_tables.dart';

/// Inserts a playback session and its qualified play for [songId] at [at];
/// returns the play id. [number] keeps ids unique within a database.
Future<String> insertQualifiedPlay(
  DatabaseExecutor db, {
  required String songId,
  required DateTime at,
  required int number,
  String songTitle = 'Song',
  String artistName = 'Artist',
}) async {
  final stamp = at.toUtc().toIso8601String();
  await db.insert(DatabaseTables.playbackSessions, {
    'id': 'session-$number',
    'song_id': songId,
    'artist_id': 'artist',
    'album_id': 'album',
    'album_edition_id': 'edition',
    'song_title': songTitle,
    'artist_name': artistName,
    'album_title': 'Album',
    'album_edition_title': 'Album',
    'started_at': stamp,
    'ended_at': stamp,
    'listened_duration_ms': 60000,
    'track_duration_ms': 180000,
    'final_position_ms': 60000,
    'end_reason': 'completed',
    'source_context': 'library',
    'created_at': stamp,
    'updated_at': stamp,
  });
  await db.insert(DatabaseTables.qualifiedPlays, {
    'id': 'play-$number',
    'playback_session_id': 'session-$number',
    'song_id': songId,
    'artist_id': 'artist',
    'album_id': 'album',
    'album_edition_id': 'edition',
    'qualified_at': stamp,
    'listened_duration_ms': 60000,
    'track_duration_ms': 180000,
    'created_at': stamp,
  });
  return 'play-$number';
}
