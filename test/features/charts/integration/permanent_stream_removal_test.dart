// 1.6 production polish (owner-approved 2026-12-12): streams removed
// through Chart Administration are permanently deleted, and nothing brings
// them back. The representative case is the owner's FTH (Thumb In Thumb
// Out) removals of Dec 10, 2026: 13 sessions, then 1 more, of the song's
// 14 plays heard Dec 8-10. Disposable databases only.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/core/database/database_tables.dart';
import 'package:sonus_next/features/analytics/application/models/analytics_period.dart';
import 'package:sonus_next/features/analytics/application/services/analytics_summary_service.dart';
import 'package:sonus_next/features/analytics/data/daos/qualified_play_dao.dart';
import 'package:sonus_next/features/analytics/data/repositories/sqlite_qualified_play_repository.dart';
import 'package:sonus_next/features/charts/data/repositories/sqlite_chart_correction_store.dart';
import 'package:sonus_next/features/charts/data/services/removed_stream_purge.dart';
import 'package:sonus_next/features/charts/domain/models/chart_correction_request.dart';
import 'package:sonus_next/features/library/data/repositories/sqlite_deletion_journal_reader.dart';
import 'package:sonus_next/features/recovery/application/services/restore_ledger_filter.dart';

const _fth = ChartCorrectionSong(
  songId: 'song-fth',
  title: 'FTH (Thumb In Thumb Out)',
  artistName: 'RealDimez',
);

/// The removals were made Dec 10 at 20:04 and 20:05 UTC.
final _firstRemoval = DateTime.utc(2026, 12, 10, 20, 4);

var _n = 0;

Future<String> _play(Database db, String songId, DateTime at) async {
  final n = ++_n;
  final stamp = at.toUtc().toIso8601String();
  final end = at.add(const Duration(minutes: 3)).toUtc().toIso8601String();
  await db.insert(DatabaseTables.playbackSessions, {
    'id': 'session-$n',
    'song_id': songId,
    'artist_id': 'artist',
    'album_id': 'album',
    'album_edition_id': 'edition',
    'song_title': songId,
    'artist_name': 'Artist',
    'album_title': 'Album',
    'album_edition_title': 'Album',
    'started_at': stamp,
    'ended_at': end,
    'listened_duration_ms': 180000,
    'track_duration_ms': 180000,
    'final_position_ms': 180000,
    'end_reason': 'completed',
    'source_context': 'library',
    'created_at': stamp,
    'updated_at': stamp,
  });
  await db.insert(DatabaseTables.playbackListeningSegments, {
    'id': 'segment-$n',
    'playback_session_id': 'session-$n',
    'started_at': stamp,
    'ended_at': end,
    'listened_duration_ms': 180000,
    'created_at': stamp,
    'updated_at': stamp,
  });
  await db.insert(DatabaseTables.qualifiedPlays, {
    'id': 'play-$n',
    'playback_session_id': 'session-$n',
    'song_id': songId,
    'artist_id': 'artist',
    'album_id': 'album',
    'album_edition_id': 'edition',
    'qualified_at': stamp,
    'listened_duration_ms': 180000,
    'track_duration_ms': 180000,
    'created_at': stamp,
  });
  return 'play-$n';
}

/// What every statistic and chart reads, to compare before and after.
Future<Map<String, Object?>> _figures(AppDatabase app) async {
  final db = await app.database;
  final store = SqliteChartCorrectionStore(app);
  final plays = SqliteQualifiedPlayRepository(
    QualifiedPlayDao(db),
    appDatabase: app,
  );
  final summary = await AnalyticsSummaryService(qualifiedPlays: plays).load(
    period: AnalyticsPeriod.lifetime,
    referenceLocal: DateTime(2026, 12, 12, 12),
  );
  return {
    'counted': [for (final p in await plays.getAll()) p.id]..sort(),
    'streams': summary.qualifiedStreamCount,
    'minutes': summary.qualifiedListeningDuration,
    'fth': await store.effectiveTotal(_fth.songId),
    'other': await store.effectiveTotal('song-other'),
    'directory': [
      for (final s in await store.songDirectory()) '${s.songId}:${s.total}',
    ],
    'ledger': [
      for (final c in await store.history())
        '${c.id}:${c.kind.name}:${c.previousTotal}->${c.resultingTotal}:'
            '${c.playCount}',
    ],
  };
}

