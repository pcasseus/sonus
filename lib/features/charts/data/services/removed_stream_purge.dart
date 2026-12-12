// 1.6 production polish (owner-approved 2026-12-12): streams removed
// through Chart Administration are permanently deleted.
//
// A session removal still writes its ledger entry first (the audit record:
// which plays, of which song, heard when). Once the removal's effects on
// published Moments have been worked out (they replay history as it was
// before the removal, so they need the plays), the removed sessions are
// deleted with their segments and plays, through the same deletion ledger
// and journal as every other permanent deletion. Their tombstones keep
// sync, archive downloads and restored backups from bringing them back.
// The journal also records the ids each deleted play was counted under,
// so the Moments guard on every device can still replay history as it was
// before the removal (RemovedPlayArchive): without them, the Dec 12
// cleanup's recalculated past was told as 18 back-dated Moments.
//
// Nothing counted changes: a removed play was already excluded from every
// stream count, chart, Moment, Record and statistic, so deleting it changes
// no number. Finalized weeks are not rebuilt and the Moments cutoff does
// not move.
//
// Removals made before this build ran (the earlier removals, before the
// `permanent_stream_removal_1_6` start) are deleted only when the owner
// confirms it in Chart Administration; later ones as soon as their effects
// are recorded.

import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/database/database_tables.dart';
import '../../../library/data/repositories/sqlite_library_deletion_ledger.dart';

/// One stored play a session removal in force excludes, still on the
/// device.
class RemovedStream {
  const RemovedStream({
    required this.correctionId,
    required this.removedAtUtc,
    required this.songId,
    required this.songTitle,
    required this.artistName,
    required this.playId,
    required this.sessionId,
    required this.qualifiedAtUtc,
    required this.segments,
    required this.effectsRecorded,
  });

  final String correctionId;
  final DateTime removedAtUtc;
  final String songId;
  final String? songTitle;
  final String? artistName;
  final String playId;
  final String sessionId;
  final DateTime qualifiedAtUtc;

  /// Listening segments stored for the session.
  final int segments;

  /// Whether the removal's effects on published Moments are recorded, so
  /// the plays are no longer needed to work them out.
  final bool effectsRecorded;
}

/// The ids a removed play was counted under, as its purge recorded them
/// in the journal (ids only), so the Moments guard can still replay
/// history as it was before the removal (see RemovedPlayArchive).
class RemovedPlayIds {
  const RemovedPlayIds({
    this.sessionId,
    required this.artistId,
    required this.albumId,
    required this.albumEditionId,
  });

  final String? sessionId;
  final String artistId;
  final String albumId;
  final String albumEditionId;
}

/// What a purge would delete now.
class RemovedStreamPlan {
  const RemovedStreamPlan({
    required this.earlier,
    required this.automatic,
    required this.waiting,
  });

  static const empty = RemovedStreamPlan(
    earlier: [],
    automatic: [],
    waiting: [],
  );

  /// Removed before permanent removal began: deleted only on the owner's
  /// confirmation.
  final List<RemovedStream> earlier;

  /// Removed since: deleted without asking (the removal was confirmed as
  /// permanent).
  final List<RemovedStream> automatic;

  /// Effects not yet recorded: deleted on a later pass.
  final List<RemovedStream> waiting;

  int get earlierSessions => earlier.length;
}

/// What a purge deleted.
class RemovedStreamPurgeResult {
  const RemovedStreamPurgeResult({
    required this.sessions,
    required this.segments,
    required this.corrections,
  });

  static const none = RemovedStreamPurgeResult(
    sessions: 0,
    segments: 0,
    corrections: 0,
  );

  /// Sessions deleted, each with its one qualified play.
  final int sessions;
  final int segments;

  /// Removals whose plays were deleted.
  final int corrections;
}

class RemovedStreamPurge {
  RemovedStreamPurge(this._database, {DateTime Function()? nowUtc})
    : _nowUtc = nowUtc ?? (() => DateTime.now().toUtc());

  final AppDatabase _database;
  final DateTime Function() _nowUtc;

  /// The start recorded the first time this build runs; removals before it
  /// are the earlier ones.
  static const startName = 'permanent_stream_removal_1_6';

  /// The journal's target type for a purge (never a library record).
  static const targetType = 'chartCorrection';

