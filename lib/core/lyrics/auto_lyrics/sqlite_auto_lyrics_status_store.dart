import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:sqflite/sqflite.dart';

import '../../database/app_database.dart';
import '../../database/database_tables.dart';
import '../lyrics_provenance.dart';
import '../sqlite_lyrics_provenance_store.dart';
import 'auto_lyrics_detection.dart';
import 'auto_lyrics_status.dart';
import 'missing_lyrics_detector.dart';

/// What one detection pass changed.
class AutoLyricsDetectionSummary {
  const AutoLyricsDetectionSummary({
    this.examined = 0,
    this.recorded = 0,
    this.updated = 0,
    this.cleared = 0,
  });

  /// Songs looked at.
  final int examined;

  /// Songs newly recorded as missing lyrics (`none`).
  final int recorded;

  /// Waiting songs whose need changed.
  final int updated;

  /// Waiting songs that no longer miss anything (their row was removed).
  final int cleared;

  AutoLyricsDetectionSummary operator +(AutoLyricsDetectionSummary other) =>
      AutoLyricsDetectionSummary(
        examined: examined + other.examined,
        recorded: recorded + other.recorded,
        updated: updated + other.updated,
        cleared: cleared + other.cleared,
      );
}

/// One page of [SqliteAutoLyricsStatusStore.detectPage].
class AutoLyricsDetectionPage {
  const AutoLyricsDetectionPage({
    required this.lastSongId,
    required this.songs,
    required this.summary,
  });

  /// The last song examined; null when there were none left.
  final String? lastSongId;
  final int songs;
  final AutoLyricsDetectionSummary summary;
}

/// The audio file AutoLyrics would read for a song: the newest available
/// media binding, as the alignment and transcription jobs choose it.
class AutoLyricsAudioBinding {
  const AutoLyricsAudioBinding({required this.path, this.signature});

  final String path;
  final String? signature;
}

