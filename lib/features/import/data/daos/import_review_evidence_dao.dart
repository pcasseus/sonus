import 'package:sqflite/sqflite.dart';

import '../../../../core/database/database_tables.dart';
import '../../../library/data/mappers/metadata_field_state_row_mapper.dart';
import '../../../library/domain/metadata/metadata_field_state.dart';
import '../../../library/domain/metadata/metadata_fields.dart';
import '../../domain/models/import_review_evidence.dart';

/// Reads the current library values and provenance that import review
/// reconciliation judges reasons against. Read-only.
class ImportReviewEvidenceDao {
  const ImportReviewEvidenceDao(this.db);

  final DatabaseExecutor db;

  /// The song fields whose provenance can answer a review reason.
  static const List<String> songFields = [
    MetadataFields.songTitle,
    MetadataFields.songArtist,
    MetadataFields.songArtistCredits,
    MetadataFields.songAlbum,
    MetadataFields.songAlbumEdition,
  ];

  /// Evidence for one song, or null when the song no longer exists.
  Future<ImportReviewEvidence?> findBySongId(String songId) async {
    final rows = await db.rawQuery(
      '''
      ${_valuesSelect()}
      WHERE s.id = ?
      LIMIT 1
      ''',
      [songId],
    );

    if (rows.isEmpty) {
      return null;
    }

    final row = rows.single;
    final states = await db.rawQuery(
      '''
      SELECT * FROM ${DatabaseTables.metadataFieldStates}
      WHERE (entity_type = 'song' AND entity_id = ?
             AND field_name IN (${_placeholders(songFields.length)}))
         OR (entity_type = 'artist' AND entity_id = ? AND field_name = ?)
         OR (entity_type = 'album' AND entity_id = ? AND field_name = ?)
      ''',
      [
        songId,
        ...songFields,
        row['artist_id'],
        MetadataFields.artistName,
        row['album_id'],
        MetadataFields.albumTitle,
      ],
    );

    return _evidence(row, _StateIndex(states));
  }

  /// Evidence for every song with an unresolved review, by song id, in two
  /// queries however long the queue is.
  Future<Map<String, ImportReviewEvidence>> findForUnresolvedReviews() async {
    final rows = await db.rawQuery('''
      ${_valuesSelect()}
      JOIN ${DatabaseTables.songImportReviews} r ON r.song_id = s.id
      WHERE r.resolved_at IS NULL
      ''');

    if (rows.isEmpty) {
      return const {};
    }

    // One indexed lookup per kind of field; UNION drops the repeats of an
    // artist or album shared by several songs.
    const unresolved =
        'JOIN ${DatabaseTables.songImportReviews} r ON r.song_id = s.id '
        'WHERE r.resolved_at IS NULL';
    final states = await db.rawQuery(
      '''
      SELECT m.* FROM ${DatabaseTables.songs} s
      JOIN ${DatabaseTables.metadataFieldStates} m
        ON m.entity_type = 'song' AND m.entity_id = s.id
       AND m.field_name IN (${_placeholders(songFields.length)})
      $unresolved
      UNION
      SELECT m.* FROM ${DatabaseTables.songs} s
      JOIN ${DatabaseTables.metadataFieldStates} m
        ON m.entity_type = 'artist' AND m.entity_id = s.artist_id
       AND m.field_name = ?
      $unresolved
      UNION
      SELECT m.* FROM ${DatabaseTables.songs} s
      JOIN ${DatabaseTables.metadataFieldStates} m
        ON m.entity_type = 'album' AND m.entity_id = s.album_id
       AND m.field_name = ?
      $unresolved
      ''',
      [...songFields, MetadataFields.artistName, MetadataFields.albumTitle],
    );
    final index = _StateIndex(states);

    return {
      for (final row in rows) row['song_id']! as String: _evidence(row, index),
    };
  }

  static String _valuesSelect() =>
      '''
      SELECT s.id AS song_id,
             s.title AS song_title,
             s.artist_id AS artist_id,
             s.album_id AS album_id,
             s.track_number AS track_number,
             s.duration_seconds AS duration_seconds,
             a.name AS artist_name,
             al.title AS album_title
      FROM ${DatabaseTables.songs} s
      LEFT JOIN ${DatabaseTables.artists} a ON a.id = s.artist_id
      LEFT JOIN ${DatabaseTables.albums} al ON al.id = s.album_id
      ''';

  static String _placeholders(int count) => List.filled(count, '?').join(', ');

  static ImportReviewEvidence _evidence(
    Map<String, Object?> row,
    _StateIndex states,
  ) {
    final songId = row['song_id']! as String;

    return ImportReviewEvidence(
      songTitle: row['song_title'] as String?,
      artistId: row['artist_id'] as String?,
      albumId: row['album_id'] as String?,
      trackNumber: row['track_number'] as int?,
      durationSeconds: row['duration_seconds'] as int?,
      artistName: row['artist_name'] as String?,
      albumTitle: row['album_title'] as String?,
      songFieldStates: {
        for (final field in songFields)
          field: ?states.get(MetadataEntityType.song, songId, field),
      },
      artistNameState: states.get(
        MetadataEntityType.artist,
        row['artist_id']! as String,
        MetadataFields.artistName,
      ),
      albumTitleState: states.get(
        MetadataEntityType.album,
        row['album_id']! as String,
        MetadataFields.albumTitle,
      ),
    );
  }
}

class _StateIndex {
  _StateIndex(List<Map<String, Object?>> rows) {
    for (final row in rows) {
      final state = MetadataFieldStateRowMapper.fromRow(row);
      _states[_key(state.entityType, state.entityId, state.fieldName)] = state;
    }
  }

  final Map<String, MetadataFieldState> _states = {};

  MetadataFieldState? get(
    MetadataEntityType type,
    String entityId,
    String fieldName,
  ) => _states[_key(type, entityId, fieldName)];

  static String _key(MetadataEntityType type, String id, String field) =>
      '${type.name}\u0000$id\u0000$field';
}