void main() {
  sqfliteFfiInit();

  late Directory dir;
  late String path;
  late AppDatabase app;
  late List<String> fth;
  late List<String> kept;
  var now = _firstRemoval;

  SqliteChartCorrectionStore store() =>
      SqliteChartCorrectionStore(app, nowUtc: () => now);
  RemovedStreamPurge purge() => RemovedStreamPurge(app, nowUtc: () => now);
  Future<Database> db() => app.database;

  Future<int> count(String table, [String where = '1']) async =>
      (await (await db()).rawQuery(
            'SELECT COUNT(*) AS n FROM $table WHERE $where',
          )).single['n']!
          as int;

  /// What AllTimeMomentService records once it has worked out a
  /// correction's effects on Moments.
  Future<void> effectsRecorded() async {
    final d = await db();
    for (final row in await d.query(DatabaseTables.chartCorrections)) {
      await d.insert(DatabaseTables.chartCorrectionEffectMarks, {
        'entry_id': row['id'],
        'processed_at_utc': now.toIso8601String(),
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    }
  }

  Future<void> removeAsOnDec10() async {
    now = _firstRemoval;
    await store().apply(
      RemoveSessionsRequest(id: 'r1', song: _fth, playIds: fth.take(13)),
    );
    now = _firstRemoval.add(const Duration(minutes: 1));
    await store().apply(
      RemoveSessionsRequest(id: 'r2', song: _fth, playIds: fth.skip(13)),
    );
  }

  setUp(() async {
    _n = 0;
    now = _firstRemoval;
    dir = await Directory.systemTemp.createTemp('sonus-purge-');
    path = '${dir.path}/sonus.db';
    app = AppDatabase(databaseFactory: databaseFactoryFfi, databasePath: path);
    final d = await db();
    fth = [
      for (var i = 0; i < 11; i++)
        await _play(d, _fth.songId, DateTime.utc(2026, 12, 8, 21, i * 3)),
      for (var i = 0; i < 2; i++)
        await _play(d, _fth.songId, DateTime.utc(2026, 12, 9, 1, 50 + i * 3)),
      await _play(d, _fth.songId, DateTime.utc(2026, 12, 10, 13, 9)),
    ];
    kept = [
      await _play(d, _fth.songId, DateTime.utc(2026, 12, 11, 21, 24)),
      await _play(d, 'song-other', DateTime.utc(2026, 12, 9, 12)),
    ];
  });

  tearDown(() async {
    await app.close();
    await dir.delete(recursive: true);
  });

  group('earlier removals (made before permanent removal began)', () {
    setUp(() async {
      await removeAsOnDec10();
      await effectsRecorded();
      // This build runs for the first time after them.
      now = DateTime.utc(2026, 12, 12, 9);
    });

    test(
      'are listed exactly, and never deleted without confirmation',
      () async {
        final plan = await purge().plan();
        expect(plan.earlier.map((s) => s.playId), fth);
        expect(plan.automatic, isEmpty);
        expect(plan.waiting, isEmpty);
        expect(plan.earlier.first.songTitle, _fth.title);

        final automatic = await purge().purgeAutomatic();
        expect(automatic.sessions, 0);
        expect(await count(DatabaseTables.playbackSessions), 16);
      },
    );

    test('the confirmed deletion deletes exactly the 14 removed sessions, '
        'their segments and plays, and changes no figure', () async {
      final before = await _figures(app);

      final result = await purge().purgeEarlier(expectedSessions: 14);

      expect(result.sessions, 14);
      expect(result.segments, 14);
      expect(result.corrections, 2);
      final ids = {for (final id in fth) "'$id'"}.join(', ');
      expect(await count(DatabaseTables.qualifiedPlays, 'id IN ($ids)'), 0);
      expect(await count(DatabaseTables.playbackSessions), 2);
      expect(await count(DatabaseTables.playbackListeningSegments), 2);
      expect({
        for (final r in await (await db()).query(DatabaseTables.qualifiedPlays))
          r['id'],
      }, kept.toSet());
      // Every count, chart total, statistic and ledger entry is unchanged:
      // the removed streams already counted nowhere.
      expect(await _figures(app), before);
      // The audit record stays whole: both removals and all 14 plays.
      expect(await count(DatabaseTables.chartCorrections), 2);
      expect(await count(DatabaseTables.chartCorrectionPlays), 14);
      // Tombstones: ids only, one operation per removal.
      expect(
        await count(
          DatabaseTables.libraryDeletionLedger,
          "entity_type = 'playbackSession'",
        ),
        14,
      );
      expect(
        await count(
          DatabaseTables.libraryDeletionLedger,
          "entity_type = 'qualifiedPlay'",
        ),
        14,
      );
      final journal = await (await db()).query(
        DatabaseTables.libraryDeletionJournal,
        orderBy: 'id',
      );
      expect(journal.map((r) => r['id']), [
        RemovedStreamPurge.operationFor('r1'),
        RemovedStreamPurge.operationFor('r2'),
      ]);
      expect(journal.map((r) => r['target_type']).toSet(), {
        RemovedStreamPurge.targetType,
      });
      expect(journal.map((r) => r['rebuilt_weeks']).toSet(), {'[]'});
      // No week is recalculated and the Moments cutoff does not move.
      final reader = SqliteDeletionJournalReader(() => app.database);
      expect(await reader.momentsCutoff(), isNull);
      expect(await reader.recalculatedWeeks(), isEmpty);
    });

    test('a confirmation that no longer matches deletes nothing', () async {
      await expectLater(
        purge().purgeEarlier(expectedSessions: 13),
        throwsStateError,
      );
      expect(await count(DatabaseTables.playbackSessions), 16);
      expect(await count(DatabaseTables.libraryDeletionLedger), 0);
    });

    test('deleting again is a no-op: idempotent', () async {
      await purge().purgeEarlier(expectedSessions: 14);
      final ledger = await count(DatabaseTables.libraryDeletionLedger);

      expect((await purge().purgeAutomatic()).sessions, 0);
      await expectLater(
        purge().purgeEarlier(expectedSessions: 14),
        throwsStateError,
      );
      expect((await purge().purgeEarlier(expectedSessions: 0)).sessions, 0);
      expect(await count(DatabaseTables.libraryDeletionLedger), ledger);
      expect(await count(DatabaseTables.playbackSessions), 2);
    });

    test('they stay deleted after a restart', () async {
      await purge().purgeEarlier(expectedSessions: 14);
      await app.close();
      app = AppDatabase(
        databaseFactory: databaseFactoryFfi,
        databasePath: path,
      );
      expect(await count(DatabaseTables.playbackSessions), 2);
      expect((await purge().plan()).earlier, isEmpty);
      expect(await store().effectiveTotal(_fth.songId), 1);
    });

    test('restoring an older backup that still holds them never brings them '
        'back', () async {
      // A backup made before the deletion: all 16 sessions.
      final d = await db();
      final backup = {
        for (final table in [
          DatabaseTables.playbackSessions,
          DatabaseTables.playbackListeningSegments,
          DatabaseTables.qualifiedPlays,
        ])
          table: await d.query(table),
      };
      await purge().purgeEarlier(expectedSessions: 14);

      final filtered = (await RestoreLedgerFilter.load(
        await db(),
      )).apply(backup);

      expect(
        filtered.tables[DatabaseTables.qualifiedPlays]!.map((r) => r['id']),
        unorderedEquals(kept),
      );
      expect(filtered.tables[DatabaseTables.playbackSessions], hasLength(2));
      expect(
        filtered.tables[DatabaseTables.playbackListeningSegments],
        hasLength(2),
      );
      expect(filtered.removed[DatabaseTables.playbackSessions], 14);
    });
  });

  group('removals made since permanent removal began', () {
    setUp(() async {
      // This build ran before the removals.
      now = DateTime.utc(2026, 12, 10, 12);
      await purge().ensureStart();
      await removeAsOnDec10();
    });

    test('wait until their effects on Moments are recorded', () async {
      final plan = await purge().plan();
      expect(plan.waiting, hasLength(14));
      expect((await purge().purgeAutomatic()).sessions, 0);
      expect(await count(DatabaseTables.playbackSessions), 16);
    });

    test(
      'are deleted without asking once their effects are recorded',
      () async {
        await effectsRecorded();
        final before = await _figures(app);

        final result = await purge().purgeAutomatic();

        expect(result.sessions, 14);
        expect(await count(DatabaseTables.playbackSessions), 2);
        expect(await _figures(app), before);
        expect((await purge().purgeAutomatic()).sessions, 0);
      },
    );

    test('a removal can no longer be undone; adjustments still can', () async {
      await expectLater(
        store().apply(
          const UndoCorrectionRequest(id: 'u1', correctionId: 'r1'),
        ),
        throwsA(
          isA<ChartCorrectionRejected>().having(
            (r) => r.problem,
            'problem',
            ChartCorrectionProblem.removalIsPermanent,
          ),
        ),
      );
      now = DateTime.utc(2026, 12, 11, 23);
      final adjust = await store().apply(
        const AdjustStreamsRequest(id: 'a1', song: _fth, amount: 1),
      );
      await store().apply(
        UndoCorrectionRequest(id: 'u2', correctionId: adjust.correction.id),
      );
      expect(await store().effectiveTotal(_fth.songId), 1);
    });
  });
}
