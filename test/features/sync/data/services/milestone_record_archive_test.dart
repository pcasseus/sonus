// App Update 1.5 milestone records (owner approval 2026-12-09) stay on the
// device: the cloud archive uploads every other all-time Moment as before,
// never one of the three new event types, which a Sonus 1.0 build sharing
// the account could not read. No cloud migration is involved.
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/core/events/library_change_signal.dart';
import 'package:sonus_next/features/charts/data/repositories/sqlite_chart_moment_repository.dart';
import 'package:sonus_next/features/charts/domain/models/chart_entity_snapshot.dart';
import 'package:sonus_next/features/charts/domain/models/chart_type.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_event.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_event_type.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_scope.dart';
import 'package:sonus_next/features/sync/data/services/sqlite_cloud_archive_store.dart';
import 'package:sonus_next/features/sync/domain/models/cloud_archive_record.dart';

final _at = DateTime.utc(2026, 12, 9, 18);

ChartMomentEvent _moment(
  String key,
  ChartMomentEventType type, {
  ChartEntitySnapshot? related,
  int? count,
}) => ChartMomentEvent(
  id: key,
  deduplicationKey: key,
  sourceId: 'play-25',
  chartType: ChartType.songs,
  scope: ChartMomentScope.allTime,
  eventType: type,
  entity: const ChartEntitySnapshot(
    entityId: 'song-open-locket',
    title: 'Open Locket',
    artistId: 'ayo',
    artistName: 'Ayo Nova',
    albumTitle: 'Locket',
  ),
  relatedEntity: related,
  weekStartUtc: DateTime.utc(2026, 12, 6),
  weekEndUtc: DateTime.utc(2026, 12, 13),
  occurredAt: _at,
  createdAt: _at,
  qualifiedStreamCount: count,
  milestoneValue: 25,
);

void main() {
  sqfliteFfiInit();

  late AppDatabase database;

  setUp(() async {
    database = AppDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    await database.database;
  });

  tearDown(() => database.close());

  test('milestone records are kept locally and never collected for upload; '
      'the song milestone of the same play is', () async {
    const deluxe = ChartEntitySnapshot(
      entityId: 'locket-deluxe',
      title: 'Locket (Deluxe)',
      artistId: 'ayo',
      artistName: 'Ayo Nova',
      albumTitle: 'Locket',
    );
    await SqliteChartMomentRepository(database).saveAll([
      _moment(
        'alltime|songs|streamMilestone|song-open-locket|25',
        ChartMomentEventType.lifetimeStreamMilestone,
        count: 25,
      ),
      _moment(
        'alltime|editions|trackMilestone|locket-deluxe|25|3',
        ChartMomentEventType.editionTrackMilestone,
        related: deluxe,
        count: 15,
      ),
      _moment(
        'alltime|editions|exclusiveComplete|locket-deluxe|25',
        ChartMomentEventType.editionComplete,
        related: deluxe,
        count: 4,
      ),
      _moment(
        'alltime|artists|fastestToStreams|ayo|25|song-open-locket',
        ChartMomentEventType.artistFastestToStreams,
        count: 720,
      ),
    ]);

    final collected = await SqliteCloudArchiveStore(
      appDatabase: database,
      changes: LibraryChangeSignal(),
    ).collect();
    expect(
      [
        for (final record in collected)
          if (record.kind == CloudArchiveKind.allTimeMoment) record.key,
      ],
      ['alltime|songs|streamMilestone|song-open-locket|25'],
    );
    // All four stay on the device.
    final db = await database.database;
    expect(
      (await db.rawQuery(
        'SELECT COUNT(*) AS n FROM chart_moment_events',
      )).single['n'],
      4,
    );
  });
}
