// App Update 1.5 Expression (B7): Home's Bulletin shows the lifetime Sonus
// 100 at its latest week close, never a weekly-reset chart. Covers still
// cite the finalized weekly charts, unchanged.
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/charts/domain/entities/chart_snapshot.dart';
import 'package:sonus_next/features/charts/domain/models/chart_entity_snapshot.dart';
import 'package:sonus_next/features/charts/domain/models/chart_movement.dart';
import 'package:sonus_next/features/charts/domain/models/chart_type.dart';
import 'package:sonus_next/features/charts/domain/models/sonus100_week.dart';
import 'package:sonus_next/features/homecoming/application/services/hot100_bulletin_adapter.dart';
import 'package:sonus_next/features/homecoming/application/sources/finalized_chart_weeks.dart';

import '../../support/homecoming_chart_fixtures.dart';

Sonus100Week _week({required bool recorded}) => Sonus100Week(
  chartType: ChartType.songs,
  weekStartUtc: DateTime.utc(2026, 11, 29),
  weekEndUtc: DateTime.utc(2026, 12, 6),
  source: recorded
      ? Sonus100WeekSource.recorded
      : Sonus100WeekSource.reconstructed,
  recordedAtUtc: recorded ? DateTime.utc(2026, 12, 6, 1) : null,
  entries: [
    for (var rank = 1; rank <= 7; rank++)
      Sonus100WeekEntry(
        rank: rank,
        entity: ChartEntitySnapshot(
          entityId: 'lifetime-$rank',
          title: 'Lifetime $rank',
          artistName: 'Artist $rank',
        ),
        lifetimeStreams: 500 - rank,
        previousRank: rank == 7 ? null : rank,
        movement: rank == 7 ? ChartMovement.newEntry : ChartMovement.same,
        peakRank: rank,
        weeksOnChart: rank == 7 ? 1 : 12,
      ),
  ],
);

void main() {
  final store = ReadOnlyChartStore([
    chartWeek(DateTime.utc(2026, 11, 22)),
    chartWeek(DateTime.utc(2026, 11, 22), type: ChartType.albums),
  ]);

  test('the Bulletin reads the lifetime week; covers keep the weekly '
      'charts', () async {
    final weeks = await RepositoryFinalizedChartWeeksReader(
      store,
      lifetimeBulletin: () async => _week(recorded: true).toChartSnapshot(),
    ).read();

    expect(weeks.hot100.single.weekStartUtc, DateTime.utc(2026, 11, 22));
    expect(weeks.forCovers.hot100, weeks.hot100);

    final bulletin = Hot100BulletinAdapter.latest(weeks.bulletinSource)!;
    expect(bulletin.weekStartUtc, DateTime.utc(2026, 11, 29));
    expect(bulletin.provenance, ChartSnapshotProvenance.original);
    expect(bulletin.rows.first.songId, 'lifetime-1');
    expect(bulletin.rows.first.qualifiedStreams, 499);
    expect(bulletin.rows.last.movement, ChartMovement.newEntry);
    // B7 hardening: told as lifetime totals; the weekly chart is not.
    expect(bulletin.lifetime, isTrue);
    expect(Hot100BulletinAdapter.latest(weeks.hot100)!.lifetime, isFalse);
  });

  test('a reconstructed week is marked so', () async {
    final weeks = await RepositoryFinalizedChartWeeksReader(
      store,
      lifetimeBulletin: () async => _week(recorded: false).toChartSnapshot(),
    ).read();
    expect(
      Hot100BulletinAdapter.latest(weeks.bulletinSource)!.provenance,
      ChartSnapshotProvenance.unverified,
    );
  });

  test('no closed week, or a failed read: an empty Bulletin, never a '
      'weekly-reset chart', () async {
    for (final read in <Future<ChartSnapshot?> Function()>[
      () async => null,
      () async => throw StateError('database unavailable'),
    ]) {
      final weeks = await RepositoryFinalizedChartWeeksReader(
        store,
        lifetimeBulletin: read,
      ).read();
      expect(weeks.bulletinSource, isEmpty);
      expect(Hot100BulletinAdapter.latest(weeks.bulletinSource), isNull);
      expect(weeks.hot100, hasLength(1));
    }
  });

  test('without a lifetime reader the Bulletin is the latest final week, '
      'as before', () async {
    final weeks = await RepositoryFinalizedChartWeeksReader(store).read();
    expect(weeks.bulletinSource, weeks.hot100);
  });
}
