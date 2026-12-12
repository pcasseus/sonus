import 'package:sqflite/sqflite.dart';

import '../../../../core/database/database_tables.dart';
import '../../../../core/database/schema/sonus100_schema.dart';
import '../../domain/models/listening_record_missing.dart';

class PlaybackSessionDao {
  const PlaybackSessionDao(this.db);

  final DatabaseExecutor db;

  Future<void> insert(Map<String, Object?> row) async {
    await db.insert(DatabaseTables.playbackSessions, row);
  }

  /// The recording a session belongs to is set when it is created. Updates
  /// (listening time, position, end, account) never write it back, so a
  /// duplicate merge that repoints the session while it is open is kept
  /// (BUG-11 hardening).
  static const _recordingColumns = {
    'song_id',
    'artist_id',
    'album_id',
    'album_edition_id',
  };

  Future<void> update(Map<String, Object?> row) async {
    final id = row['id'] as String;

    final updated = await db.update(
      DatabaseTables.playbackSessions,
      {
        for (final MapEntry(:key, :value) in row.entries)
          if (!_recordingColumns.contains(key)) key: value,
      },
      where: 'id = ?',
      whereArgs: [id],
    );

    if (updated == 0) {
      throw ListeningRecordMissing('Playback session not found: $id');
    }
  }

  Future<Map<String, Object?>?> findById(String id) async {
    final rows = await db.query(
      DatabaseTables.playbackSessions,
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );

    return rows.isEmpty ? null : rows.single;
  }

  Future<List<Map<String, Object?>>> findByIds(Iterable<String> ids) async {
    final uniqueIds = ids.toSet().toList(growable: false);

    if (uniqueIds.isEmpty) {
      return const [];
    }

    final placeholders = List.filled(uniqueIds.length, '?').join(', ');

    return db.query(
      DatabaseTables.playbackSessions,
      where: 'id IN ($placeholders)',
      whereArgs: uniqueIds,
      orderBy: 'id ASC',
    );
  }

  Future<List<Map<String, Object?>>> findOpen() {
    return db.query(
      DatabaseTables.playbackSessions,
      where: 'ended_at IS NULL',
      orderBy: 'started_at ASC, id ASC',
    );
  }

  /// Sessions for listening statistics: those a Chart Administration
  /// session removal in force excludes are left out, unless
  /// [includeRemoved] (account attachment, which must see every session).
  Future<List<Map<String, Object?>>> findAll({
    DateTime? startedAtOrAfter,
    DateTime? startedBefore,
    bool includeRemoved = false,
  }) async {
    final clauses = <String>[
      if (!includeRemoved)
        Sonus100Schema.countedSession('${DatabaseTables.playbackSessions}.id'),
    ];
    final args = <Object?>[];

    if (startedAtOrAfter != null) {
      clauses.add('started_at >= ?');
      args.add(startedAtOrAfter.toUtc().toIso8601String());
    }

    if (startedBefore != null) {
      clauses.add('started_at < ?');
      args.add(startedBefore.toUtc().toIso8601String());
    }

    return db.query(
      DatabaseTables.playbackSessions,
      where: clauses.isEmpty ? null : clauses.join(' AND '),
      whereArgs: args.isEmpty ? null : args,
      orderBy: 'started_at ASC, id ASC',
    );
  }

  Future<List<Map<String, Object?>>> findHistoryPage({
    DateTime? startedAtOrAfter,
    DateTime? startedBefore,
    DateTime? cursorStartedAt,
    String? cursorSessionId,
    required int limit,
  }) async {
    if (limit <= 0) {
      throw ArgumentError.value(limit, 'limit', 'Must be greater than zero.');
    }

    if ((cursorStartedAt == null) != (cursorSessionId == null)) {
      throw ArgumentError(
        'History cursor requires both startedAt and sessionId.',
      );
    }

    // A removed stream is no longer in the listening history.
    final clauses = <String>[
      Sonus100Schema.countedSession('${DatabaseTables.playbackSessions}.id'),
    ];
    final args = <Object?>[];

    if (startedAtOrAfter != null) {
      clauses.add('started_at >= ?');
      args.add(startedAtOrAfter.toUtc().toIso8601String());
    }

    if (startedBefore != null) {
      clauses.add('started_at < ?');
      args.add(startedBefore.toUtc().toIso8601String());
    }

    if (cursorStartedAt != null && cursorSessionId != null) {
      final cursorTime = cursorStartedAt.toUtc().toIso8601String();

      clauses.add('(started_at < ? OR (started_at = ? AND id < ?))');

      args.add(cursorTime);
      args.add(cursorTime);
      args.add(cursorSessionId);
    }

    return db.query(
      DatabaseTables.playbackSessions,
      where: clauses.isEmpty ? null : clauses.join(' AND '),
      whereArgs: args.isEmpty ? null : args,
      orderBy: 'started_at DESC, id DESC',
      limit: limit,
    );
  }
}