/// The `auto_lyrics_status` table (Sonus 1.7 AutoLyrics, AL1). Writes go
/// through [AppDatabase.transaction], so they wait for a restore.
class SqliteAutoLyricsStatusStore implements MissingLyricsDetection {
  SqliteAutoLyricsStatusStore({
    required this.appDatabase,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final AppDatabase appDatabase;
  final DateTime Function() _now;

  static const _table = DatabaseTables.autoLyricsStatus;

  /// The SHA-256 of [text] as UTF-8: identifies the plain text a result
  /// timed (`source_text_hash`).
  static String textHash(String text) =>
      sha256.convert(utf8.encode(text)).toString();

  static Future<AutoLyricsStatus?> readIn(
    DatabaseExecutor db,
    String songId,
  ) async {
    final rows = await db.query(
      _table,
      where: 'song_id = ?',
      whereArgs: [songId],
      limit: 1,
    );
    return rows.isEmpty ? null : AutoLyricsStatus.fromRow(rows.single);
  }

  /// Inserts or replaces one status row.
  static Future<void> writeIn(DatabaseExecutor db, AutoLyricsStatus status) =>
      db.insert(
        _table,
        status.toRow(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

  Future<AutoLyricsStatus?> read(String songId) async =>
      readIn(await appDatabase.database, songId);

  /// Missing-lyrics detection for [songIds] (at import). Songs that do not
  /// exist are skipped.
  @override
  Future<AutoLyricsDetectionSummary> detect(Iterable<String> songIds) {
    final ids = songIds.toSet().toList();
    if (ids.isEmpty) return Future.value(const AutoLyricsDetectionSummary());
    return appDatabase.transaction((txn) async {
      var summary = const AutoLyricsDetectionSummary();
      for (final id in ids) {
        final song = await txn.query(
          DatabaseTables.songs,
          columns: ['id'],
          where: 'id = ?',
          whereArgs: [id],
          limit: 1,
        );
        if (song.isEmpty) continue;
        final lyrics = await txn.query(
          DatabaseTables.trackLyrics,
          where: 'song_id = ?',
          whereArgs: [id],
          limit: 1,
        );
        summary += await _detectOne(
          txn,
          id,
          lyrics.isEmpty ? null : lyrics.single,
        );
      }
      return summary;
    });
  }

  /// Missing-lyrics detection for the whole library, in one transaction.
  /// Reads lyrics rows only; no audio is touched.
  Future<AutoLyricsDetectionSummary> detectLibrary() =>
      appDatabase.transaction((txn) async {
        final lyrics = {
          for (final row in await txn.query(DatabaseTables.trackLyrics))
            row['song_id']: row,
        };
        var summary = const AutoLyricsDetectionSummary();
        for (final song in await txn.query(
          DatabaseTables.songs,
          columns: ['id'],
          orderBy: 'id',
        )) {
          final id = song['id']! as String;
          summary += await _detectOne(txn, id, lyrics[id]);
        }
        return summary;
      });

  /// Missing-lyrics detection for at most [limit] songs whose id sorts
  /// after [afterSongId] (from the first song when null), in id order and
  /// one transaction: one page of the resumable inventory scan
  /// ([AutoLyricsInventoryScan]). Reads lyrics rows only; no audio is
  /// touched. [AutoLyricsDetectionPage.lastSongId] is null when there were
  /// no more songs.
  Future<AutoLyricsDetectionPage> detectPage({
    required String? afterSongId,
    required int limit,
  }) {
    if (limit < 1) throw ArgumentError.value(limit, 'limit');
    return appDatabase.transaction((txn) async {
      final songs = [
        for (final row in await txn.query(
          DatabaseTables.songs,
          columns: ['id'],
          where: afterSongId == null ? null : 'id > ?',
          whereArgs: afterSongId == null ? null : [afterSongId],
          orderBy: 'id',
          limit: limit,
        ))
          row['id']! as String,
      ];
      if (songs.isEmpty) {
        return const AutoLyricsDetectionPage(
          lastSongId: null,
          songs: 0,
          summary: AutoLyricsDetectionSummary(),
        );
      }
      final lyrics = {
        for (final row in await txn.query(
          DatabaseTables.trackLyrics,
          where: 'song_id IN (${List.filled(songs.length, '?').join(', ')})',
          whereArgs: songs,
        ))
          row['song_id']: row,
      };
      var summary = const AutoLyricsDetectionSummary();
      for (final id in songs) {
        summary += await _detectOne(txn, id, lyrics[id]);
      }
      return AutoLyricsDetectionPage(
        lastSongId: songs.last,
        songs: songs.length,
        summary: summary,
      );
    });
  }

  Future<AutoLyricsDetectionSummary> _detectOne(
    DatabaseExecutor db,
    String songId,
    Map<String, Object?>? lyrics,
  ) => detectIn(db, songId, lyrics, _now().toUtc().toIso8601String());

  /// Records the need for one song inside [db]'s transaction. Outcomes
  /// (generated, withheld, failed, skipped) are kept as they are, so
  /// nothing is retried in a loop; a waiting song that no longer misses
  /// anything loses its row.
  static Future<AutoLyricsDetectionSummary> detectIn(
    DatabaseExecutor db,
    String songId,
    Map<String, Object?>? lyrics,
    String stamp,
  ) async {
    final need = MissingLyricsDetector.needFor(lyrics);
    final existing = await readIn(db, songId);
    if (existing != null && existing.state.isOutcome) {
      return const AutoLyricsDetectionSummary(examined: 1);
    }
    if (need == null) {
      if (existing == null) {
        return const AutoLyricsDetectionSummary(examined: 1);
      }
      await db.delete(_table, where: 'song_id = ?', whereArgs: [songId]);
      return const AutoLyricsDetectionSummary(examined: 1, cleared: 1);
    }
    if (existing == null) {
      // A row this version cannot read is replaced, never guessed.
      await writeIn(
        db,
        AutoLyricsStatus(
          songId: songId,
          state: AutoLyricsState.none,
          need: need,
          detectedAt: stamp,
          updatedAt: stamp,
        ),
      );
      return const AutoLyricsDetectionSummary(examined: 1, recorded: 1);
    }
    if (existing.need == need) {
      return const AutoLyricsDetectionSummary(examined: 1);
    }
    await db.update(
      _table,
      {'need': need.name, 'updated_at': stamp},
      where: 'song_id = ?',
      whereArgs: [songId],
    );
    return const AutoLyricsDetectionSummary(examined: 1, updated: 1);
  }

  /// Queues a song that was detected as missing lyrics (`none` to
  /// `pending`). False when it is not waiting.
  Future<bool> markPending(String songId) =>
      appDatabase.transaction((txn) async {
        final count = await txn.update(
          _table,
          {
            'state': AutoLyricsState.pending.name,
            'updated_at': _now().toUtc().toIso8601String(),
          },
          where: 'song_id = ? AND state = ?',
          whereArgs: [songId, AutoLyricsState.none.name],
        );
        return count > 0;
      });

  /// Returns a queued song to waiting (`pending` to `none`), as when all
  /// AutoLyrics work is stopped: no outcome is recorded, so the song can be
  /// queued again later. False when it was not queued.
  Future<bool> releasePending(String songId) =>
      appDatabase.transaction((txn) async {
        final count = await txn.update(
          _table,
          {
            'state': AutoLyricsState.none.name,
            'updated_at': _now().toUtc().toIso8601String(),
          },
          where: 'song_id = ? AND state = ?',
          whereArgs: [songId, AutoLyricsState.pending.name],
        );
        return count > 0;
      });

  /// Only on the listener's explicit request ("try again"): a failed song
  /// ([AutoLyricsStatus.canRetryOnRequest], a time limit included) goes
  /// back to waiting (`none`), keeping its attempt count, so it can be
  /// queued again. Nothing in Sonus calls this automatically: there is no
  /// automatic retry without an approved retry policy. Lyrics are never
  /// touched. False when the song is not failed, or when it no longer
  /// misses lyrics (its row is then removed, as detection does).
  Future<bool> requestRetry(String songId) =>
      appDatabase.transaction((txn) async {
        final existing = await readIn(txn, songId);
        if (existing == null || !existing.canRetryOnRequest) return false;
        final lyrics = await txn.query(
          DatabaseTables.trackLyrics,
          where: 'song_id = ?',
          whereArgs: [songId],
          limit: 1,
        );
        final need = MissingLyricsDetector.needFor(
          lyrics.isEmpty ? null : lyrics.single,
        );
        if (need == null) {
          await txn.delete(_table, where: 'song_id = ?', whereArgs: [songId]);
          return false;
        }
        await writeIn(
          txn,
          AutoLyricsStatus(
            songId: songId,
            state: AutoLyricsState.none,
            need: need,
            detectedAt: existing.detectedAt,
            updatedAt: _now().toUtc().toIso8601String(),
            attempts: existing.attempts,
          ),
        );
        return true;
      });

  /// Songs that wait for AutoLyrics (`none` or `pending`), at most
  /// [limit]: songs already queued first (`pending`, for example stopped
  /// when the app closed), then the most recently detected, so new imports
  /// come before the older library. Read only.
  ///
  /// With [addedAfter] (a UTC ISO-8601 stamp), only songs whose library
  /// row was created after it (`songs.created_at`): the songs added after
  /// AutoLyrics was first turned on, when the listener has not included
  /// the existing library.
  Future<List<String>> waitingSongIds({
    required int limit,
    String? addedAfter,
  }) async {
    if (limit < 1) throw ArgumentError.value(limit, 'limit');
    final db = await appDatabase.database;
    final rows = await db.rawQuery(
      'SELECT a.song_id AS song_id FROM $_table AS a '
      'JOIN ${DatabaseTables.songs} AS s ON s.id = a.song_id '
      'WHERE a.state IN (?, ?)'
      '${addedAfter == null ? '' : ' AND s.created_at > ?'} '
      'ORDER BY CASE a.state WHEN ? THEN 0 ELSE 1 END, '
      'a.detected_at DESC, a.song_id '
      'LIMIT ?',
      [
        AutoLyricsState.none.name,
        AutoLyricsState.pending.name,
        ?addedAfter,
        AutoLyricsState.pending.name,
        limit,
      ],
    );
    return [for (final row in rows) row['song_id']! as String];
  }

  /// The audio file of each of [songIds] that has one available, chosen
  /// as the jobs choose it (newest `updated_at`, then `id`). Read only.
  Future<Map<String, AutoLyricsAudioBinding>> audioBindings(
    Iterable<String> songIds,
  ) async {
    final ids = songIds.toSet().toList();
    if (ids.isEmpty) return const {};
    final db = await appDatabase.database;
    final bindings = <String, AutoLyricsAudioBinding>{};
    for (var i = 0; i < ids.length; i += 500) {
      final chunk = ids.sublist(i, i + 500 > ids.length ? ids.length : i + 500);
      final rows = await db.query(
        DatabaseTables.mediaFileBindings,
        columns: ['song_id', 'file_path', 'audio_signature'],
        where:
            'song_id IN (${List.filled(chunk.length, '?').join(', ')}) '
            'AND is_available = 1',
        whereArgs: chunk,
        orderBy: 'song_id, updated_at DESC, id',
      );
      for (final row in rows) {
        bindings.putIfAbsent(
          row['song_id']! as String,
          () => AutoLyricsAudioBinding(
            path: row['file_path']! as String,
            signature: row['audio_signature'] as String?,
          ),
        );
      }
    }
    return bindings;
  }

  /// Which of [songIds] were added to the library after [stamp] (a UTC
  /// ISO-8601 stamp, compared with `songs.created_at`). Read only; songs
  /// that do not exist are left out.
  Future<Set<String>> songsAddedAfter(
    Iterable<String> songIds,
    String stamp,
  ) async {
    final ids = songIds.toSet().toList();
    if (ids.isEmpty) return const {};
    final db = await appDatabase.database;
    final added = <String>{};
    // SQLite limits bound variables; stay well under it.
    for (var i = 0; i < ids.length; i += 500) {
      final chunk = ids.sublist(i, i + 500 > ids.length ? ids.length : i + 500);
      final rows = await db.query(
        DatabaseTables.songs,
        columns: ['id'],
        where:
            'id IN (${List.filled(chunk.length, '?').join(', ')}) '
            'AND created_at > ?',
        whereArgs: [...chunk, stamp],
      );
      added.addAll(rows.map((row) => row['id']! as String));
    }
    return added;
  }

  /// Only on the listener's explicit request ("Regenerate lyrics",
  /// "Regenerate timing", AL5): removes the song's generated lyrics and
  /// returns it to waiting (`none`), keeping its attempt count, so it can
  /// be queued again.
  ///
  /// Allowed only while the result is still Sonus's own: the status is
  /// `generated` and the synced text's source is still `generated` (for a
  /// transcription, the plain text too, or it is empty). Lyrics the
  /// listener edited, cleared or replaced, and every other source, are
  /// never touched (AL5 §3.5). Only generated texts are removed; a
  /// listener's text, the timing correction and the provider details stay.
  /// False when nothing was changed.
  Future<bool> requestRegeneration(String songId) => appDatabase.transaction((
    txn,
  ) async {
    final existing = await readIn(txn, songId);
    if (existing == null || existing.state != AutoLyricsState.generated) {
      return false;
    }
    final row = await SqliteLyricsProvenanceStore.readIn(txn, songId);
    if (row == null || !LyricsRows.isGenerated(row, LyricsTextKind.synced)) {
      return false;
    }
    final plain = LyricsText.fromRow(row, LyricsTextKind.plain);
    if (existing.method == AutoLyricsMethod.transcription &&
        plain.hasText &&
        !LyricsRows.isGenerated(row, LyricsTextKind.plain)) {
      return false;
    }
    final stamp = _now().toUtc().toIso8601String();
    final updated = {...row, 'updated_at': stamp};
    for (final kind in LyricsTextKind.values) {
      if (!LyricsRows.isGenerated(row, kind)) continue;
      for (final column in kind.columns) {
        updated[column] = null;
      }
    }
    await SqliteLyricsProvenanceStore.writeIn(txn, updated, exists: true);
    final need = MissingLyricsDetector.needFor(updated);
    if (need == null) {
      await txn.delete(_table, where: 'song_id = ?', whereArgs: [songId]);
      return false;
    }
    await writeIn(
      txn,
      AutoLyricsStatus(
        songId: songId,
        state: AutoLyricsState.none,
        need: need,
        detectedAt: existing.detectedAt,
        updatedAt: stamp,
        attempts: existing.attempts,
      ),
    );
    return true;
  });

  /// Records an outcome that stored no text: withheld as unreliable,
  /// failed ([failureCode] required) or skipped as instrumental. A song
  /// with no row is recorded with [need].
  Future<void> recordOutcome({
    required String songId,
    required AutoLyricsState state,
    required AutoLyricsNeed need,
    AutoLyricsMethod? method,
    double? confidence,
    String? failureCode,
    String? engine,
    int? algorithmVersion,
    String? audioSignature,
    String? sourceTextHash,
    int? linesTotal,
    int? linesTimed,
  }) {
    if (!state.isOutcome || state == AutoLyricsState.generated) {
      throw ArgumentError.value(
        state,
        'state',
        'Use the generated-text writer for stored text; only outcomes here.',
      );
    }
    if ((state == AutoLyricsState.failed) != (failureCode != null)) {
      throw ArgumentError(
        'A failed outcome, and only one, has a failure code.',
      );
    }
    return appDatabase.transaction((txn) async {
      final existing = await readIn(txn, songId);
      final stamp = _now().toUtc().toIso8601String();
      await writeIn(
        txn,
        AutoLyricsStatus(
          songId: songId,
          state: state,
          need: existing?.need ?? need,
          method: method,
          confidence: confidence,
          linesTotal: linesTotal,
          linesTimed: linesTimed,
          engine: engine,
          algorithmVersion: algorithmVersion,
          audioSignature: audioSignature,
          sourceTextHash: sourceTextHash,
          failureCode: failureCode,
          attempts: (existing?.attempts ?? 0) + 1,
          detectedAt: existing?.detectedAt ?? stamp,
          processedAt: stamp,
          updatedAt: stamp,
        ),
      );
    });
  }
}
