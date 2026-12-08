// App Update 1.5 Expression (B7): one effective total everywhere. After
// any correction the Sonus 100 (rank and streams), the ledger and Song
// Stats agree; a play delivered again by sync never brings a removed
// stream back; an undo after new plays keeps them; a recorded week is
// never rewritten.
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/core/database/database_tables.dart';
import 'package:sonus_next/core/events/library_change_signal.dart';
import 'package:sonus_next/features/analytics/data/daos/playback_session_dao.dart';
import 'package:sonus_next/features/analytics/data/daos/qualified_play_dao.dart';
import 'package:sonus_next/features/analytics/data/repositories/sqlite_playback_session_repository.dart';
import 'package:sonus_next/features/analytics/data/repositories/sqlite_qualified_play_repository.dart';
import 'package:sonus_next/features/charts/application/services/all_time_chart_service.dart';
import 'package:sonus_next/features/charts/application/services/chart_correction_service.dart';
import 'package:sonus_next/features/charts/application/services/sonus100_history_service.dart';
import 'package:sonus_next/features/charts/data/repositories/sqlite_chart_correction_store.dart';
import 'package:sonus_next/features/charts/data/repositories/sqlite_chart_repository.dart';
import 'package:sonus_next/features/charts/data/repositories/sqlite_sonus100_history_store.dart';
import 'package:sonus_next/features/charts/domain/entities/all_time_chart.dart';
import 'package:sonus_next/features/charts/domain/models/chart_correction_request.dart';
import 'package:sonus_next/features/charts/domain/models/chart_type.dart';
import 'package:sonus_next/features/charts/domain/models/chart_view_size.dart';
import 'package:sonus_next/features/library/data/daos/library_query_dao.dart';
import 'package:sonus_next/features/library/data/repositories/sqlite_library_query_repository.dart';
import 'package:sonus_next/features/song_stats/application/song_stats_service.dart';
import 'package:sonus_next/features/song_stats/data/sqlite_song_listening_records.dart';

import '../support/qualified_play_fixtures.dart';

ChartCorrectionSong _song(String id) =>
    ChartCorrectionSong(songId: id, title: id, artistName: 'Artist');