  /// The deletion operation for [correctionId]'s removed streams.
  static String operationFor(String correctionId) =>
      'stream_removal:$correctionId';

  /// Records the start if it is not recorded yet; returns it.
  /// The journal summary of a purge: each deleted play's [RemovedPlayIds].
  static Map<String, Object?> playsSummary(Map<String, RemovedPlayIds> plays) =>
      {
        'plays': {
          for (final MapEntry(key: id, value: ids) in plays.entries)
            id: [ids.sessionId, ids.artistId, ids.albumId, ids.albumEditionId],
        },
      };

  /// The plays a purge's journal [summary] records; none from a summary
  /// written before plays were recorded, or not in this form.
  static Map<String, RemovedPlayIds> playsIn(Object? summary) {
    final plays = summary is Map ? summary['plays'] : null;
    if (plays is! Map) return const {};
    final out = <String, RemovedPlayIds>{};
    for (final MapEntry(:key, :value) in plays.entries) {
      if (key is! String || value is! List || value.length != 4) continue;
      final [session, artist, album, edition] = value;
      if (artist is! String || album is! String || edition is! String) {
        continue;
      }
      out[key] = RemovedPlayIds(
        sessionId: session is String ? session : null,
        artistId: artist,
        albumId: album,
        albumEditionId: edition,
      );
    }
    return out;
  }

