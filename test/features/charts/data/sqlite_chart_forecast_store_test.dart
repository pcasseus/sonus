// Sonus App Update 1.6: each forecast edition is published once, read-only,
// apart from the official charts.
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/core/database/database_tables.dart';
import 'package:sonus_next/features/charts/application/services/all_time_chart_service.dart';
import 'package:sonus_next/features/charts/application/services/chart_forecast_service.dart';
import 'package:sonus_next/features/charts/data/repositories/sqlite_chart_forecast_store.dart';
import 'package:sonus_next/features/charts/domain/forecast/chart_forecast.dart';
import 'package:sonus_next/features/charts/domain/models/chart_entity_snapshot.dart';
import 'package:sonus_next/features/charts/domain/models/chart_type.dart';
import 'package:sonus_next/features/charts/domain/services/chart_ranking_engine.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

ChartForecast forecast(ForecastEdition edition, {int projected = 50}) =>
    ChartForecast(
      chartType: ChartType.songs,
      edition: edition,
      weekStartUtc: DateTime.utc(2026, 12, 6, 5),
      weekEndUtc: DateTime.utc(2026, 12, 13, 5),
      generatedAtUtc: DateTime.utc(2026, 12, 9, 12),
      status: ForecastStatus.ready,
      chartSize: 100,
      weekPlayCount: 30,
      entries: [
        ForecastEntry(
          rank: 1,
          entityId: 'song-1',
          title: 'One',
          artistName: 'Artist',
          currentTotal: 40,
          projectedTotal: projected,
          lowTotal: 45,
          highTotal: 55,
          bestRank: 1,
          worstRank: 2,
          weekStreams: 10,
          previousRank: 3,
          peakRank: 2,
          weeksOnChart: 4,
          movement: ForecastMovement.up,
        ),
      ],
    );

void main() {
  sqfliteFfiInit();
  late AppDatabase app;
  late SqliteChartForecastStore store;

  setUp(() async {
    app = AppDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    await app.database;
    store = SqliteChartForecastStore(app);
  });
  tearDown(() => app.close());

  test('an edition is published once and never overwritten', () async {
    expect(await store.publish(forecast(ForecastEdition.early)), isTrue);
    expect(
      await store.publish(forecast(ForecastEdition.early, projected: 99)),
      isFalse,
    );
    final read = await store.read(
      ChartType.songs,
      DateTime.utc(2026, 12, 6, 5),
      ForecastEdition.early,
    );
    expect(read!.entries.single.projectedTotal, 50);
    expect(read.entries.single.movement, ForecastMovement.up);
    expect(read.entries.single.previousRank, 3);
  });

  test(
    'later editions sit beside earlier ones as separate snapshots',
    () async {
      await store.publish(forecast(ForecastEdition.early));
      await store.publish(forecast(ForecastEdition.midweek, projected: 60));
      final editions = await store.editions(ChartType.songs);
      expect(editions.map((e) => e.edition), [
        ForecastEdition.early,
        ForecastEdition.midweek,
      ]);
      expect(await store.editions(ChartType.albums), isEmpty);
    },
  );

  test(
    'a published edition cannot be changed, and charts are untouched',
    () async {
      await store.publish(forecast(ForecastEdition.early));
      final db = await app.database;
      await expectLater(
        db.update(DatabaseTables.chartForecastEntries, {'projected_total': 1}),
        throwsA(isA<DatabaseException>()),
      );
      expect(await db.query(DatabaseTables.chartSnapshots), isEmpty);
      expect(await db.query(DatabaseTables.chartEntries), isEmpty);
    },
  );

  test('the service publishes only the edition due, once', () async {
    var reads = 0;
    final service = ChartForecastService(
      store: store,
      now: () => DateTime(2026, 12, 9, 12),
      inputs: (type) async {
        reads++;
        return LifetimeChartInputs(
          events: [
            for (var s = 0; s < 12; s++)
              for (var i = 0; i < 3 + s; i++)
                ChartRankingEvent(
                  entityId: 's$s',
                  qualifiedAt: DateTime.utc(2026, 12, 7, 12, i),
                ),
          ],
          entities: {
            for (var s = 0; s < 12; s++)
              's$s': ChartEntitySnapshot(
                entityId: 's$s',
                title: 'Song $s',
                artistName: 'Artist',
              ),
          },
          playCount: 0,
        );
      },
    );
    expect(await service.captureDue(), 2);
    expect(reads, 2);
    expect(await service.captureDue(), 0);
    expect(reads, 2, reason: 'a published edition is never worked out again');
    final latest = await service.latest(ChartType.songs);
    expect(latest!.edition, ForecastEdition.midweek);
    expect(latest.entries.first.entityId, 's11');
  });

  // Device QA (App Update 1.6): a first launch before any listening (a new
  // install, or before a restore) published this week's edition as "not
  // enough listening", and that empty edition then stood for the whole
  // week. An empty edition holds no positions, so it gives way to the
  // first projection; an edition with positions is never replaced.
  test('an edition published without enough listening gives way to the '
      'first real projection, then stands', () async {
    var songs = 0;
    LifetimeChartInputs inputs(ChartType type) => LifetimeChartInputs(
      events: [
        for (var s = 0; s < songs; s++)
          for (var i = 0; i < 3 + s; i++)
            ChartRankingEvent(
              entityId: 's$s',
              qualifiedAt: DateTime.utc(2026, 12, 7, 12, i),
            ),
      ],
      entities: {
        for (var s = 0; s < songs; s++)
          's$s': ChartEntitySnapshot(
            entityId: 's$s',
            title: 'Song $s',
            artistName: 'Artist',
          ),
      },
      playCount: 0,
    );
    final service = ChartForecastService(
      store: store,
      now: () => DateTime(2026, 12, 9, 12),
      inputs: (type) async => inputs(type),
    );

    expect(await service.captureDue(), 2);
    expect(
      (await service.latest(ChartType.songs))!.status,
      ForecastStatus.insufficientData,
    );
    // Still not enough: nothing is written again.
    expect(await service.captureDue(), 0);

    songs = 12;
    expect(await service.captureDue(), 2);
    final ready = await service.latest(ChartType.songs);
    expect(ready!.status, ForecastStatus.ready);
    expect(ready.entries.first.entityId, 's11');
    expect(await store.editions(ChartType.songs), hasLength(1));

    songs = 0;
    expect(await service.captureDue(), 0);
    expect(
      (await service.latest(ChartType.songs))!.entries.first.entityId,
      's11',
      reason: 'an edition with positions is never replaced',
    );
  });
}
