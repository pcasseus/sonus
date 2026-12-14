import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../../../core/database/app_database.dart';
import '../../../core/database/database_tables.dart';
import '../domain/audio_edit.dart';
import '../domain/song_mark.dart';
import '../domain/studio_repositories.dart';

/// Song Highlights in `song_marks` (schema v56). Writes go through
/// [AppDatabase.transaction], so they wait for a restore like every other
/// write; nothing is synced.
class SqliteSongMarkRepository implements SongMarkRepository {
  SqliteSongMarkRepository(
    this._database, {
    String Function()? generateId,
    DateTime Function()? now,
  }) : _generateId = generateId ?? _newId,
       _now = now ?? DateTime.now;

  final AppDatabase _database;
  final String Function() _generateId;
  final DateTime Function() _now;

  static const _table = DatabaseTables.songMarks;
  static const _flag = 'is_preferred_preview';

  static String _newId() => 'mark_${const Uuid().v4()}';

  @override
  Future<List<SongMark>> forSong(String songId) async {
    final db = await _database.database;
    return [
      for (final row in await db.query(
        _table,
        where: 'song_id = ? AND deleted_at IS NULL',
        whereArgs: [songId],
        orderBy: 'sort_order IS NULL, sort_order, start_ms, created_at, id',
      ))
        SongMark.fromRow(row),
    ];
  }

  @override
  Future<Map<String, int>> liveCounts() => _liveCounts(_database, _table);

  @override
  Future<SongMark> create(
    String songId,
    SongMarkDraft draft, {
    int? durationMs,
  }) async {
    _check(draft.problems(durationMs: durationMs));
    final id = _generateId();
    final stamp = _stamp(_now);
    return _database.transaction((txn) async {
      if (draft.isPreferredPreview) {
        await _clearFlag(txn, _table, _flag, songId, stamp);
      }
      await txn.insert(_table, {
        'id': id,
        'song_id': songId,
        ..._values(draft),
        'created_at': stamp,
        'updated_at': stamp,
      }, conflictAlgorithm: ConflictAlgorithm.abort);
      return SongMark.fromRow(await _row(txn, _table, id));
    });
  }

  @override
  Future<SongMark> update(
    String id,
    SongMarkDraft draft, {
    int? durationMs,
  }) async {
    _check(draft.problems(durationMs: durationMs));
    final stamp = _stamp(_now);
    return _database.transaction((txn) async {
      final current = SongMark.fromRow(await _row(txn, _table, id));
      if (current.deletedAt != null) {
        throw StateError('Song Highlight $id was removed.');
      }
      if (draft.isPreferredPreview) {
        await _clearFlag(txn, _table, _flag, current.songId, stamp);
      }
      await txn.update(
        _table,
        {..._values(draft), 'updated_at': stamp},
        where: 'id = ?',
        whereArgs: [id],
      );
      return SongMark.fromRow(await _row(txn, _table, id));
    });
  }

  @override
  Future<void> delete(String id) =>
      _softDelete(_database, _table, id, _now, {_flag: 0});

  static Map<String, Object?> _values(SongMarkDraft draft) => {
    'start_ms': draft.startMs,
    'end_ms': draft.endMs,
    'title': draft.storedTitle,
    'note': draft.storedNote,
    _flag: draft.isPreferredPreview ? 1 : 0,
  };
}

/// Audio Edits in `audio_edits` (schema v56). Metadata only: nothing here
/// reads or writes an audio file. Writes go through
/// [AppDatabase.transaction]; nothing is synced.
class SqliteAudioEditRepository implements AudioEditRepository {
  SqliteAudioEditRepository(
    this._database, {
    String Function()? generateId,
    DateTime Function()? now,
  }) : _generateId = generateId ?? _newId,
       _now = now ?? DateTime.now;

  final AppDatabase _database;
  final String Function() _generateId;
  final DateTime Function() _now;

  static const _table = DatabaseTables.audioEdits;
  static const _flag = 'is_default';

  static String _newId() => 'edit_${const Uuid().v4()}';

  @override
  Future<List<AudioEdit>> forSong(String songId) async {
    final db = await _database.database;
    return [
      for (final row in await db.query(
        _table,
        where: 'song_id = ? AND deleted_at IS NULL',
        whereArgs: [songId],
        orderBy: 'created_at, id',
      ))
        AudioEdit.fromRow(row),
    ];
  }

  @override
  Future<Map<String, int>> liveCounts() => _liveCounts(_database, _table);

  @override
  Future<AudioEdit> create(
    String songId,
    AudioEditDraft draft, {
    required String? sourceSignature,
    int? durationMs,
  }) async {
    _check(draft.problems(durationMs: durationMs));
    final id = _generateId();
    final stamp = _stamp(_now);
    return _database.transaction((txn) async {
      if (draft.isDefault) {
        await _clearFlag(txn, _table, _flag, songId, stamp);
      }
      await txn.insert(_table, {
        'id': id,
        'song_id': songId,
        ..._values(draft),
        'source_signature': sourceSignature == null || sourceSignature.isEmpty
            ? null
            : sourceSignature,
        'created_at': stamp,
        'updated_at': stamp,
      }, conflictAlgorithm: ConflictAlgorithm.abort);
      return AudioEdit.fromRow(await _row(txn, _table, id));
    });
  }