void main() {
  sqfliteFfiInit();

  late AppDatabase database;
  late DateTime now; // local
  late SqliteChartCorrectionStore store;
  late ChartCorrectionService corrections;
  var plays = 0;
  var requests = 0;

  setUp(() async {
    database = AppDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    // 2026-11-01 is a Sunday: chart weeks start then, local time.
    now = DateTime(2026, 11, 10, 12);
    plays = 0;
    requests = 0;
    store = SqliteChartCorrectionStore(database, nowUtc: () => now.toUtc());
    corrections = ChartCorrectionService(
      store: store,
      changes: LibraryChangeSignal(),
    );
  });
  tearDown(() => database.close());

  Future<List<String>> listen(String song, int count, DateTime from) async {
    final db = await database.database;
    return [
      for (var i = 0; i < count; i++)
        await insertQualifiedPlay(
          db,
          songId: song,
          songTitle: song,
          at: from.add(Duration(minutes: i)),
          number: ++plays,
        ),
    ];
  }

  Future<AllTimeChartService> chartService() async {
    final db = await database.database;
    return AllTimeChartService(
      qualifiedPlays: SqliteQualifiedPlayRepository(QualifiedPlayDao(db)),
      library: SqliteLibraryQueryRepository(LibraryQueryDao(db)),
      playbackSessions: SqlitePlaybackSessionRepository(PlaybackSessionDao(db)),
      corrections: store,
    );
  }

  Future<AllTimeChart> sonus100() async => (await chartService()).load(
    chartType: ChartType.songs,
    referenceLocal: now,
    viewSize: ChartViewSize.top200,
  );

  Future<String> correct(
    ChartCorrectionRequest Function(String id) make,
  ) async {
    final outcome = await corrections.apply(make('request-${++requests}'));
    return outcome.correction.id;
  }

  /// Every place a song's lifetime total is shown, as (rank, streams).
  Future<void> expectAgreement(Map<String, (int, int)> expected) async {
    final db = await database.database;
    final chart = await sonus100();
    final stats = SongStatsService(
      charts: SqliteChartRepository(database),
      records: () async => SqliteSongListeningRecords(db),
      library: SqliteLibraryQueryRepository(LibraryQueryDao(db)),
      careerSongs: sonus100,
      nowLocal: () => now,
      corrections: store,
    );
    for (final MapEntry(key: song, value: (rank, streams))
        in expected.entries) {
      final entry = chart.entries.firstWhere((e) => e.entity.entityId == song);
      expect(
        (entry.rank, entry.qualifiedStreamCount),
        (rank, streams),
        reason: 'Sonus 100: $song',
      );
      expect(
        await store.effectiveTotal(song),
        streams,
        reason: 'ledger: $song',
      );
      final songStats = await stats.load(song);
      expect(songStats.listening.streams, streams, reason: 'Song Stats: $song');
      expect(songStats.chart.career?.rank, rank, reason: 'Song Stats rank');
    }
  }

  test('a count correction moves the song on the Sonus 100, in the ledger '
      'and in Song Stats alike', () async {
    await listen('alpha', 10, DateTime(2026, 11, 2, 9));
    await listen('bravo', 8, DateTime(2026, 11, 3, 9));
    await expectAgreement({'alpha': (1, 10), 'bravo': (2, 8)});

    await correct(
      (id) => AdjustStreamsRequest(id: id, song: _song('alpha'), amount: 4),
    );
    await expectAgreement({'bravo': (1, 8), 'alpha': (2, 6)});
  });

  // B7 release hardening: adjustments and resets change lifetime totals
  // only (no play is named, so no week's listening changes); a session
  // removal takes those plays out of every per-play reading too.
  test('aggregate corrections never change weekly listening; removed '
      'sessions do', () async {
    final alpha = await listen('alpha', 10, DateTime(2026, 11, 2, 9));
    Future<(int, int)> read() async {
      final db = await database.database;
      final stats = await SongStatsService(
        charts: SqliteChartRepository(database),
        records: () async => SqliteSongListeningRecords(db),
        library: SqliteLibraryQueryRepository(LibraryQueryDao(db)),
        careerSongs: sonus100,
        nowLocal: () => now,
        corrections: store,
      ).load('alpha');
      final week = stats.listening.weeks.singleWhere(
        (w) => w.weekStartLocal == DateTime(2026, 11, 1),
      );
      return (stats.listening.streams, week.streams);
    }

    expect(await read(), (10, 10));
    await correct(
      (id) => AdjustStreamsRequest(id: id, song: _song('alpha'), amount: 4),
    );
    expect(await read(), (6, 10), reason: 'lifetime only');
    await correct(
      (id) => RemoveSessionsRequest(
        id: id,
        song: _song('alpha'),
        playIds: alpha.take(2),
      ),
    );
    expect(await read(), (4, 8), reason: 'both');
  });

  test('removed sessions stay removed when sync delivers the same plays '
      'again; a new play from another device counts', () async {
    final bravo = await listen('bravo', 5, DateTime(2026, 11, 3, 9));
    await listen('alpha', 4, DateTime(2026, 11, 2, 9));
    await correct(
      (id) => RemoveSessionsRequest(
        id: id,
        song: _song('bravo'),
        playIds: bravo.take(2),
      ),
    );
    await expectAgreement({'alpha': (1, 4), 'bravo': (2, 3)});

    // The cloud archive's apply: first copy stands (insert or ignore).
    final db = await database.database;
    final rows = await db.query(
      DatabaseTables.qualifiedPlays,
      where: 'id IN (?, ?)',
      whereArgs: bravo.take(2).toList(),
    );
    for (final row in rows) {
      await db.insert(
        DatabaseTables.qualifiedPlays,
        row,
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
    }
    await expectAgreement({'alpha': (1, 4), 'bravo': (2, 3)});

    now = DateTime(2026, 11, 10, 13);
    await listen('bravo', 2, DateTime(2026, 11, 10, 12, 30));
    await expectAgreement({'bravo': (1, 5), 'alpha': (2, 4)});
  });

  test('reset, new plays, then undo: the plays since are kept, nothing '
      'stale is written back', () async {
    await listen('alpha', 10, DateTime(2026, 11, 2, 9));
    await listen('bravo', 3, DateTime(2026, 11, 3, 9));
    final reset = await correct(
      (id) => ResetSongRequest(id: id, song: _song('alpha')),
    );
    await expectAgreement({'bravo': (1, 3)});
    expect(await store.effectiveTotal('alpha'), 0);

    now = DateTime(2026, 11, 10, 14);
    await listen('alpha', 2, DateTime(2026, 11, 10, 13));
    await expectAgreement({'bravo': (1, 3), 'alpha': (2, 2)});

    now = DateTime(2026, 11, 10, 15);
    await correct((id) => UndoCorrectionRequest(id: id, correctionId: reset));
    await expectAgreement({'alpha': (1, 12), 'bravo': (2, 3)});
  });

  test('a repeated request changes the total once', () async {
    await listen('alpha', 6, DateTime(2026, 11, 2, 9));
    final request = AdjustStreamsRequest(
      id: 'same-tap',
      song: _song('alpha'),
      amount: 2,
    );
    expect((await corrections.apply(request)).alreadyMade, isFalse);
    expect((await corrections.apply(request)).alreadyMade, isTrue);
    await expectAgreement({'alpha': (1, 4)});
  });

  test('a recorded week keeps its standings after a correction; the '
      'corrected standings are a separate view', () async {
    final alpha = await listen('alpha', 5, DateTime(2026, 11, 2, 9));
    await listen('bravo', 4, DateTime(2026, 11, 3, 9));
    final charts = await chartService();
    Sonus100HistoryService history() => Sonus100HistoryService(
      inputs: charts.inputs,
      store: SqliteSonus100HistoryStore(database),
      nowLocal: () => now,
      correctedSince: store.correctedSince,
    );
    now = DateTime(2026, 11, 4, 12);
    await history().recordDueWeeks(); // the history begins this week
    now = DateTime(2026, 11, 10, 12);
    expect(await history().recordDueWeeks(), 1);
    final start = DateTime(2026, 11, 1).toUtc();

    await correct(
      (id) => RemoveSessionsRequest(
        id: id,
        song: _song('alpha'),
        playIds: alpha.take(3),
      ),
    );

    final recorded = (await history().week(ChartType.songs, start))!;
    expect(recorded.isRecorded, isTrue);
    expect(recorded.correctedSinceRecorded, isTrue);
    expect(
      recorded.entries.map((e) => (e.entity.entityId, e.lifetimeStreams)),
      [('alpha', 5), ('bravo', 4)],
    );
    final view = (await history().week(
      ChartType.songs,
      start,
      corrected: true,
    ))!;
    expect(view.entries.map((e) => (e.entity.entityId, e.lifetimeStreams)), [
      ('bravo', 4),
      ('alpha', 2),
    ]);
    await expectAgreement({'bravo': (1, 4), 'alpha': (2, 2)});
  });
}
