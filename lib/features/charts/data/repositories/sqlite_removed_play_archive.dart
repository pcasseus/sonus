import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/database/database_tables.dart';
import '../../../analytics/domain/entities/qualified_play.dart';
import '../../domain/corrections/removed_play_archive.dart';
import '../services/removed_stream_purge.dart';

/// [RemovedPlayArchive] over the correction ledger's audit rows and the
/// purge's journal records (see [RemovedStreamPurge.playsSummary]); removals purged before
/// plays were recorded use the song's current ids, when it is stored.
class SqliteRemovedPlayArchive implements RemovedPlayArchive {
  const SqliteRemovedPlayArchive(this._database);

  final AppDatabase _database;

  /// SQLite's bound-parameter limit, with room to spare.
  static const _chunk = 500;

  @override
  Future<RemovedPlayReadBack> readBack(Set<String> playIds) async {
    if (playIds.isEmpty) return RemovedPlayReadBack.none;
    final db = await _database.database;
    final audit = await _audit(db, playIds);
    final recorded = await _recorded(db, {
      for (final row in audit.values) row.correctionId,
    });
    final songs = await _songs(db, {
      for (final row in audit.values)
        if (!recorded.containsKey(row.playId)) row.songId,
    });

    final plays = <QualifiedPlay>[];
    DateTime? unresolvedBefore;
    void unresolved(DateTime removedAtUtc) {
      if (unresolvedBefore == null || removedAtUtc.isAfter(unresolvedBefore!)) {
        unresolvedBefore = removedAtUtc;
      }
    }

    for (final id in playIds) {
      final row = audit[id];
      if (row == null) continue; // Not a removed play: nothing to rebuild.
      final ids = recorded[id] ?? songs[row.songId];
      if (ids == null) {
        unresolved(row.removedAtUtc);
        continue;
      }
      plays.add(
        QualifiedPlay(
          id: id,
          // The session is gone; the replay never reads it.
          playbackSessionId: ids.sessionId ?? '',
          songId: row.songId,
          artistId: ids.artistId,
          albumId: ids.albumId,
          albumEditionId: ids.albumEditionId,
          qualifiedAt: row.qualifiedAtUtc,
          listenedDuration: Duration.zero,
          trackDuration: Duration.zero,
          createdAt: row.qualifiedAtUtc,
        ),
      );
    }
    return RemovedPlayReadBack(
      plays: List.unmodifiable(plays),
      unresolvedBeforeUtc: unresolvedBefore,
    );
  }

  /// Each removed play's audit row, from the latest removal naming it.
  static Future<Map<String, _AuditRow>> _audit(
    DatabaseExecutor db,
    Set<String> playIds,
  ) async {
    final out = <String, _AuditRow>{};
    for (final chunk in _chunks(playIds)) {
      final rows = await db.rawQuery(
        'SELECT cp.play_id, cp.song_id, cp.qualified_at, c.id, '
        'c.created_at_utc FROM ${DatabaseTables.chartCorrectionPlays} cp '
        'JOIN ${DatabaseTables.chartCorrections} c '
        'ON c.id = cp.correction_id '
        "WHERE c.kind = 'removeSessions' AND cp.play_id IN "
        '(${List.filled(chunk.length, '?').join(', ')}) '
        'ORDER BY c.created_at_utc, c.id',
        chunk,
      );
      for (final row in rows) {
        final playId = row['play_id']! as String;
        out[playId] = _AuditRow(
          playId: playId,
          songId: row['song_id']! as String,
          qualifiedAtUtc: DateTime.parse(
            row['qualified_at']! as String,
          ).toUtc(),
          correctionId: row['id']! as String,
          removedAtUtc: DateTime.parse(
            row['created_at_utc']! as String,
          ).toUtc(),
        );
      }
    }
    return out;
  }

  /// The ids each play was counted under, as its purge recorded them.
  static Future<Map<String, RemovedPlayIds>> _recorded(
    DatabaseExecutor db,
    Set<String> correctionIds,
  ) async {
    final out = <String, RemovedPlayIds>{};
    final operations = {
      for (final id in correctionIds) RemovedStreamPurge.operationFor(id),
    };
    for (final chunk in _chunks(operations)) {
      final rows = await db.query(
        DatabaseTables.libraryDeletionJournal,
        columns: ['summary'],
        where:
            'target_type = ? AND id IN '
            '(${List.filled(chunk.length, '?').join(', ')})',
        whereArgs: [RemovedStreamPurge.targetType, ...chunk],
      );
      for (final row in rows) {
        final plays = RemovedStreamPurge.playsIn(
          jsonDecode(row['summary']! as String),
        );
        out.addAll(plays);
      }
    }
    return out;
  }

  /// The current ids of the songs still stored.
  static Future<Map<String, RemovedPlayIds>> _songs(
    DatabaseExecutor db,
    Set<String> songIds,
  ) async {
    final out = <String, RemovedPlayIds>{};
    for (final chunk in _chunks(songIds)) {
      final rows = await db.query(
        DatabaseTables.songs,
        columns: ['id', 'artist_id', 'album_id', 'album_edition_id'],
        where: 'id IN (${List.filled(chunk.length, '?').join(', ')})',
        whereArgs: chunk,
      );
      for (final row in rows) {
        final (artist, album, edition) = (
          row['artist_id'],
          row['album_id'],
          row['album_edition_id'],
        );
        if (artist is! String || album is! String || edition is! String) {
          continue;
        }
        out[row['id']! as String] = RemovedPlayIds(
          artistId: artist,
          albumId: album,
          albumEditionId: edition,
        );
      }
    }
    return out;
  }

  static Iterable<List<String>> _chunks(Set<String> ids) sync* {
    final all = ids.toList();
    for (var i = 0; i < all.length; i += _chunk) {
      yield all.sublist(i, i + _chunk > all.length ? all.length : i + _chunk);
    }
  }
}

class _AuditRow {
  const _AuditRow({
    required this.playId,
    required this.songId,
    required this.qualifiedAtUtc,
    required this.correctionId,
    required this.removedAtUtc,
  });

  final String playId;
  final String songId;
  final DateTime qualifiedAtUtc;
  final String correctionId;
  final DateTime removedAtUtc;
}
