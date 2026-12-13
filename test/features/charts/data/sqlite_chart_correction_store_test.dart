// App Update 1.5 Expression (B7): Chart Administration's correction ledger.
// Listening events are never changed; totals apply the ledger when read,
// the same way everywhere; every request is validated, atomic and
// idempotent; an undo never overwrites newer plays.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/core/database/database_tables.dart';
import 'package:sonus_next/core/events/library_change_signal.dart';
import 'package:sonus_next/features/analytics/data/daos/qualified_play_dao.dart';
import 'package:sonus_next/features/analytics/data/repositories/sqlite_qualified_play_repository.dart';
import 'package:sonus_next/features/charts/application/services/chart_correction_service.dart';
import 'package:sonus_next/features/charts/data/repositories/sqlite_chart_correction_store.dart';
import 'package:sonus_next/features/charts/domain/models/chart_correction.dart';
import 'package:sonus_next/features/charts/domain/models/chart_correction_request.dart';
import 'package:sonus_next/features/song_stats/data/sqlite_song_listening_records.dart';

const _song = ChartCorrectionSong(
  songId: 'song-a',
  title: 'Song A',
  artistName: 'Artist A',
);

void main() {
  sqfliteFfiInit();

  late AppDatabase database;
  late DateTime now;
  late SqliteChartCorrectionStore store;
  late LibraryChangeSignal signal;
  late ChartCorrectionService service;
  late List<LibraryChangeKind> notices;
  var playCount = 0;

  Future<String> play(String songId, DateTime at) async {
    final id = 'play-${++playCount}';
    final db = await database.database;
    final stamp = at.toUtc().toIso8601String();
    await db.insert(DatabaseTables.playbackSessions, {
      'id': 'session-$playCount',
      'song_id': songId,
      'artist_id': 'artist',
      'album_id': 'album',
      'album_edition_id': 'edition',
      'song_title': songId,
      'artist_name': 'Artist',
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
      'id': id,
      'playback_session_id': 'session-$playCount',
      'song_id': songId,
      'artist_id': 'artist',
      'album_id': 'album',
      'album_edition_id': 'edition',
      'qualified_at': stamp,
      'listened_duration_ms': 60000,
      'track_duration_ms': 180000,
      'created_at': stamp,
    });
    return id;
  }

  Future<List<String>> plays(String songId, int count, DateTime from) async => [
    for (var i = 0; i < count; i++)
      await play(songId, from.add(Duration(minutes: i))),
  ];

  setUp(() async {
    database = AppDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    now = DateTime.utc(2026, 12, 1, 12);
    playCount = 0;
    store = SqliteChartCorrectionStore(database, nowUtc: () => now);
    signal = LibraryChangeSignal();
    notices = [];
    signal.changes.listen(notices.add);
    service = ChartCorrectionService(store: store, changes: signal);
  });
  tearDown(() => database.close());

  Future<ChartCorrection> apply(ChartCorrectionRequest request) async {
    final outcome = await service.apply(request);
    now = now.add(const Duration(minutes: 5));
    return outcome.correction;
  }

  group('adjust', () {
    test('removes streams from the lifetime total, keeping every play, and '
        'tells screens to reload', () async {
      await plays('song-a', 10, DateTime.utc(2026, 11, 1));
      final preview = await service.preview(
        const AdjustStreamsRequest(id: 'c1', song: _song, amount: 3),
      );
      expect((preview.previousTotal, preview.resultingTotal), (10, 7));

      final made = await apply(
        const AdjustStreamsRequest(
          id: 'c1',
          song: _song,
          amount: 3,
          reason: '  test loop  ',
        ),
      );
      expect(made.countDelta, -3);
      expect((made.previousTotal, made.resultingTotal), (10, 7));
      expect(made.reason, 'test loop');
      expect(await service.effectiveTotal('song-a'), 7);
      expect(notices, [LibraryChangeKind.listeningRecorded]);

      final db = await database.database;
      expect(await db.query(DatabaseTables.qualifiedPlays), hasLength(10));
    });

    test('never below zero, never zero streams, never a negative', () async {
      await plays('song-a', 2, DateTime.utc(2026, 11, 1));
      for (final (amount, problem) in [
        (0, ChartCorrectionProblem.amountTooSmall),
        (-4, ChartCorrectionProblem.amountTooSmall),
        (3, ChartCorrectionProblem.amountAboveTotal),
      ]) {
        await expectLater(
          service.apply(
            AdjustStreamsRequest(id: 'c$amount', song: _song, amount: amount),
          ),
          throwsA(
            isA<ChartCorrectionRejected>().having(
              (e) => e.problem,
              'problem',
              problem,
            ),
          ),
        );
      }
      expect(await service.history(), isEmpty);
      expect(notices, isEmpty);
    });

    test('a repeated request changes nothing', () async {
      await plays('song-a', 5, DateTime.utc(2026, 11, 1));
      const request = AdjustStreamsRequest(id: 'c1', song: _song, amount: 2);
      final first = await service.apply(request);
      final again = await service.apply(request);
      expect(first.alreadyMade, isFalse);
      expect(again.alreadyMade, isTrue);
      expect(again.correction.id, 'c1');
      expect(await service.effectiveTotal('song-a'), 3);
      expect(await service.history(), hasLength(1));
      expect(notices, hasLength(1));

      // The same id for another kind of request is refused.
      await expectLater(
        service.apply(const ResetSongRequest(id: 'c1', song: _song)),
        throwsA(isA<ChartCorrectionRejected>()),
      );
    });
  });

  group('reset', () {
    test('brings the song to zero; streams after it count again', () async {
      await plays('song-a', 6, DateTime.utc(2026, 11, 1));
      final reset = await apply(const ResetSongRequest(id: 'r1', song: _song));
      expect((reset.previousTotal, reset.resultingTotal), (6, 0));
      expect(await service.effectiveTotal('song-a'), 0);

      await plays('song-a', 2, now);
      now = now.add(const Duration(hours: 1));
      expect(await service.effectiveTotal('song-a'), 2);

      await expectLater(
        service.apply(const ResetSongRequest(id: 'r2', song: _song)),
        completes,
      );
      await expectLater(
        service.apply(const ResetSongRequest(id: 'r3', song: _song)),
        throwsA(
          isA<ChartCorrectionRejected>().having(
            (e) => e.problem,
            'problem',
            ChartCorrectionProblem.nothingToReset,
          ),
        ),
      );
    });

    // B7 release hardening: a reset is zero at its instant, by when plays
    // qualified, not by when they reached this device.
    test('a play heard before the reset that arrives later stays inside it; '
        'a duplicate delivery changes nothing; new plays count', () async {
      await plays('song-a', 6, DateTime.utc(2026, 11, 1));
      final resetAt = now;
      await apply(const ResetSongRequest(id: 'r1', song: _song));
      expect(await service.effectiveTotal('song-a'), 0);

      // Heard on Nov 20 on another device, synced after the reset.
      final late = await play('song-a', DateTime.utc(2026, 11, 20));
      expect(await service.effectiveTotal('song-a'), 0);
      final reset = (await store.countCorrections()).single;
      expect(reset.countDelta, -7, reason: 'worked out from the plays now');
      expect(reset.atUtc, resetAt);

      // The same play delivered again (insert-or-ignore, as sync applies).
      final db = await database.database;
      final row = (await db.query(
        DatabaseTables.qualifiedPlays,
        where: 'id = ?',
        whereArgs: [late],
      )).single;
      await db.insert(
        DatabaseTables.qualifiedPlays,
        row,
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
      expect(await service.effectiveTotal('song-a'), 0);

      // Heard after the reset: counts, whenever it arrives.
      await play('song-a', resetAt.add(const Duration(minutes: 1)));
      expect(await service.effectiveTotal('song-a'), 1);

      await apply(const UndoCorrectionRequest(id: 'u1', correctionId: 'r1'));
      expect(await service.effectiveTotal('song-a'), 8);
    });

    test('a removal after a reset, and an adjustment before it, replay in '
        'time order', () async {
      await plays('song-a', 5, DateTime.utc(2026, 11, 1));
      await apply(const AdjustStreamsRequest(id: 'a1', song: _song, amount: 2));
      await apply(const ResetSongRequest(id: 'r1', song: _song));
      await plays('song-a', 4, now);
      now = now.add(const Duration(hours: 1));
      await apply(const AdjustStreamsRequest(id: 'a2', song: _song, amount: 1));
      expect(await service.effectiveTotal('song-a'), 3);
      // A late play from before the first adjustment changes nothing.
      await play('song-a', DateTime.utc(2026, 11, 2));
      expect(await service.effectiveTotal('song-a'), 3);
    });

    test('undo after new streams adds back what the reset removed and keeps '
        'the new streams', () async {
      await plays('song-a', 10, DateTime.utc(2026, 11, 1));
      await apply(const ResetSongRequest(id: 'r1', song: _song));
      await plays('song-a', 2, now);
      now = now.add(const Duration(hours: 1));

      final preview = await service.preview(
        const UndoCorrectionRequest(id: 'u1', correctionId: 'r1'),
      );
      expect((preview.previousTotal, preview.resultingTotal), (2, 12));
      final undo = await apply(
        const UndoCorrectionRequest(id: 'u1', correctionId: 'r1'),
      );
      expect(undo.reversesId, 'r1');
      expect(await service.effectiveTotal('song-a'), 12);

      final history = await service.history(songId: 'song-a');
      expect(history.map((c) => c.id), ['u1', 'r1']);
      expect(history.last.reversedById, 'u1');

      for (final (id, target, problem) in [
        ('u2', 'r1', ChartCorrectionProblem.alreadyUndone),
        ('u3', 'u1', ChartCorrectionProblem.cannotUndoUndo),
        ('u4', 'nope', ChartCorrectionProblem.correctionNotFound),
      ]) {
        await expectLater(
          service.apply(UndoCorrectionRequest(id: id, correctionId: target)),
          throwsA(
            isA<ChartCorrectionRejected>().having(
              (e) => e.problem,
              'problem',
              problem,
            ),
          ),
        );
      }
    });
  });

  group('session removal', () {
    test(
      'excludes the chosen plays from every stream count, keeps the '
      'sessions until its effects are recorded, and cannot be undone',
      () async {
        final ids = await plays('song-a', 4, DateTime.utc(2026, 11, 2));
        await plays('song-b', 1, DateTime.utc(2026, 11, 2));
        final removal = await apply(
          RemoveSessionsRequest(id: 's1', song: _song, playIds: ids.take(2)),
        );
        expect(removal.playCount, 2);
        expect(removal.playIds, ids.take(2));
        expect((removal.previousTotal, removal.resultingTotal), (4, 2));

        final db = await database.database;
        // Every reader that counts streams leaves them out ...
        final repository = SqliteQualifiedPlayRepository(QualifiedPlayDao(db));
        expect(
          (await repository.getAll()).map((p) => p.id),
          isNot(contains(ids.first)),
        );
        expect(await repository.getAll(), hasLength(3));
        expect(
          await SqliteSongListeningRecords(db).qualifiedPlaysForSong('song-a'),
          hasLength(2),
        );
        // ... the sessions stay stored until the removal's effects on
        // Moments are recorded; RemovedStreamPurge deletes them then.
        expect(await db.query(DatabaseTables.playbackSessions), hasLength(5));
        expect(await repository.getById(ids.first), isNotNull);

        final listed = await service.songPlays('song-a');
        expect(listed.where((p) => !p.counted).map((p) => p.playId).toSet(), {
          ids[0],
          ids[1],
        });

        // An excluded play cannot be removed twice.
        await expectLater(
          service.apply(
            RemoveSessionsRequest(id: 's2', song: _song, playIds: [ids.first]),
          ),
          throwsA(isA<ChartCorrectionRejected>()),
        );
        // Nor can another song's play, or none.
        await expectLater(
          service.apply(
            RemoveSessionsRequest(id: 's3', song: _song, playIds: ['play-5']),
          ),
          throwsA(isA<ChartCorrectionRejected>()),
        );
        await expectLater(
          service.apply(
            RemoveSessionsRequest(id: 's4', song: _song, playIds: const []),
          ),
          throwsA(isA<ChartCorrectionRejected>()),
        );

        // 1.6 production polish (owner-approved 2026-12-12): a removal is
        // permanent; its undo is refused and changes nothing.
        await expectLater(
          service.apply(
            const UndoCorrectionRequest(id: 'u1', correctionId: 's1'),
          ),
          throwsA(
            isA<ChartCorrectionRejected>().having(
              (r) => r.problem,
              'problem',
              ChartCorrectionProblem.removalIsPermanent,
            ),
          ),
        );
        expect(await service.effectiveTotal('song-a'), 2);
        expect(await repository.getAll(), hasLength(3));
      },
    );

    test('a failed request writes nothing', () async {
      final ids = await plays('song-a', 2, DateTime.utc(2026, 11, 2));
      await expectLater(
        service.apply(
          RemoveSessionsRequest(
            id: 's1',
            song: _song,
            playIds: [ids.first, 'missing'],
          ),
        ),
        throwsA(isA<ChartCorrectionRejected>()),
      );
      final db = await database.database;
      expect(await db.query(DatabaseTables.chartCorrections), isEmpty);
      expect(await db.query(DatabaseTables.chartCorrectionPlays), isEmpty);
    });
  });

  test('count corrections in force are what the lifetime chart reads; an '
      'undone one is not', () async {
    await plays('song-a', 5, DateTime.utc(2026, 11, 1));
    await apply(const AdjustStreamsRequest(id: 'c1', song: _song, amount: 1));
    await apply(const AdjustStreamsRequest(id: 'c2', song: _song, amount: 2));
    await apply(const UndoCorrectionRequest(id: 'u1', correctionId: 'c1'));
    final corrections = await store.countCorrections();
    expect(corrections.map((c) => (c.id, c.countDelta)), [('c2', -2)]);
    expect(await service.effectiveTotal('song-a'), 3);
  });

  test('a correction of a duplicate follows its merge to the song that '
      'stayed', () async {
    await plays('song-old', 4, DateTime.utc(2026, 11, 1));
    await apply(
      const AdjustStreamsRequest(
        id: 'c1',
        song: ChartCorrectionSong(
          songId: 'song-old',
          title: 'Old',
          artistName: 'Artist',
        ),
        amount: 1,
      ),
    );
    final db = await database.database;
    await db.update(
      DatabaseTables.qualifiedPlays,
      {'song_id': 'song-a'},
      where: 'song_id = ?',
      whereArgs: ['song-old'],
    );
    await db.insert(DatabaseTables.libraryDeletionJournal, {
      'id': 'merge-1',
      'operation': 'duplicateMerge',
      'target_type': 'song',
      'target_id': 'song-old',
      'summary': jsonEncode({
        'songs': {'song-old': 'song-a'},
      }),
      'committed_at': now.toIso8601String(),
    });

    expect((await store.countCorrections()).single.songId, 'song-a');
    expect(await service.effectiveTotal('song-a'), 3);
    expect((await service.history(songId: 'song-a')).single.id, 'c1');
  });

  test('corrected since recorded: only corrections after the record that '
      'change listening before the close', () async {
    final ids = await plays('song-a', 3, DateTime.utc(2026, 11, 2));
    final weekEnd = DateTime.utc(2026, 11, 8);
    final recordedAt = DateTime.utc(2026, 11, 8, 1);
    Future<bool> changed() =>
        store.correctedSince(weekEndUtc: weekEnd, recordedAtUtc: recordedAt);

    await apply(const AdjustStreamsRequest(id: 'c1', song: _song, amount: 1));
    expect(await changed(), isFalse, reason: 'an adjustment is made now');

    await apply(
      RemoveSessionsRequest(id: 's1', song: _song, playIds: [ids.first]),
    );
    expect(await changed(), isTrue);
  });
}