  @override
  Future<AudioEdit> update(
    String id,
    AudioEditDraft draft, {
    int? durationMs,
  }) async {
    _check(draft.problems(durationMs: durationMs));
    final stamp = _stamp(_now);
    return _database.transaction((txn) async {
      final current = AudioEdit.fromRow(await _row(txn, _table, id));
      if (current.deletedAt != null) {
        throw StateError('Audio Edit $id was removed.');
      }
      if (draft.isDefault) {
        await _clearFlag(txn, _table, _flag, current.songId, stamp);
      }
      await txn.update(
        _table,
        {..._values(draft), 'updated_at': stamp},
        where: 'id = ?',
        whereArgs: [id],
      );
      return AudioEdit.fromRow(await _row(txn, _table, id));
    });
  }

  @override
  Future<void> setDefault(String songId, String? editId) {
    final stamp = _stamp(_now);
    return _database.transaction((txn) async {
      if (editId != null) {
        final edit = AudioEdit.fromRow(await _row(txn, _table, editId));
        if (edit.songId != songId || edit.deletedAt != null) {
          throw StateError('Audio Edit $editId is not a live edit of $songId.');
        }
        if (edit.isDefault) return;
      }
      await _clearFlag(txn, _table, _flag, songId, stamp);
      if (editId != null) {
        await txn.update(
          _table,
          {_flag: 1, 'updated_at': stamp},
          where: 'id = ?',
          whereArgs: [editId],
        );
      }
    });
  }

  @override
  Future<void> delete(String id) =>
      _softDelete(_database, _table, id, _now, {_flag: 0});

  static Map<String, Object?> _values(AudioEditDraft draft) => {
    'name': draft.name.trim(),
    'start_ms': draft.startMs,
    'end_ms': draft.endMs,
    'fade_in_ms': draft.fadeInMs,
    'fade_out_ms': draft.fadeOutMs,
    'fade_in_curve': draft.fadeInCurve.key,
    'fade_out_curve': draft.fadeOutCurve.key,
    'gain_db': draft.gainDb,
    _flag: draft.isDefault ? 1 : 0,
  };
}

/// The library's songs for Audio Lab, read-only.
class SqliteStudioSongDirectory implements StudioSongDirectory {
  SqliteStudioSongDirectory(this._database);

  final AppDatabase _database;

  static const _select =
      'SELECT s.id AS id, s.title AS title, '
      "COALESCE(a.name, '') AS artist_name, "
      's.duration_seconds AS duration_seconds '
      'FROM ${DatabaseTables.songs} s '
      'LEFT JOIN ${DatabaseTables.artists} a ON a.id = s.artist_id';

  @override
  Future<List<StudioSong>> songs() async {
    final db = await _database.database;
    return [
      for (final row in await db.rawQuery(
        '$_select ORDER BY s.canonical_title, s.title, s.id',
      ))
        _song(row),
    ];
  }

  @override
  Future<StudioSong?> song(String songId) async {
    final db = await _database.database;
    final rows = await db.rawQuery('$_select WHERE s.id = ?', [songId]);
    return rows.isEmpty ? null : _song(rows.single);
  }

  @override
  Future<Set<String>> currentSignatures(String songId) async {
    final db = await _database.database;
    return {
      for (final row in await db.query(
        DatabaseTables.mediaFileBindings,
        columns: ['audio_signature'],
        where:
            "song_id = ? AND audio_signature IS NOT NULL "
            "AND audio_signature <> ''",
        whereArgs: [songId],
      ))
        row['audio_signature']! as String,
    };
  }

  @override
  Future<String?> primarySignature(String songId) async {
    final db = await _database.database;
    final rows = await db.query(
      DatabaseTables.mediaFileBindings,
      columns: ['audio_signature'],
      where: 'song_id = ?',
      whereArgs: [songId],
      orderBy: 'is_available DESC, last_seen_at DESC, updated_at DESC, id',
      limit: 1,
    );
    final signature = rows.isEmpty
        ? null
        : rows.single['audio_signature'] as String?;
    return signature == null || signature.isEmpty ? null : signature;
  }

  static StudioSong _song(Map<String, Object?> row) {
    final seconds = row['duration_seconds'] as int? ?? 0;
    return StudioSong(
      id: row['id']! as String,
      title: row['title']! as String,
      artistName: row['artist_name']! as String,
      durationMs: seconds > 0 ? seconds * 1000 : null,
    );
  }
}

void _check(List<String> problems) {
  if (problems.isNotEmpty) throw StudioValidationException(problems);
}

String _stamp(DateTime Function() now) => now().toUtc().toIso8601String();

Future<Map<String, Object?>> _row(
  DatabaseExecutor db,
  String table,
  String id,
) async {
  final rows = await db.query(table, where: 'id = ?', whereArgs: [id]);
  if (rows.isEmpty) throw StateError('No $table row $id.');
  return rows.single;
}

Future<void> _clearFlag(
  DatabaseExecutor db,
  String table,
  String flag,
  String songId,
  String stamp,
) => db.update(
  table,
  {flag: 0, 'updated_at': stamp},
  where: 'song_id = ? AND $flag = 1',
  whereArgs: [songId],
);

Future<Map<String, int>> _liveCounts(AppDatabase database, String table) async {
  final db = await database.database;
  return {
    for (final row in await db.rawQuery(
      'SELECT song_id, COUNT(*) AS n FROM $table '
      'WHERE deleted_at IS NULL GROUP BY song_id',
    ))
      row['song_id']! as String: row['n']! as int,
  };
}

Future<void> _softDelete(
  AppDatabase database,
  String table,
  String id,
  DateTime Function() now,
  Map<String, Object?> clear,
) {
  final stamp = _stamp(now);
  return database.transaction(
    (txn) => txn.update(
      table,
      {...clear, 'deleted_at': stamp, 'updated_at': stamp},
      where: 'id = ? AND deleted_at IS NULL',
      whereArgs: [id],
    ),
  );
}