  Future<DateTime> ensureStart() => _database.transaction((txn) async {
    await txn.insert(DatabaseTables.momentRuleStarts, {
      'name': startName,
      'from_utc': _nowUtc().toIso8601String(),
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
    return (await _start(txn))!;
  });

  /// What would be deleted now. Reads only.
  Future<RemovedStreamPlan> plan() async => _plan(await _database.database);

  /// Deletes the removed streams of removals made since the start whose
  /// effects are recorded. Records the start first (so the earlier
  /// removals are never deleted without the owner's confirmation).
  Future<RemovedStreamPurgeResult> purgeAutomatic() async {
    await ensureStart();
    return _purge((plan) => plan.automatic);
  }

  /// Deletes the earlier removals' streams, on the owner's confirmation.
  /// [expectedSessions] is the count the owner confirmed: when the plan no
  /// longer matches it, nothing is deleted and [StateError] is thrown.
  Future<RemovedStreamPurgeResult> purgeEarlier({
    required int expectedSessions,
  }) async {
    await ensureStart();
    return _purge((plan) {
      if (plan.earlier.length != expectedSessions) {
        throw StateError(
          'Earlier removals changed: ${plan.earlier.length} sessions, '
          '$expectedSessions confirmed.',
        );
      }
      return plan.earlier;
    });
  }

  Future<RemovedStreamPurgeResult> _purge(
    List<RemovedStream> Function(RemovedStreamPlan plan) choose,
  ) => _database.transaction((txn) async {
    final streams = choose(await _plan(txn));
    if (streams.isEmpty) return RemovedStreamPurgeResult.none;
    final now = _nowUtc();
    final stamp = now.toIso8601String();
    final ledger = SqliteLibraryDeletionLedger(txn);
    final byCorrection = <String, List<RemovedStream>>{};
    for (final stream in streams) {
      (byCorrection[stream.correctionId] ??= []).add(stream);
    }
    var segments = 0;
    for (final MapEntry(key: correctionId, value: removed)
        in byCorrection.entries) {
      final operation = operationFor(correctionId);
      final sessions = [for (final s in removed) s.sessionId];
      // What each play was counted under, read before it is deleted.
      final plays = await _playIds(txn, [for (final s in removed) s.playId]);
      // Each session has exactly one qualified play (a unique key); the
      // play and the segments go with it (ON DELETE CASCADE).
      for (final id in sessions) {
        await txn.delete(
          DatabaseTables.playbackSessions,
          where: 'id = ?',
          whereArgs: [id],
        );
      }
      segments += removed.fold(0, (sum, s) => sum + s.segments);
      await ledger.record(
        DeletionLedgerEntity.playbackSession,
        sessions,
        reason: DeletionLedgerReason.userDeletion,
        operationId: operation,
        at: now,
      );
      await ledger.record(
        DeletionLedgerEntity.qualifiedPlay,
        [for (final s in removed) s.playId],
        reason: DeletionLedgerReason.userDeletion,
        operationId: operation,
        at: now,
      );
      // The journal publishes the tombstones to other devices, with the
      // ids each play was counted under so every device's Moments guard
      // can still replay history as it was before the removal. Ids only;
      // no week is rebuilt.
      await txn.insert(DatabaseTables.libraryDeletionJournal, {
        'id': operation,
        'operation': DeletionLedgerReason.userDeletion.name,
        'target_type': targetType,
        'target_id': correctionId,
        'rebuilt_weeks': '[]',
        'summary': jsonEncode(playsSummary(plays)),
        'committed_at': stamp,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    }
    return RemovedStreamPurgeResult(
      sessions: streams.length,
      segments: segments,
      corrections: byCorrection.length,
    );
  });

  static Future<Map<String, RemovedPlayIds>> _playIds(
    DatabaseExecutor db,
    List<String> playIds,
  ) async {
    final rows = await db.query(
      DatabaseTables.qualifiedPlays,
      columns: [
        'id',
        'playback_session_id',
        'artist_id',
        'album_id',
        'album_edition_id',
      ],
      where: 'id IN (${List.filled(playIds.length, '?').join(', ')})',
      whereArgs: playIds,
    );
    return {
      for (final row in rows)
        row['id']! as String: RemovedPlayIds(
          sessionId: row['playback_session_id'] as String?,
          artistId: row['artist_id']! as String,
          albumId: row['album_id']! as String,
          albumEditionId: row['album_edition_id']! as String,
        ),
    };
  }

  static Future<DateTime?> _start(DatabaseExecutor db) async {
    final rows = await db.query(
      DatabaseTables.momentRuleStarts,
      columns: ['from_utc'],
      where: 'name = ?',
      whereArgs: [startName],
    );
    if (rows.isEmpty) return null;
    return DateTime.tryParse(rows.single['from_utc']! as String)?.toUtc();
  }

  static Future<RemovedStreamPlan> _plan(DatabaseExecutor db) async {
    final start = await _start(db);
    final rows = await db.rawQuery(
      'SELECT c.id AS correction_id, c.created_at_utc, c.song_title, '
      'c.artist_name, q.id AS play_id, q.song_id, q.playback_session_id, '
      'q.qualified_at, '
      '(SELECT COUNT(*) FROM ${DatabaseTables.playbackListeningSegments} g '
      'WHERE g.playback_session_id = q.playback_session_id) AS segments, '
      'EXISTS (SELECT 1 FROM ${DatabaseTables.chartCorrectionEffectMarks} m '
      'WHERE m.entry_id = c.id) AS processed '
      'FROM ${DatabaseTables.chartCorrections} c '
      'JOIN ${DatabaseTables.chartCorrectionPlays} cp '
      'ON cp.correction_id = c.id '
      'JOIN ${DatabaseTables.qualifiedPlays} q ON q.id = cp.play_id '
      "WHERE c.kind = 'removeSessions' AND NOT EXISTS (SELECT 1 FROM "
      '${DatabaseTables.chartCorrections} u WHERE u.reverses_id = c.id) '
      'ORDER BY c.created_at_utc, c.id, q.qualified_at, q.id',
    );
    final earlier = <RemovedStream>[];
    final automatic = <RemovedStream>[];
    final waiting = <RemovedStream>[];
    for (final row in rows) {
      final stream = RemovedStream(
        correctionId: row['correction_id']! as String,
        removedAtUtc: DateTime.parse(row['created_at_utc']! as String).toUtc(),
        songId: row['song_id']! as String,
        songTitle: row['song_title'] as String?,
        artistName: row['artist_name'] as String?,
        playId: row['play_id']! as String,
        sessionId: row['playback_session_id']! as String,
        qualifiedAtUtc: DateTime.parse(row['qualified_at']! as String).toUtc(),
        segments: row['segments']! as int,
        effectsRecorded: row['processed'] == 1,
      );
      if (!stream.effectsRecorded) {
        waiting.add(stream);
      } else if (start == null || stream.removedAtUtc.isBefore(start)) {
        earlier.add(stream);
      } else {
        automatic.add(stream);
      }
    }
    return RemovedStreamPlan(
      earlier: List.unmodifiable(earlier),
      automatic: List.unmodifiable(automatic),
      waiting: List.unmodifiable(waiting),
    );
  }
}
