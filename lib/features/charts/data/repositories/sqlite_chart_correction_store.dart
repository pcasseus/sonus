import 'package:sqflite/sqflite.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/database/database_tables.dart';
import '../../../../core/database/schema/sonus100_schema.dart';
import '../../../library/data/repositories/merge_history_remap.dart';
import '../../domain/corrections/correction_effect_store.dart';
import '../../domain/corrections/correction_ledger.dart';
import '../../domain/models/chart_correction.dart';
import '../../domain/models/chart_correction_request.dart';
import '../../domain/moments/correction_moment_guard.dart';
import '../../domain/services/lifetime_total.dart';

/// The Chart Administration ledger (App Update 1.5 Expression, B7).
///
/// Append-only: listening events are never changed or deleted, and a
/// ledger row is never updated (an UPDATE trigger refuses it). Totals
/// apply the ledger when they are read:
/// - an adjustment or reset in force changes the lifetime total at the
///   instant it was made;
/// - a session removal in force excludes its plays wherever streams are
///   counted ([Sonus100Schema.countedPlay]);
/// - an undo ends the correction it reverses (at most once).
///
/// Every request is validated and written in one transaction; a repeated
/// request id is answered with the correction it already made.
class SqliteChartCorrectionStore
    implements ChartCorrectionReader, CorrectionLedgerSource {
  SqliteChartCorrectionStore(this._database, {DateTime Function()? nowUtc})
    : _nowUtc = nowUtc ?? (() => DateTime.now().toUtc());

  final AppDatabase _database;
  final DateTime Function() _nowUtc;

  static const _corrections = DatabaseTables.chartCorrections;
  static const _correctionPlays = DatabaseTables.chartCorrectionPlays;
  static const _plays = DatabaseTables.qualifiedPlays;

  @override
  Future<List<ChartCountCorrection>> countCorrections() async =>
      _countCorrections(await _database.database);

  /// CHART-ADMIN PHASE 1 (owner-approved 2026-12-10): every ledger entry,
  /// undos included, by the instant it was applied, oldest first. Each one
  /// recalculated history; the all-time Moments guard tells no story from
  /// before the latest ([CorrectionMomentGuard]).
  Future<List<ChartCorrectionStamp>> stamps() async {
    final db = await _database.database;
    final rows = await db.rawQuery(
      'SELECT id, kind, created_at_utc FROM $_corrections '
      'ORDER BY created_at_utc, id',
    );
    return [
      for (final row in rows)
        ChartCorrectionStamp(
          id: row['id']! as String,
          kind: ChartCorrectionKind.fromWire(row['kind']! as String),
          appliedAtUtc: DateTime.parse(row['created_at_utc']! as String),
        ),
    ];
  }

  /// CHART-ADMIN PHASE 2 (owner-authorised 2026-12-10): the ledger with
  /// each entry's arrival on this device. The arrival is read from
  /// `received_at_utc` when the table has it (local schema v53, pending
  /// approval); before that, every entry counts as arriving when it was
  /// made, which is exact for corrections made here.
  @override
  Future<CorrectionLedger> ledger() async {
    final db = await _database.database;
    final columns = await db.rawQuery('PRAGMA table_info($_corrections)');
    final hasArrival = columns.any((c) => c['name'] == receivedAtColumn);
    final rows = await db.rawQuery(
      'SELECT id, kind, song_id, created_at_utc, reverses_id, count_delta, '
      'song_title, artist_name, previous_total, resulting_total, reason'
      '${hasArrival ? ', $receivedAtColumn' : ''} FROM $_corrections',
    );
    if (rows.isEmpty) return CorrectionLedger.empty;
    final plays = <String, List<String>>{};
    for (final row in await db.rawQuery(
      'SELECT correction_id, play_id FROM $_correctionPlays',
    )) {
      (plays[row['correction_id']! as String] ??= []).add(
        row['play_id']! as String,
      );
    }
    final remap = await MergeHistoryRemap.load(db);
    return CorrectionLedger([
      for (final row in rows)
        CorrectionLedgerEntry(
          id: row['id']! as String,
          kind: ChartCorrectionKind.fromWire(row['kind']! as String),
          songId: _resolve(remap, row['song_id']! as String),
          createdAtUtc: DateTime.parse(row['created_at_utc']! as String),
          receivedAtUtc: switch (row[receivedAtColumn]) {
            final String at => DateTime.parse(at),
            _ => null,
          },
          reversesId: row['reverses_id'] as String?,
          countDelta: row['count_delta']! as int,
          removedPlayIds: plays[row['id']] ?? const [],
          songTitle: row['song_title'] as String?,
          artistName: row['artist_name'] as String?,
          previousTotal: row['previous_total'] as int?,
          resultingTotal: row['resulting_total'] as int?,
          reason: row['reason'] as String?,
        ),
    ]);
  }

  /// The v53 column that records when an entry reached this device.
  static const receivedAtColumn = 'received_at_utc';

  @override
  Future<List<ChartCountCorrection>> everyCountCorrection() async =>
      _countCorrections(await _database.database, includeUndone: true);

  /// The song's lifetime total, as the Sonus 100 counts it.
  Future<int> effectiveTotal(String songId) async =>
      _total(await _database.database, songId);

  /// Every one of the song's qualified plays, newest first, with whether
  /// it still counts.
  Future<List<ChartCorrectionPlay>> songPlays(String songId) async {
    final db = await _database.database;
    final rows = await db.rawQuery(
      'SELECT id, playback_session_id, qualified_at, '
      'CASE WHEN ${Sonus100Schema.excludedPlay('id')} THEN 0 ELSE 1 END '
      'AS counted '
      'FROM $_plays WHERE song_id = ? '
      'ORDER BY qualified_at DESC, id DESC',
      [songId],
    );
    return [
      for (final row in rows)
        ChartCorrectionPlay(
          playId: row['id']! as String,
          playbackSessionId: row['playback_session_id']! as String,
          qualifiedAtUtc: DateTime.parse(
            row['qualified_at']! as String,
          ).toUtc(),
          counted: row['counted'] == 1,
        ),
    ];
  }

  /// Every song with a counted stream, with its lifetime total as the
  /// Sonus 100 counts it, most streamed first. Named as the library names
  /// it now, or as it was when last played.
  Future<List<ChartAdministrationSong>> songDirectory() async {
    final db = await _database.database;
    final rows = await db.rawQuery(
      'SELECT q.song_id, COUNT(*) AS plays, MAX(q.qualified_at) AS last, '
      'COALESCE((SELECT so.title FROM ${DatabaseTables.songs} so '
      'WHERE so.id = q.song_id), (SELECT s.song_title FROM '
      '${DatabaseTables.playbackSessions} s WHERE s.song_id = q.song_id '
      'ORDER BY s.started_at DESC LIMIT 1), q.song_id) AS title, '
      'COALESCE((SELECT a.name FROM ${DatabaseTables.songs} so '
      'JOIN ${DatabaseTables.artists} a ON a.id = so.artist_id '
      'WHERE so.id = q.song_id), (SELECT s.artist_name FROM '
      '${DatabaseTables.playbackSessions} s WHERE s.song_id = q.song_id '
      "ORDER BY s.started_at DESC LIMIT 1), '') AS artist "
      'FROM $_plays q WHERE ${Sonus100Schema.countedPlay('q.id')} '
      'GROUP BY q.song_id',
    );
    // When each song reached its count: its last counted play, or a later
    // count correction (a corrected song reaches its new count then).
    final reached = <String, DateTime>{};
    for (final correction in await _countCorrections(db)) {
      final at = reached[correction.songId];
      if (at == null || correction.atUtc.isAfter(at)) {
        reached[correction.songId] = correction.atUtc;
      }
    }
    final corrected = reached.keys.toSet();
    final songs = <ChartAdministrationSong>[];
    final last = <String, DateTime>{};
    for (final row in rows) {
      final songId = row['song_id']! as String;
      final played = DateTime.parse(row['last']! as String).toUtc();
      final correctedAt = reached[songId];
      last[songId] = correctedAt != null && correctedAt.isAfter(played)
          ? correctedAt
          : played;
      songs.add(
        ChartAdministrationSong(
          songId: songId,
          title: row['title']! as String,
          artistName: row['artist']! as String,
          total: corrected.contains(songId)
              ? await _total(db, songId)
              : row['plays']! as int,
          corrected: corrected.contains(songId),
        ),
      );
    }
    // The Sonus 100's own order (AllTimeChartRankingEngine): streams,
    // then the song that reached its count first, then the song id
    // (EXPR-1.5-FINAL-POLISH; ties used to go by title).
    songs.sort((a, b) {
      final byTotal = b.total.compareTo(a.total);
      if (byTotal != 0) return byTotal;
      final byReached = last[a.songId]!.compareTo(last[b.songId]!);
      if (byReached != 0) return byReached;
      return a.songId.compareTo(b.songId);
    });
    return songs;
  }

  /// The ledger, newest first; only [songId]'s entries when given.
  Future<List<ChartCorrection>> history({String? songId}) async {
    final db = await _database.database;
    final all = await db.rawQuery(
      'SELECT c.*, u.id AS reversed_by_id FROM $_corrections c '
      'LEFT JOIN $_corrections u ON u.reverses_id = c.id '
      'ORDER BY c.created_at_utc DESC, c.id DESC',
    );
    final current = songId == null
        ? const <String, String>{}
        : await _currentSongIds(db, {
            for (final row in all) row['song_id']! as String,
          });
    final rows = [
      for (final row in all)
        if (songId == null || current[row['song_id']] == songId) row,
    ];
    final plays = <String, List<String>>{};
    for (final row in await db.rawQuery(
      'SELECT correction_id, play_id FROM $_correctionPlays '
      'ORDER BY qualified_at, play_id',
    )) {
      plays
          .putIfAbsent(row['correction_id']! as String, () => [])
          .add(row['play_id']! as String);
    }
    return [for (final row in rows) _correctionOf(row, plays)];
  }

  /// What [request] would do now. Throws [ChartCorrectionRejected] when it
  /// cannot be made.
  Future<ChartCorrectionPreview> preview(ChartCorrectionRequest request) async {
    final plan = await _plan(await _database.database, request, _nowUtc());
    return plan.preview;
  }

  /// Makes [request] in one transaction. Throws [ChartCorrectionRejected]
  /// when it cannot be made; nothing is written then.
  Future<ChartCorrectionOutcome> apply(ChartCorrectionRequest request) {
    return _database.transaction((txn) async {
      final existing = await _byId(txn, request.id);
      if (existing != null) {
        if (existing.kind != request.kind) {
          throw const ChartCorrectionRejected(ChartCorrectionProblem.idInUse);
        }
        return ChartCorrectionOutcome(correction: existing, alreadyMade: true);
      }
      final now = _nowUtc();
      final plan = await _plan(txn, request, now);
      await txn.insert(_corrections, {
        'id': request.id,
        'song_id': plan.preview.songId,
        'kind': request.kind.wireName,
        'count_delta': plan.countDelta,
        'play_count': plan.preview.playCount,
        'reverses_id': plan.reversesId,
        'previous_total': plan.preview.previousTotal,
        'resulting_total': plan.preview.resultingTotal,
        'reason': _reason(request.reason),
        'song_title': plan.songTitle,
        'artist_name': plan.artistName,
        'created_at_utc': now.toIso8601String(),
      }, conflictAlgorithm: ConflictAlgorithm.abort);
      for (final (playId, at) in plan.removedPlays) {
        await txn.insert(_correctionPlays, {
          'correction_id': request.id,
          'play_id': playId,
          'song_id': plan.preview.songId,
          'qualified_at': at,
        }, conflictAlgorithm: ConflictAlgorithm.abort);
      }
      return ChartCorrectionOutcome(
        correction: (await _byId(txn, request.id))!,
        alreadyMade: false,
      );
    });
  }

  /// Whether a correction made after [recordedAtUtc] changed listening
  /// before [weekEndUtc]: a session removal (or its undo) of a play heard
  /// before the close, or the undo of an adjustment or reset made before
  /// it. A recorded week stays as recorded; this only says so. A correction
  /// stamped at the very instant the week was recorded counts: a note too
  /// many is honest, a missed one is not.
  Future<bool> correctedSince({
    required DateTime weekEndUtc,
    required DateTime recordedAtUtc,
  }) async {
    final db = await _database.database;
    final end = weekEndUtc.toUtc().toIso8601String();
    final rows = await db.rawQuery(
      'SELECT 1 FROM $_corrections c '
      'LEFT JOIN $_corrections t ON t.id = c.reverses_id '
      'WHERE c.created_at_utc >= ? AND ('
      "(c.kind = 'removeSessions' AND EXISTS (SELECT 1 FROM $_correctionPlays p "
      'WHERE p.correction_id = c.id AND p.qualified_at < ?)) OR '
      "(c.kind = 'undo' AND t.kind = 'removeSessions' AND EXISTS "
      '(SELECT 1 FROM $_correctionPlays p WHERE p.correction_id = t.id '
      'AND p.qualified_at < ?)) OR '
      "(c.kind = 'undo' AND t.kind IN ('adjust', 'reset') "
      'AND t.created_at_utc < ?)'
      ') LIMIT 1',
      [recordedAtUtc.toUtc().toIso8601String(), end, end, end],
    );
    return rows.isNotEmpty;
  }

  Future<_Plan> _plan(
    DatabaseExecutor db,
    ChartCorrectionRequest request,
    DateTime now,
  ) async {
    switch (request) {
      case AdjustStreamsRequest(:final song, :final amount):
        final total = await _total(db, song.songId);
        if (amount < 1) {
          throw const ChartCorrectionRejected(
            ChartCorrectionProblem.amountTooSmall,
          );
        }
        if (amount > total) {
          throw const ChartCorrectionRejected(
            ChartCorrectionProblem.amountAboveTotal,
          );
        }
        return _countPlan(
          db,
          song,
          kind: request.kind,
          delta: -amount,
          now: now,
        );
      case ResetSongRequest(:final song):
        final total = await _total(db, song.songId);
        if (total == 0) {
          throw const ChartCorrectionRejected(
            ChartCorrectionProblem.nothingToReset,
          );
        }
        return _countPlan(
          db,
          song,
          kind: request.kind,
          delta: -total,
          now: now,
        );
      case RemoveSessionsRequest(:final song, :final playIds):
        if (playIds.isEmpty) {
          throw const ChartCorrectionRejected(
            ChartCorrectionProblem.noSessionsChosen,
          );
        }
        final plays = await _songPlays(db, song.songId);
        final chosen = <(String, String)>[];
        for (final id in playIds) {
          final play = plays[id];
          if (play == null || !play.counted) {
            throw const ChartCorrectionRejected(
              ChartCorrectionProblem.sessionNotCounted,
            );
          }
          chosen.add((id, play.at));
        }
        chosen.sort((a, b) => a.$2.compareTo(b.$2));
        final corrections = await _countCorrections(db, songId: song.songId);
        final before = _totalOf(plays.values, corrections);
        final after = _totalOf(
          plays.values.where((p) => !playIds.contains(p.id)),
          corrections,
        );
        return _Plan(
          preview: ChartCorrectionPreview(
            songId: song.songId,
            kind: request.kind,
            previousTotal: before,
            resultingTotal: after,
            playCount: chosen.length,
          ),
          countDelta: 0,
          songTitle: song.title,
          artistName: song.artistName,
          removedPlays: chosen,
        );
      case UndoCorrectionRequest(:final correctionId):
        final target = await _byId(db, correctionId);
        if (target == null) {
          throw const ChartCorrectionRejected(
            ChartCorrectionProblem.correctionNotFound,
          );
        }
        if (target.isUndo) {
          throw const ChartCorrectionRejected(
            ChartCorrectionProblem.cannotUndoUndo,
          );
        }
        // 1.6 production polish (owner-approved 2026-12-12): a removal is
        // permanent; its streams are deleted once its effects are recorded.
        if (target.kind == ChartCorrectionKind.removeSessions) {
          throw const ChartCorrectionRejected(
            ChartCorrectionProblem.removalIsPermanent,
          );
        }
        if (target.isUndone) {
          throw const ChartCorrectionRejected(
            ChartCorrectionProblem.alreadyUndone,
          );
        }
        final songId = target.songId;
        final plays = await _songPlays(db, songId, endingRemoval: target.id);
        final corrections = await _countCorrections(db, songId: songId);
        final current = await _total(db, songId);
        final after = _totalOf(
          plays.values,
          corrections.where((c) => c.id != target.id),
        );
        return _Plan(
          preview: ChartCorrectionPreview(
            songId: songId,
            kind: request.kind,
            previousTotal: current,
            resultingTotal: after,
            playCount: target.playCount,
          ),
          countDelta: after - current,
          songTitle: target.songTitle,
          artistName: target.artistName,
          reversesId: target.id,
        );
    }
  }

  Future<_Plan> _countPlan(
    DatabaseExecutor db,
    ChartCorrectionSong song, {
    required ChartCorrectionKind kind,
    required int delta,
    required DateTime now,
  }) async {
    final plays = await _songPlays(db, song.songId);
    final corrections = await _countCorrections(db, songId: song.songId);
    final before = _totalOf(plays.values, corrections);
    final after = _totalOf(plays.values, [
      ...corrections,
      ChartCountCorrection(
        id: '',
        songId: song.songId,
        atUtc: now,
        countDelta: delta,
      ),
    ]);
    return _Plan(
      preview: ChartCorrectionPreview(
        songId: song.songId,
        kind: kind,
        previousTotal: before,
        resultingTotal: after,
      ),
      countDelta: delta,
      songTitle: song.title,
      artistName: song.artistName,
    );
  }

  Future<int> _total(DatabaseExecutor db, String songId) async => _totalOf(
    (await _songPlays(db, songId)).values,
    await _countCorrections(db, songId: songId),
  );

  static int _totalOf(
    Iterable<_Play> plays,
    Iterable<ChartCountCorrection> corrections,
  ) => LifetimeTotal.of(
    plays: [
      for (final play in plays)
        if (play.counted) DateTime.parse(play.at),
    ],
    corrections: corrections,
  );

  /// The song's plays by id. With [endingRemoval], as if that removal were
  /// undone.
  static Future<Map<String, _Play>> _songPlays(
    DatabaseExecutor db,
    String songId, {
    String? endingRemoval,
  }) async {
    final rows = await db.rawQuery(
      'SELECT q.id, q.qualified_at, EXISTS ('
      'SELECT 1 FROM $_correctionPlays cp '
      'WHERE cp.play_id = q.id AND cp.correction_id <> ? '
      'AND NOT EXISTS (SELECT 1 FROM $_corrections u '
      'WHERE u.reverses_id = cp.correction_id)) AS excluded '
      'FROM $_plays q WHERE q.song_id = ?',
      [endingRemoval ?? '', songId],
    );
    return {
      for (final row in rows)
        row['id']! as String: _Play(
          row['id']! as String,
          row['qualified_at']! as String,
          counted: row['excluded'] != 1,
        ),
    };
  }

  /// The adjustments and resets in force, oldest first, each on the song
  /// it now belongs to: a correction of a duplicate later merged into
  /// another song follows its plays to the song that stayed (the ledger
  /// itself is never rewritten).
  ///
  /// A reset brings the song to zero *at its instant* (B7 release
  /// hardening): its change is worked out here, every time, from the plays
  /// by when they qualified, not from the total stored when it was made.
  /// A play heard before the reset that reaches this device later (synced
  /// from another device, or after an offline spell) is therefore inside
  /// the reset, and a play heard after it still counts.
  static Future<List<ChartCountCorrection>> _countCorrections(
    DatabaseExecutor db, {
    String? songId,
    bool includeUndone = false,
  }) async {
    final rows = await db.rawQuery(
      'SELECT c.id, c.song_id, c.created_at_utc, c.count_delta, c.kind '
      'FROM $_corrections c '
      "WHERE c.kind IN ('adjust', 'reset') "
      '${includeUndone ? '' : 'AND NOT EXISTS (SELECT 1 FROM $_corrections u WHERE u.reverses_id = c.id) '}'
      'ORDER BY c.created_at_utc, c.id',
    );
    if (rows.isEmpty) return const [];
    final remap = await MergeHistoryRemap.load(db);
    final corrections = <ChartCountCorrection>[];
    final resets = <String>{};
    for (final row in rows) {
      final resolved = _resolve(remap, row['song_id']! as String);
      if (songId != null && resolved != songId) continue;
      final correction = ChartCountCorrection(
        id: row['id']! as String,
        songId: resolved,
        atUtc: DateTime.parse(row['created_at_utc']! as String).toUtc(),
        countDelta: row['count_delta']! as int,
      );
      corrections.add(correction);
      if (row['kind'] == ChartCorrectionKind.reset.wireName) {
        resets.add(correction.id);
      }
    }
    if (resets.isEmpty) return corrections;
    return _withResetsAtTheirInstant(db, remap, corrections, resets);
  }

  /// [corrections] with each reset's change replaced by what brings its
  /// song to zero at the reset's instant, replaying the song's counted
  /// plays and earlier corrections as [LifetimeTotal] does.
  static Future<List<ChartCountCorrection>> _withResetsAtTheirInstant(
    DatabaseExecutor db,
    MergeHistoryRemap remap,
    List<ChartCountCorrection> corrections,
    Set<String> resets,
  ) async {
    final songs = {
      for (final c in corrections)
        if (resets.contains(c.id)) c.songId,
    };
    // Plays stay on the song they were recorded for until a merge moves
    // them; resolving each play's song keeps both cases right.
    final plays = <String, List<DateTime>>{};
    for (final row in await db.rawQuery(
      'SELECT q.song_id, q.qualified_at FROM $_plays q '
      'WHERE ${Sonus100Schema.countedPlay('q.id')}',
    )) {
      final song = _resolve(remap, row['song_id']! as String);
      if (!songs.contains(song)) continue;
      (plays[song] ??= []).add(
        DateTime.parse(row['qualified_at']! as String).toUtc(),
      );
    }
    final derived = <String, int>{};
    for (final song in songs) {
      final events =
          <(DateTime, int, ChartCountCorrection?)>[
            for (final at in plays[song] ?? const <DateTime>[]) (at, 0, null),
            for (final (index, c) in corrections.indexed)
              if (c.songId == song) (c.atUtc, index + 1, c),
          ]..sort((a, b) {
            final byTime = a.$1.compareTo(b.$1);
            // A play before a correction at the very same instant, then
            // corrections in ledger order.
            return byTime != 0 ? byTime : a.$2.compareTo(b.$2);
          });
      var total = 0;
      for (final (_, _, correction) in events) {
        if (correction == null) {
          total++;
        } else if (resets.contains(correction.id)) {
          derived[correction.id] = -total;
          total = 0;
        } else {
          total += correction.countDelta;
          if (total < 0) total = 0;
        }
      }
    }
    return [
      for (final c in corrections)
        if (derived[c.id] case final delta?)
          ChartCountCorrection(
            id: c.id,
            songId: c.songId,
            atUtc: c.atUtc,
            countDelta: delta,
          )
        else
          c,
    ];
  }

  /// Each of [songIds] followed through every song merge.
  static Future<Map<String, String>> _currentSongIds(
    DatabaseExecutor db,
    Set<String> songIds,
  ) async {
    final remap = await MergeHistoryRemap.load(db);
    return {for (final id in songIds) id: _resolve(remap, id)};
  }

  static String _resolve(MergeHistoryRemap remap, String songId) {
    if (remap.isEmpty) return songId;
    try {
      return remap.chains.resolve('songs', songId);
    } on MergeChainException {
      return songId;
    }
  }

  static Future<ChartCorrection?> _byId(DatabaseExecutor db, String id) async {
    final rows = await db.rawQuery(
      'SELECT c.*, u.id AS reversed_by_id FROM $_corrections c '
      'LEFT JOIN $_corrections u ON u.reverses_id = c.id WHERE c.id = ?',
      [id],
    );
    if (rows.isEmpty) return null;
    final plays = {
      id: [
        for (final row in await db.query(
          _correctionPlays,
          columns: ['play_id'],
          where: 'correction_id = ?',
          whereArgs: [id],
          orderBy: 'qualified_at, play_id',
        ))
          row['play_id']! as String,
      ],
    };
    return _correctionOf(rows.single, plays);
  }

  static ChartCorrection _correctionOf(
    Map<String, Object?> row,
    Map<String, List<String>> plays,
  ) {
    final id = row['id']! as String;
    return ChartCorrection(
      id: id,
      songId: row['song_id']! as String,
      kind: ChartCorrectionKind.fromWire(row['kind']! as String),
      countDelta: row['count_delta']! as int,
      playCount: row['play_count']! as int,
      previousTotal: row['previous_total']! as int,
      resultingTotal: row['resulting_total']! as int,
      songTitle: row['song_title']! as String,
      artistName: row['artist_name']! as String,
      createdAtUtc: DateTime.parse(row['created_at_utc']! as String).toUtc(),
      reversesId: row['reverses_id'] as String?,
      reason: row['reason'] as String?,
      reversedById: row['reversed_by_id'] as String?,
      playIds: List.unmodifiable(plays[id] ?? const <String>[]),
    );
  }

  static String? _reason(String? reason) {
    final trimmed = reason?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }
}

class _Play {
  const _Play(this.id, this.at, {required this.counted});

  final String id;
  final String at;
  final bool counted;
}

class _Plan {
  const _Plan({
    required this.preview,
    required this.countDelta,
    required this.songTitle,
    required this.artistName,
    this.reversesId,
    this.removedPlays = const [],
  });

  final ChartCorrectionPreview preview;
  final int countDelta;
  final String songTitle;
  final String artistName;
  final String? reversesId;

  /// (play id, qualified_at) of a removal's plays.
  final List<(String, String)> removedPlays;
}
