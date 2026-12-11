// App Update 1.5 Expression (B7): the lifetime Sonus 100's weekly history.
// Weeks are recorded once at their close from the week the history began;
// earlier weeks are offered only as labelled reconstructions; a recorded
// week never changes.
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/features/charts/application/services/all_time_chart_service.dart';
import 'package:sonus_next/features/charts/application/services/sonus100_history_service.dart';
import 'package:sonus_next/features/charts/data/repositories/sqlite_sonus100_history_store.dart';
import 'package:sonus_next/features/charts/domain/models/chart_entity_snapshot.dart';
import 'package:sonus_next/features/charts/domain/models/chart_movement.dart';
import 'package:sonus_next/features/charts/domain/models/chart_type.dart';
import 'package:sonus_next/features/charts/domain/models/sonus100_week.dart';
import 'package:sonus_next/features/charts/domain/services/chart_ranking_engine.dart';

// 2026-11-01 is a Sunday; chart weeks start on Sunday, local time.
DateTime day(int d, [int hour = 12]) => DateTime(2026, 11, d, hour);

void main() {
  sqfliteFfiInit();

  late AppDatabase database;
  late SqliteSonus100HistoryStore store;
  late DateTime now;
  late List<ChartRankingEvent> events;

  ChartRankingEvent play(String id, DateTime at) => ChartRankingEvent(
    entityId: id,
    qualifiedAt: at.toUtc(),
    sourceEventId: 'play-$id-${at.toIso8601String()}',
  );

  Future<LifetimeChartInputs> inputs(ChartType type) async =>
      LifetimeChartInputs(
        events: List.of(events),
        entities: {
          for (final id in {for (final e in events) e.entityId})
            id: ChartEntitySnapshot(
              entityId: id,
              title: 'Title $id',
              artistName: 'Artist $id',
            ),
        },
        playCount: events.where((e) => !e.isCorrection).length,
      );

  Sonus100HistoryService service({Sonus100CorrectedSince? correctedSince}) =>
      Sonus100HistoryService(
        inputs: inputs,
        store: store,
        nowLocal: () => now,
        correctedSince: correctedSince,
      );

  setUp(() async {
    database = AppDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    store = SqliteSonus100HistoryStore(database);
    events = [
      for (var i = 0; i < 3; i++) play('a', day(3).add(Duration(hours: i))),
      play('b', day(4)),
    ];
  });
  tearDown(() => database.close());

  test(
    'begins with the week in progress and records nothing earlier',
    () async {
      now = day(17);
      expect(await service().recordDueWeeks(), 0);

      final state = (await store.readState())!;
      expect(state.firstWeekStartUtc, DateTime(2026, 11, 15).toUtc());
      expect(await store.recordedWeeks(ChartType.songs), isEmpty);
    },
  );

  test('records each closed week once, both charts, as it stood', () async {
    now = day(17);
    await service().recordDueWeeks();
    events.add(play('b', day(18)));
    events.add(play('b', day(19)));

    now = day(23);
    expect(await service().recordDueWeeks(), 1);
    expect(await service().recordDueWeeks(), 0, reason: 'idempotent');

    final weeks = await store.recordedWeeks(ChartType.songs);
    expect(weeks.single.weekStartUtc, DateTime(2026, 11, 15).toUtc());
    expect(weeks.single.weekEndUtc, DateTime(2026, 11, 22).toUtc());
    expect(weeks.single.sourcePlayCount, 6);
    expect(await store.recordedWeeks(ChartType.albums), hasLength(1));

    final week = (await service().week(
      ChartType.songs,
      weeks.single.weekStartUtc,
    ))!;
    expect(week.source, Sonus100WeekSource.recorded);
    expect(
      week.entries.map((e) => (e.entity.entityId, e.rank, e.lifetimeStreams)),
      [('a', 1, 3), ('b', 2, 3)],
    );
    expect(week.entries.first.movement, ChartMovement.same);
    expect(week.entries.first.weeksOnChart, 3);
  });

  test(
    'a recorded week never changes; the corrected view is separate',
    () async {
      now = day(17);
      await service().recordDueWeeks();
      now = day(23);
      await service().recordDueWeeks();
      final start = DateTime(2026, 11, 15).toUtc();

      // A play from another device, heard before the close, arrives later.
      events.add(play('b', day(20)));
      events.add(play('b', day(20, 13)));
      events.add(play('b', day(20, 14)));

      final recorded = (await service(
        correctedSince: ({required weekEndUtc, required recordedAtUtc}) async =>
            true,
      ).week(ChartType.songs, start))!;
      expect(recorded.isRecorded, isTrue);
      expect(recorded.correctedSinceRecorded, isTrue);
      expect(recorded.entries.first.entity.entityId, 'a');

      final corrected = (await service().week(
        ChartType.songs,
        start,
        corrected: true,
      ))!;
      expect(corrected.source, Sonus100WeekSource.reconstructed);
      expect(corrected.entries.first.entity.entityId, 'b');
    },
  );

  // B7 release hardening: late listening is a historical-data revision.
  test('a late play heard before the close marks the recorded week as '
      'revised and leaves its record as it was', () async {
    now = day(17);
    await service().recordDueWeeks();
    now = day(23);
    await service().recordDueWeeks();
    final start = DateTime(2026, 11, 15).toUtc();

    final unchanged = (await service().week(ChartType.songs, start))!;
    expect(unchanged.revisedSinceRecorded, isFalse);
    expect(unchanged.changedSinceRecorded, isFalse);

    // Heard on Nov 20 on another device; synced on Nov 24.
    events.add(play('b', day(20)));
    final revised = (await service().week(ChartType.songs, start))!;
    expect(revised.isRecorded, isTrue);
    expect(revised.revisedSinceRecorded, isTrue);
    expect(revised.correctedSinceRecorded, isFalse);
    expect(revised.entries.map((e) => (e.entity.entityId, e.lifetimeStreams)), [
      ('a', 3),
      ('b', 1),
    ], reason: 'the record is kept as it was');
    final current = (await service().week(
      ChartType.songs,
      start,
      corrected: true,
    ))!;
    expect(current.source, Sonus100WeekSource.reconstructed);
    expect(current.entries.map((e) => (e.entity.entityId, e.lifetimeStreams)), [
      ('a', 3),
      ('b', 2),
    ]);

    // A play heard after the close revises nothing.
    events.removeLast();
    events.add(play('b', day(24)));
    expect(
      (await service().week(ChartType.songs, start))!.revisedSinceRecorded,
      isFalse,
    );
  });

  test('the calendar runs from the week of the first stream; weeks before '
      'the history began are reconstructions', () async {
    now = day(17);
    await service().recordDueWeeks();
    now = day(30);
    await service().recordDueWeeks();

    final calendar = await service().calendar(ChartType.songs);
    expect(calendar.firstListeningWeekStartUtc, DateTime(2026, 11, 1).toUtc());
    expect(calendar.historyStartUtc, DateTime(2026, 11, 15).toUtc());
    expect(
      calendar.weeks.map((w) => (w.weekStartUtc.toLocal().day, w.source)),
      [
        (22, Sonus100WeekSource.recorded),
        (15, Sonus100WeekSource.recorded),
        (8, Sonus100WeekSource.reconstructed),
        (1, Sonus100WeekSource.reconstructed),
      ],
    );

    final early = (await service().week(
      ChartType.songs,
      DateTime(2026, 11, 1).toUtc(),
    ))!;
    expect(early.source, Sonus100WeekSource.reconstructed);
    expect(early.entries.first.movement, ChartMovement.newEntry);

    // Before the first stream and the week in progress: nothing.
    expect(
      await service().week(ChartType.songs, DateTime(2026, 10, 25).toUtc()),
      isNull,
    );
    expect(
      await service().week(ChartType.songs, DateTime(2026, 11, 29).toUtc()),
      isNull,
    );
  });

  test(
    'a restore during a pass writes nothing; the next pass records it',
    () async {
      now = day(17);
      await service().recordDueWeeks();
      now = day(23);

      final racing = Sonus100HistoryService(
        inputs: (type) async {
          // A backup is restored while the standings are computed.
          await database.mutationCoordinator.runExclusiveRestore(() async {});
          return inputs(type);
        },
        store: store,
        nowLocal: () => now,
      );
      expect(await racing.recordDueWeeks(), 0);
      expect(await service().recordDueWeeks(), 1);
    },
  );

  test('a long absence records at most 26 weeks per pass', () async {
    now = day(17);
    await service().recordDueWeeks();
    now = DateTime(2027, 9, 1);
    expect(await service().recordDueWeeks(), 26);
    expect(await service().recordDueWeeks(), greaterThan(0));
  });

  // App Update 1.6 device QA: Intelligence (Former Number Ones, Records,
  // Sonus Base) reads these weeks. They are the lifetime Sonus 100 at each
  // close, never that week's streams: a song with few plays in a week
  // keeps its lifetime place.
  test('weeks(): every completed week, oldest first, with lifetime places '
      'and recorded weeks as stored', () async {
    // Week of Nov 1: a 3, b 1. Week of Nov 8: b 2 more (b 3 total, a 3).
    events = [
      ...events,
      play('b', day(9)),
      play('b', day(10)),
      play('c', day(11)),
    ];
    now = day(10);
    await service().recordDueWeeks();
    now = day(17);
    await service().recordDueWeeks();

    final weeks = await service().weeks(ChartType.songs);
    expect(weeks.map((w) => w.weekStartUtc), [
      DateTime(2026, 11, 1).toUtc(),
      DateTime(2026, 11, 8).toUtc(),
    ]);
    // In the second week `a` had no plays, yet is still No. 1 for life
    // (it reached 3 first); `c`, one play, is No. 3.
    final second = weeks.last;
    expect(second.entries.map((e) => e.entity.entityId), ['a', 'b', 'c']);
    expect(second.entries.first.lifetimeStreams, 3);
    expect(second.source, Sonus100WeekSource.recorded);
    expect(weeks.first.source, Sonus100WeekSource.reconstructed);
    // The week in progress is not a completed week.
    expect(
      weeks.any((w) => w.weekStartUtc == DateTime(2026, 11, 15).toUtc()),
      isFalse,
    );
  });
}
